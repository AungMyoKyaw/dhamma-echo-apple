.PHONY: generate test lint build-macos build-ios build-watch package-dmg install-local clean verify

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

package-dmg:
	./scripts/package-macos-dmg.sh

install-local:
	xcodebuild -project DhammaEcho.xcodeproj -scheme DhammaEcho -destination 'platform=macOS' -configuration Release -derivedDataPath /tmp/DhammaEcho-LocalRelease build
	rm -rf "/Applications/Dhamma Echo.app"
	cp -R "/tmp/DhammaEcho-LocalRelease/Build/Products/Release/Dhamma Echo.app" "/Applications/Dhamma Echo.app"

clean:
	rm -rf build Packages/DhammaCore/.build /tmp/DhammaEcho-LocalRelease /tmp/DhammaEcho-DerivedData /tmp/DhammaEcho-DMG

verify: test lint build-macos build-ios build-watch
