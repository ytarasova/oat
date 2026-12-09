# The gates. CI and goal runs call these, so local and CI run the same commands.
.PHONY: design build shots

design:
	npx --yes @google/design.md@0.4.0 lint DESIGN.md

build:
	xcodegen
	xcodebuild -project Oat.xcodeproj -target Oat -sdk iphonesimulator -configuration Debug build CODE_SIGNING_ALLOWED=NO

# Launch the built app in the first available iPhone simulator and save the first screen, light and dark, to shots/.
# The sleeps are how long the app and the appearance change take to settle on a CI runner; raise them if a shot is blank.
SETTLE ?= 8
shots: build
	mkdir -p shots
	xcrun simctl list devices available | grep -m1 -oE 'iPhone[^(]*\([0-9A-F-]{36}\)' | grep -oE '[0-9A-F-]{36}' > shots/.device
	xcrun simctl boot "$$(cat shots/.device)"
	xcrun simctl bootstatus "$$(cat shots/.device)"
	xcrun simctl install "$$(cat shots/.device)" build/Debug-iphonesimulator/Oat.app
	xcrun simctl ui "$$(cat shots/.device)" appearance light
	xcrun simctl launch "$$(cat shots/.device)" app.oat.Oat
	sleep $(SETTLE)
	xcrun simctl io "$$(cat shots/.device)" screenshot shots/day-light.png
	xcrun simctl ui "$$(cat shots/.device)" appearance dark
	sleep $(SETTLE)
	xcrun simctl io "$$(cat shots/.device)" screenshot shots/day-dark.png
	xcrun simctl shutdown "$$(cat shots/.device)"
