DERIVED_DATA := $(CURDIR)/build/DerivedData
PRODUCTS := $(DERIVED_DATA)/Build/Products
XCODE := xcodebuild -project DropPocket.xcodeproj -scheme DropPocket \
	-destination 'platform=macOS,arch=$(shell uname -m)' -derivedDataPath "$(DERIVED_DATA)"

.PHONY: build run test check clean release dmg

build:
	$(XCODE) -configuration Debug build

run: build
	open "$(PRODUCTS)/Debug/DropPocket.app"

test:
	$(XCODE) -configuration Debug test

check:
	plutil -lint DropPocket.xcodeproj/project.pbxproj DropPocket/DropPocket.entitlements
	$(XCODE) -configuration Debug SWIFT_TREAT_WARNINGS_AS_ERRORS=YES test
	codesign --verify --strict "$(PRODUCTS)/Debug/DropPocket.app"

clean:
	$(XCODE) clean

release:
	$(XCODE) -configuration Release build
	codesign --verify --strict "$(PRODUCTS)/Release/DropPocket.app"

dmg: release
	bash scripts/package-dmg.sh "$(PRODUCTS)/Release/DropPocket.app" "$(CURDIR)/build/DropPocket.dmg"
