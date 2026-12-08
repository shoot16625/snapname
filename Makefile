test:
	cd SnapnameCore && swift test

cli:
	cd snapname-cli && swift build -c release

app:
	xcodegen generate && xcodebuild -project Snapname.xcodeproj -scheme Snapname -configuration Debug -derivedDataPath build build

run: app
	open build/Build/Products/Debug/Snapname.app

.PHONY: test cli app run
