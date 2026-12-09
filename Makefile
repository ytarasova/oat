# The gates. CI and goal runs call these, so local and CI run the same commands.
.PHONY: design build

design:
	npx --yes @google/design.md@0.4.0 lint DESIGN.md

build:
	xcodegen
	xcodebuild -project Oat.xcodeproj -target Oat -sdk iphonesimulator -configuration Debug build CODE_SIGNING_ALLOWED=NO
