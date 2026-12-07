.PHONY: test build app install release

export DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer

test:
	swift test

build:
	swift build -c release

app:
	scripts/build-app.sh

install:
	scripts/build-app.sh --install

release:
	scripts/build-app.sh --release
