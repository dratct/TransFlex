.DEFAULT_GOAL := help

DEBUG_APP := DerivedData/Build/Products/Debug/TransFlexDev.app
RELEASE_APP := DerivedData/Build/Products/Release/TransFlex.app
DEBUG_PROCESS := TransFlexDev
RELEASE_PROCESS := TransFlex
DEBUG_BUNDLE_ID := io.aiaz.transflex.dev
DEBUG_SUPPORT_DIR := $(HOME)/Library/Application Support/TransFlexDev
RELEASE_BUNDLE_ID := io.aiaz.transflex
# Ad-hoc unless Config/Local.xcconfig opts this machine into team signing.
TEST_SIGNING := $(if $(wildcard Config/Local.xcconfig),,CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=YES)
# Team-signed builds keep their designated requirement, so macOS keeps honouring the
# privacy grants across rebuilds; only ad-hoc builds need them reset.
BUILD_PERMISSIONS_RESET := $(if $(wildcard Config/Local.xcconfig),,permissions-reset)
# A Debug keychain of its own (see Config/Local.xcconfig.example) with a password kept next to
# Local.xcconfig: the app unlocks it with that file, and open-debug hands its items to each new
# build, so a rebuilt app reads its keys without a prompt.
DEV_KEYCHAIN := $(HOME)/Library/Keychains/transflex-dev.keychain-db
DEV_KEYCHAIN_PASSWORD := Config/Local.keychain-password
# An App Store Connect team API key for provisioning without an Xcode account.
ASC_AUTH := $(if $(ASC_KEY_PATH),-authenticationKeyPath "$(ASC_KEY_PATH)" -authenticationKeyID "$(ASC_KEY_ID)" -authenticationKeyIssuerID "$(ASC_ISSUER_ID)")

.PHONY: dev-keychain _dev-keychain-stamp permissions-reset fresh-reset build build-fresh build-fast _build _build-fast release test provision run kill kill-debug kill-release kill-all open open-debug open-release xcode log clean help welcome-reset welcome-reset-release welcome-reset-all welcome-test

build: kill-debug _build $(BUILD_PERMISSIONS_RESET) open-debug
	@echo "==> launched $(DEBUG_APP)"

build-fast: kill-debug _build-fast $(BUILD_PERMISSIONS_RESET) open-debug
	@echo "==> launched $(DEBUG_APP)"

build-fresh: kill-debug _build fresh-reset open-debug
	@echo "==> launched $(DEBUG_APP) as a fresh install (API keys kept)"

# Debug data back to first-launch state. Keychain API keys are kept so a fresh
# run does not need them pasted again.
fresh-reset: kill-debug permissions-reset
	@defaults delete $(DEBUG_BUNDLE_ID) >/dev/null 2>&1 || true
	@rm -rf "$(DEBUG_SUPPORT_DIR)"
	@echo "==> Debug defaults, presets, history and caches cleared (Keychain kept)"

# Ad-hoc signing changes the code signature on every build, so macOS keeps the
# old grants listed but no longer honours them. Start each Debug run clean.
permissions-reset:
	@tccutil reset All $(DEBUG_BUNDLE_ID) >/dev/null 2>&1 || true
	@echo "==> Debug privacy grants reset (Accessibility, Paste, ...)"

_build:
	@scripts/build.sh

_build-fast:
	@scripts/build.sh --no-gen

release:
	@scripts/build.sh --release

# ONLY="ClassA ClassB" runs just those test classes. xcodebuild hands the
# tests only TEST_RUNNER_-prefixed variables, so CI (set by GitHub Actions)
# is passed on that way for the tests that skip on a runner.
test:
	@$(if $(CI),TEST_RUNNER_CI=$(CI) )xcodebuild -scheme TransFlex -derivedDataPath DerivedData -destination 'platform=macOS' $(TEST_SIGNING) test $(foreach class,$(ONLY),-only-testing:TransFlexTests/$(class))

