.PHONY: test build

export DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer

test:
	swift test

build:
	swift build -c release
