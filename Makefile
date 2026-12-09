# The gates. CI and goal runs call these, so local and CI run the same commands.
.PHONY: design build test match foods shots

design:
	npx --yes @google/design.md@0.4.0 lint DESIGN.md

build:
	xcodegen
	xcodebuild -project Oat.xcodeproj -target Oat -sdk iphonesimulator -configuration Debug build CODE_SIGNING_ALLOWED=NO

# The first available iPhone simulator; looked up only by the targets that use it.
DEVICE = $(shell xcrun simctl list devices available | grep -m1 iPhone | grep -oE '[0-9A-F-]{36}')

test:
	xcodegen
	xcodebuild -project Oat.xcodeproj -scheme Oat -destination 'platform=iOS Simulator,id=$(DEVICE)' test CODE_SIGNING_ALLOWED=NO

# Read twenty meals with the real on-device model and print what each food was matched to.
# Needs a Mac with Apple Intelligence on, so it is run by hand, not on CI.
match:
	mkdir -p build
	swiftc -O Oat/Nutrient.swift Oat/FoodData.swift Oat/MealReader.swift tools/match-check/main.swift -o build/match-check
	./build/match-check Oat/foods.tsv

# Rebuild Oat/foods.tsv from the USDA download. The file is committed; run this only to change what it holds.
FDC = FoodData_Central_sr_legacy_food_csv_2018-04
foods:
	mkdir -p build
	curl -sSfL -o build/$(FDC).zip https://fdc.nal.usda.gov/fdc-datasets/$(FDC).zip
	unzip -o -q build/$(FDC).zip -d build
	python3 tools/build_foods.py build/$(FDC) Oat/foods.tsv

# Launch the built app in the first available iPhone simulator and save the first screen, light and dark, to shots/.
# The sleeps are how long the app and the appearance change take to settle on a CI runner; raise them if a shot is blank.
# It fails if the app is not running after the last shot. It cannot tell a drawn screen from a blank one: open the images.
SETTLE ?= 8
shots: build
	mkdir -p shots
	rm -f shots/*.png
	xcrun simctl bootstatus $(DEVICE) -b
	xcrun simctl install $(DEVICE) build/Debug-iphonesimulator/Oat.app
	xcrun simctl ui $(DEVICE) appearance light
	xcrun simctl launch $(DEVICE) app.oat.Oat
	sleep $(SETTLE)
	xcrun simctl io $(DEVICE) screenshot shots/day-light.png
	xcrun simctl ui $(DEVICE) appearance dark
	sleep $(SETTLE)
	xcrun simctl io $(DEVICE) screenshot shots/day-dark.png
	xcrun simctl spawn $(DEVICE) launchctl list | grep 'UIKitApplication:app.oat.Oat' > /dev/null
	xcrun simctl shutdown $(DEVICE)