# Once per machine: creates the Debug build's own keychain and its password file. Running it
# again keeps both. Point the Debug build at it with the line it prints.
dev-keychain:
	@if [ -f "$(DEV_KEYCHAIN)" ] && [ ! -s "$(DEV_KEYCHAIN_PASSWORD)" ]; then \
	echo "error: $(DEV_KEYCHAIN) exists without its password in $(DEV_KEYCHAIN_PASSWORD); delete the keychain (security delete-keychain) to start over" >&2; exit 1; fi
	@umask 077; if [ -s "$(DEV_KEYCHAIN_PASSWORD)" ]; then echo "==> $(DEV_KEYCHAIN_PASSWORD) already exists, kept"; \
	else openssl rand -base64 24 > "$(DEV_KEYCHAIN_PASSWORD)" && echo "==> wrote $(DEV_KEYCHAIN_PASSWORD)" \
	|| { rm -f "$(DEV_KEYCHAIN_PASSWORD)"; exit 1; }; fi
	@if [ -f "$(DEV_KEYCHAIN)" ]; then echo "==> $(DEV_KEYCHAIN) already exists, kept"; \
	else security create-keychain -p "$$(cat "$(DEV_KEYCHAIN_PASSWORD)")" "$(DEV_KEYCHAIN)" && \
	security set-keychain-settings "$(DEV_KEYCHAIN)" && echo "==> created $(DEV_KEYCHAIN)"; fi
	@echo "==> Config/Local.xcconfig needs:"
	@echo "    TRANSFLEX_KEYCHAIN_PATH[config=Debug] = \$$(HOME)/Library/Keychains/transflex-dev.keychain-db"
	@echo "    TRANSFLEX_KEYCHAIN_PASSWORD_FILE[config=Debug] = \$$(SRCROOT)/Config/Local.keychain-password"

# macOS ties each item the app saves to the code hash of the build that saved it, so a rebuild
# would ask for the keychain password. Hand every Debug item to the build about to open.
_dev-keychain-stamp:
	@if [ -f "$(DEV_KEYCHAIN_PASSWORD)" ] && [ -f "$(DEV_KEYCHAIN)" ] && [ -d "$(DEBUG_APP)" ]; then \
	cdhash=$$(codesign -dvvv "$(DEBUG_APP)" 2>&1 | sed -n 's/^CDHash=//p'); \
	if [ -z "$$cdhash" ]; then echo "warning: $(DEBUG_APP) has no code hash; its keys were not handed over" >&2; \
	elif err=$$(security set-generic-password-partition-list -s $(DEBUG_BUNDLE_ID) -S "cdhash:$$cdhash" \
	-k "$$(cat "$(DEV_KEYCHAIN_PASSWORD)")" "$(DEV_KEYCHAIN)" 2>&1 >/dev/null); then \
	echo "==> Debug keys handed to build $$cdhash"; \
	elif ! echo "$$err" | grep -q "could not be found"; then \
	echo "warning: Debug keys not handed to build $$cdhash: $$err" >&2; fi; fi

# Once per machine after creating Config/Local.xcconfig: creates the development certificate,
# registers this Mac and fetches the team profile. Later builds reuse the cached profile.
provision:
	@test -f Config/Local.xcconfig || { echo "error: create Config/Local.xcconfig first (see Config/Local.xcconfig.example)" >&2; exit 1; }
	@xcodebuild -scheme TransFlex -configuration Debug -derivedDataPath DerivedData -destination 'platform=macOS' -allowProvisioningUpdates -allowProvisioningDeviceRegistration $(ASC_AUTH) build

kill: kill-debug

kill-debug:
	@pkill -x $(DEBUG_PROCESS) 2>/dev/null || true

kill-release:
	@pkill -x $(RELEASE_PROCESS) 2>/dev/null || true

kill-all: kill-debug kill-release

open: open-debug

open-debug:
	@if [ ! -d "$(DEBUG_APP)" ]; then echo "==> Debug app not found, building..."; scripts/build.sh --no-gen; fi
	@$(MAKE) --no-print-directory _dev-keychain-stamp
	@open $(DEBUG_APP)
	@echo "==> opened $(DEBUG_APP)"

