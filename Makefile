test:
	cd SnapnameCore && swift test

cli:
	cd snapname-cli && swift build -c release

app:
	xcodegen generate && xcodebuild -project Snapname.xcodeproj -scheme Snapname -configuration Debug -derivedDataPath build build

run: app
	open build/Build/Products/Debug/Snapname.app

# Direct-download edition: signed, notarized dist/Snapname.zip and dist/snapname.rb (see scripts/release.sh).
release:
	scripts/release.sh

# The same packaging, ad-hoc signed and not notarized.
release-check:
	scripts/release.sh --adhoc

.PHONY: test cli app run release release-check
