# The gates. CI and goal runs call these, so local and CI run the same commands.
.PHONY: design nodata secrets data build test match foods shots icon

# The secret scan CI runs, over the whole history, at the same gitleaks version. It also fails if `.env`, where `make match`
# reads the OpenRouter key from, is not git-ignored. Needs mise; the key a person types into Oat's settings is in no file.
secrets:
	@command -v mise >/dev/null || { echo "make secrets needs gitleaks, run through mise: install mise from https://mise.jdx.dev, then run make secrets again"; exit 1; }
	@git check-ignore -q .env || { echo ".env is not git-ignored"; exit 1; }
	mise x gitleaks@8.30.1 -- gitleaks detect --source . --redact --no-color

design:
	npx --yes @google/design.md@0.4.0 lint DESIGN.md

# Fails when a food, nutrient, tracker, unit, measure or limit is written in Swift, or a layer imports what it should not.
# Names are read from data/ at run time. Needs no Mac.
nodata:
	python3 tools/nodata.py .

# The reference database the app bundles, built from the data folder. It is not committed.
data:
	python3 tools/build_db.py data Oat/oat.sqlite

build: data
	xcodegen
	xcodebuild -project Oat.xcodeproj -target Oat -sdk iphonesimulator -configuration Debug build CODE_SIGNING_ALLOWED=NO

# The first available iPhone simulator; looked up only by the targets that use it.
# Tests run on a simulator named "Oat walk" when there is one, so they do not uninstall and drive the app
# in the simulator a person is using. Make it once: xcrun simctl create "Oat walk" "iPhone 18 Pro"
find_device = $(shell xcrun simctl list devices available | grep -m1 '$(1)' | grep -oE '[0-9A-F-]{36}')
# The simulator's Keychain refuses an unsigned app (status -34018), so the runs that use it sign ad hoc: no account, team or certificate.
AD_HOC = CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO
DEVICE = $(or $(call find_device,Oat walk),$(call find_device,iPhone))

# The Swift tests of the food store and the reader read a small database built from a fixture data folder,
# so they do not change when the food data does.
test: data
	$(MAKE) nodata
	python3 -m unittest discover -s tools -p 'test_*.py'
	python3 tools/build_db.py OatTests/Fixtures/data OatTests/Fixtures/food.sqlite
	xcodegen
	xcodebuild -project Oat.xcodeproj -scheme Oat -destination 'platform=iOS Simulator,id=$(DEVICE)' -only-testing:OatTests test $(AD_HOC)

# Read every sentence of data/match.tsv with the app's hosted reader and judge each answer against what its row accepts.
# Fails unless every row passes. Needs an OpenRouter key and spends its credit, so it is run by hand, not on CI;
# with no key and no OAT_READER_URL it stops with one line saying what to set, exit 1.
# The key is OPENROUTER_API_KEY in the git-ignored .env at the repo root, or already in the environment. The recipe
# line that reads it is not echoed, and the key reaches the tool only through its environment, never as an argument.
# OAT_READER_URL and OAT_READER_MODEL, in .env or the environment, point it at another server and model (data/README.md).
match: data
	mkdir -p build
	swiftc -O Oat/Model/*.swift Oat/Persistence/FoodStore.swift Oat/Services/HostedReader.swift Oat/Screens/ReadingText.swift Oat/Screens/SettingsScreen.swift tools/match-check/main.swift -o build/match-check
	@set -a; if [ -f .env ]; then . ./.env; fi; set +a; ./build/match-check Oat/oat.sqlite data/match.tsv > build/match-answers
	python3 tools/match.py data/match.tsv Oat/oat.sqlite < build/match-answers

# Redraws the app icon. By hand, when the icon's design changes; the PNG is committed.
icon:
	swift tools/make_icon.swift Oat/Assets.xcassets/AppIcon.appiconset/icon.png

# Rebuild data/foods.tsv and data/portions.tsv from the USDA download. Both are committed; run this only to change what they hold.
FDC = FoodData_Central_sr_legacy_food_csv_2018-04
foods:
	mkdir -p build
	curl -sSfL -o build/$(FDC).zip https://fdc.nal.usda.gov/fdc-datasets/$(FDC).zip
	unzip -o -q build/$(FDC).zip -d build
	python3 tools/build_foods.py build/$(FDC) data

# Walk the day screen, the overview and settings in a simulator (OatUITests) and save a screenshot per step to shots/.
# The app is removed first so the walk starts from an empty day. The walk reads meals from recorded answers that the
# test runner serves on 127.0.0.1 (OatUITests/RecordedReader.swift), so it needs no key and no network, here and on CI.
# The overview's walk opens a store of past meals it writes first, since it cannot type a meal for a past day.
shots: data
	xcodegen
	mkdir -p shots
	rm -f shots/*.png
	# Restart the simulator first. On a simulator in its first boot (a new one, and CI's every time) the walk's switch
	# to dark changed the setting but no app redrew, and every dark step failed; after a restart it switched at once.
	-xcrun simctl shutdown $(DEVICE)
	xcrun simctl bootstatus $(DEVICE) -b
	xcrun simctl uninstall $(DEVICE) app.oat.Oat
	xcrun simctl ui $(DEVICE) appearance light
	TEST_RUNNER_SHOTS_DIR=$(CURDIR)/shots xcodebuild -project Oat.xcodeproj -scheme Oat -destination 'platform=iOS Simulator,id=$(DEVICE)' -only-testing:OatUITests test $(AD_HOC)
	ls shots/*.png
