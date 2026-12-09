# The gates. CI and goal runs call these, so local and CI run the same commands.
.PHONY: design build test match foods shots icon

design:
	npx --yes @google/design.md@0.4.0 lint DESIGN.md

build:
	xcodegen
	xcodebuild -project Oat.xcodeproj -target Oat -sdk iphonesimulator -configuration Debug build CODE_SIGNING_ALLOWED=NO

# The first available iPhone simulator; looked up only by the targets that use it.
# Tests run on a simulator named "Oat walk" when there is one, so they do not uninstall and drive the app
# in the simulator a person is using. Make it once: xcrun simctl create "Oat walk" "iPhone 18 Pro"
find_device = $(shell xcrun simctl list devices available | grep -m1 '$(1)' | grep -oE '[0-9A-F-]{36}')
DEVICE = $(or $(call find_device,Oat walk),$(call find_device,iPhone))

test:
	xcodegen
	xcodebuild -project Oat.xcodeproj -scheme Oat -destination 'platform=iOS Simulator,id=$(DEVICE)' -only-testing:OatTests test CODE_SIGNING_ALLOWED=NO

# Read twenty meals with the real on-device model and print what each food was matched to.
# Needs a Mac with Apple Intelligence on, so it is run by hand, not on CI.
match:
	mkdir -p build
	swiftc -O Oat/Nutrient.swift Oat/FoodData.swift Oat/MealReader.swift tools/match-check/main.swift -o build/match-check
	./build/match-check Oat/foods.tsv

# Rebuild Oat/foods.tsv from the USDA download. The file is committed; run this only to change what it holds.
FDC = FoodData_Central_sr_legacy_food_csv_2018-04
# Redraws the app icon. By hand, when the icon's design changes; the PNG is committed.
icon:
	swift tools/make_icon.swift Oat/Assets.xcassets/AppIcon.appiconset/icon.png

foods:
	mkdir -p build
	curl -sSfL -o build/$(FDC).zip https://fdc.nal.usda.gov/fdc-datasets/$(FDC).zip
	unzip -o -q build/$(FDC).zip -d build
	python3 tools/build_foods.py build/$(FDC) Oat/foods.tsv

# Walk the day screen in a simulator (OatUITests) and save a screenshot per step to shots/.
# The app is removed first so the walk starts from an empty day. Reading a meal needs the on-device model:
# where it is missing the walk saves the empty day, checks the screen says why, and skips the rest.
# On CI (`CI=true`) the walk always stops at the empty day: the runner's model never answers.
shots:
	xcodegen
	mkdir -p shots
	rm -f shots/*.png
	xcrun simctl bootstatus $(DEVICE) -b
	xcrun simctl uninstall $(DEVICE) app.oat.Oat
	xcrun simctl ui $(DEVICE) appearance light
	TEST_RUNNER_ON_CI=$(CI) TEST_RUNNER_SHOTS_DIR=$(CURDIR)/shots xcodebuild -project Oat.xcodeproj -scheme Oat -destination 'platform=iOS Simulator,id=$(DEVICE)' -only-testing:OatUITests test CODE_SIGNING_ALLOWED=NO
	ls shots/*.png
