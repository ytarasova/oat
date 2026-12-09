# The gates. CI and goal runs call these, so local and CI run the same commands.
.PHONY: design build test foods shots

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
	xcrun simctl list devices available | grep -m1 -oE 'iPhone[^(]*\([0-9A-F-]{36}\)' | grep -oE '[0-9A-F-]{36}' > shots/.device
	xcrun simctl bootstatus "$$(cat shots/.device)" -b
	xcrun simctl install "$$(cat shots/.device)" build/Debug-iphonesimulator/Oat.app
	xcrun simctl ui "$$(cat shots/.device)" appearance light
	xcrun simctl launch "$$(cat shots/.device)" app.oat.Oat
	sleep $(SETTLE)
	xcrun simctl io "$$(cat shots/.device)" screenshot shots/day-light.png
	xcrun simctl ui "$$(cat shots/.device)" appearance dark
	sleep $(SETTLE)
	xcrun simctl io "$$(cat shots/.device)" screenshot shots/day-dark.png
	xcrun simctl spawn "$$(cat shots/.device)" launchctl list | grep -q 'UIKitApplication:app.oat.Oat'
	xcrun simctl shutdown "$$(cat shots/.device)"
