.PHONY: test build app install

export DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer

test:
	swift test

build:
	swift build -c release

app:
	scripts/build-app.sh

install:
	scripts/build-app.sh --install
