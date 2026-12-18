.PHONY: generate test lint build-macos build-ios build-watch verify

generate:
	xcodegen generate

test:
	cd Packages/DhammaCore && swift test

lint:
	swiftlint lint --strict

build-macos:
	xcodebuild -project DhammaEcho.xcodeproj -scheme DhammaEcho -destination 'platform=macOS' -configuration Debug CODE_SIGNING_ALLOWED=NO build

build-ios:
	xcodebuild -project DhammaEcho.xcodeproj -scheme DhammaEcho -destination 'generic/platform=iOS Simulator' -configuration Debug CODE_SIGNING_ALLOWED=NO build

build-watch:
	xcodebuild -project DhammaEcho.xcodeproj -scheme DhammaEchoWatch -destination 'generic/platform=watchOS Simulator' -configuration Debug CODE_SIGNING_ALLOWED=NO build

verify: test lint build-macos build-ios build-watch
