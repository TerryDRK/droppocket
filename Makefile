DERIVED_DATA := $(CURDIR)/build/DerivedData
PRODUCTS := $(DERIVED_DATA)/Build/Products
XCODE := xcodebuild -project DropPocket.xcodeproj -scheme DropPocket \
	-destination 'platform=macOS,arch=$(shell uname -m)' -derivedDataPath "$(DERIVED_DATA)"

.PHONY: build run test test-relaunch test-zip-profile test-everyday-profile check clean release dmg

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

test-zip-profile:
	@set -e; for profile in large tiny; do \
		TEST_RUNNER_ZIP_PROFILE=$$profile $(XCODE) -configuration Debug test \
			-only-testing:DropPocketTests/ZIPServiceTests/testStreaming; \
	done

test-everyday-profile:
	TEST_RUNNER_EVERYDAY_PROFILE=1 $(XCODE) -configuration Debug test \
		-only-testing:DropPocketTests/EverydayTests/testResourceProfile

check:
	plutil -lint DropPocket.xcodeproj/project.pbxproj DropPocket/DropPocket.entitlements
	$(XCODE) -configuration Debug test
	codesign --verify --strict "$(PRODUCTS)/Debug/DropPocket.app"

clean:
	$(XCODE) clean

release:
	$(XCODE) -configuration Release build
	codesign --verify --strict "$(PRODUCTS)/Release/DropPocket.app"

dmg: release
	bash scripts/package-dmg.sh "$(PRODUCTS)/Release/DropPocket.app" "$(CURDIR)/build/DropPocket.dmg"