open-release:
	@if [ ! -d "$(RELEASE_APP)" ]; then echo "==> Release app not found, building..."; scripts/build.sh --release; fi
	@open $(RELEASE_APP)
	@echo "==> opened $(RELEASE_APP)"

run: build-fast

xcode:
	@xcodegen generate && open TransFlex.xcodeproj

log:
	@log stream --predicate 'subsystem == "io.aiaz.transflex"' --level=debug

welcome-reset:
	@defaults delete $(DEBUG_BUNDLE_ID) hasShownWelcome 2>/dev/null || true
	@defaults delete $(DEBUG_BUNDLE_ID) hasCompletedFirstRun 2>/dev/null || true
	@rm -f "$(HOME)/Library/Application Support/TransFlexDev/presets.json" 2>/dev/null || true
	@echo "==> debug welcome flags and presets cleared (hasShownWelcome, hasCompletedFirstRun, presets.json)"

welcome-reset-release:
	@defaults delete $(RELEASE_BUNDLE_ID) hasShownWelcome 2>/dev/null || true
	@defaults delete $(RELEASE_BUNDLE_ID) hasCompletedFirstRun 2>/dev/null || true
	@rm -f "$(HOME)/Library/Application Support/TransFlex/presets.json" 2>/dev/null || true
	@echo "==> release welcome flags and presets cleared (hasShownWelcome, hasCompletedFirstRun, presets.json)"

welcome-reset-all: welcome-reset welcome-reset-release

welcome-test: kill-debug welcome-reset _build-fast open-debug
	@echo "==> welcome flow ready — wizard should appear"

clean:
	@rm -rf DerivedData .swiftpm TransFlex.xcodeproj
	@rm -rf "$(HOME)/Library/Developer/Xcode/DerivedData/"TransFlex-*
	@echo "==> cleaned: DerivedData, .swiftpm, TransFlex.xcodeproj, global Xcode DerivedData (TransFlex-*)"

help:
	@echo "make            — print this help (default)"
	@echo "make run        — kill + build-fast + open"
	@echo "make build      — kill + full build (regenerates .xcodeproj) + reset Debug privacy grants + open"
	@echo "make build-fast — kill + build (skip xcodegen) + reset Debug privacy grants + open"
	@echo "make build-fresh — kill + full build + reset Debug to first-launch state (keeps API keys) + open"
	@echo "make permissions-reset — reset Debug privacy grants (Accessibility, Paste, ...)"
	@echo "make fresh-reset — clear Debug grants, defaults, presets, history, caches (keeps API keys)"
	@echo "make release    — Release build only (no kill/open)"
	@echo "make test       — run unit tests (ONLY=\"ClassA ClassB\" runs just those classes)"
	@echo "make dev-keychain — once per machine: the Debug build's own keychain (no login prompt after rebuilds)"
	@echo "make provision  — once per machine with Config/Local.xcconfig: certificate, device, profile"
	@echo "                  (Xcode account, or ASC_KEY_PATH/ASC_KEY_ID/ASC_ISSUER_ID team API key)"
	@echo "make kill       — alias for kill-debug"
	@echo "make kill-debug — kill running TransFlexDev"
	@echo "make kill-release — kill running TransFlex"
	@echo "make kill-all   — kill TransFlexDev and TransFlex"
	@echo "make open       — alias for open-debug"
	@echo "make open-debug — open Debug .app (auto-builds if missing)"
	@echo "make open-release — open Release .app (auto-builds if missing)"
	@echo "make xcode      — generate + open in Xcode"
	@echo "make log        — stream OSLog (subsystem io.aiaz.transflex)"
	@echo "make welcome-reset — clear Debug hasShownWelcome + hasCompletedFirstRun"
	@echo "make welcome-reset-release — clear Release welcome flags"
	@echo "make welcome-reset-all — clear Debug and Release welcome flags"
	@echo "make welcome-test  — kill + reset flags + build-fast + open (re-test wizard)"
	@echo "make clean      — remove DerivedData, .swiftpm, .xcodeproj, global Xcode DerivedData (TransFlex-*)"
