DERIVED_DATA := $(CURDIR)/build/DerivedData
PRODUCTS := $(DERIVED_DATA)/Build/Products
XCODE := xcodebuild -project DropPocket.xcodeproj -scheme DropPocket \
	-destination 'platform=macOS,arch=$(shell uname -m)' -derivedDataPath "$(DERIVED_DATA)"

.PHONY: build run test test-relaunch check clean release dmg

build:
	$(XCODE) -configuration Debug build

run: build
	open "$(PRODUCTS)/Debug/DropPocket.app"

test:
	$(XCODE) -configuration Debug test

test-relaunch:
	@set -e; export TEST_RUNNER_DROPPOCKET_RELAUNCH_ID=$$(uuidgen); \
	for phase in prepare reopen; do \
		TEST_RUNNER_DROPPOCKET_PHASE=$$phase $(XCODE) -configuration Debug test \
			-only-testing:DropPocketTests/RecoveryTests/testProcessRecovery; \
	done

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
