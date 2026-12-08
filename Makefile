test:
	cd SnapnameCore && swift test

cli:
	cd snapname-cli && swift build -c release

.PHONY: test cli
