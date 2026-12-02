# FeatherTS — All-in-One Feather x TrollStore Makefile
# Builds arm64 iOS 15.0+ app bundle, embeds standalone trollstorehelper & ldid,
# signs with TrollStore entitlements (fastPathSign / ldid), and outputs packages/FeatherTS.tipa

TARGET_CODESIGN ?= $(shell which ldid)
FASTPATH_SIGN   ?= ../TrollStore-2.1.1/Exploits/fastPathSign/fastPathSign

PLATFORM        = iphoneos
NAME            = feather
OUTPUT_NAME     = FeatherTS
SCHEME          ?= 'feather (Debug)'
RELEASE         = Release-iphoneos
CONFIGURATION   = Release
DEPLOYMENT_MIN  = 15.0

APP_TMP         = $(TMPDIR)/$(OUTPUT_NAME)
STAGE_DIR       = $(APP_TMP)/stage
APP_DIR         = $(APP_TMP)/Build/Products/$(RELEASE)/$(NAME).app
STAGE_APP       = $(STAGE_DIR)/Payload/$(NAME).app

ROOT_HELPER_BIN = iOS/Resources/TrollStore/trollstorehelper
LDID_BIN        = iOS/Resources/TrollStore/ldid
ENTITLEMENTS    = iOS/entitlements.plist

all: package

package:
	@rm -rf "$(APP_TMP)"
	@set -o pipefail; \
		xcodebuild \
		-jobs $(shell sysctl -n hw.ncpu) \
		-project '$(NAME).xcodeproj' \
		-scheme $(SCHEME) \
		-configuration $(CONFIGURATION) \
		-arch arm64 -sdk $(PLATFORM) \
		-derivedDataPath "$(APP_TMP)" \
		IPHONEOS_DEPLOYMENT_TARGET=$(DEPLOYMENT_MIN) \
		CODE_SIGNING_ALLOWED=NO \
		DSTROOT="$(APP_TMP)/install" \
		ALWAYS_EMBED_SWIFT_STANDARD_LIBRARIES=NO

	@rm -rf Payload "$(STAGE_DIR)"
	@mkdir -p "$(STAGE_DIR)/Payload"
	@mv "$(APP_DIR)" "$(STAGE_APP)"
	@rm -rf "$(STAGE_APP)/_CodeSignature"

	@echo "==> Embedding standalone trollstorehelper & ldid"
	@test -f "$(ROOT_HELPER_BIN)" || (echo "ERROR: Missing $(ROOT_HELPER_BIN)" && exit 1)
	@cp "$(ROOT_HELPER_BIN)" "$(STAGE_APP)/trollstorehelper"
	@chmod 0755 "$(STAGE_APP)/trollstorehelper"
	@if [ -f "$(LDID_BIN)" ]; then \
		cp "$(LDID_BIN)" "$(STAGE_APP)/ldid"; \
		chmod 0755 "$(STAGE_APP)/ldid"; \
	fi

	@echo "==> Signing $(NAME) binary with $(ENTITLEMENTS)"
	@if [ -x "$(FASTPATH_SIGN)" ]; then \
		"$(FASTPATH_SIGN)" --entitlements "$(ENTITLEMENTS)" "$(STAGE_APP)/$(NAME)"; \
	elif [ -n "$(TARGET_CODESIGN)" ]; then \
		"$(TARGET_CODESIGN)" "-S$(ENTITLEMENTS)" "$(STAGE_APP)/$(NAME)"; \
	else \
		echo "WARNING: Neither fastPathSign nor ldid found; main binary left unsigned"; \
	fi
	@chmod 0755 "$(STAGE_APP)/$(NAME)"

	@rm -rf packages
	@mkdir -p packages
	@(cd "$(STAGE_DIR)" && zip -r9 "$(CURDIR)/packages/$(OUTPUT_NAME).tipa" Payload)
	@echo "==> Built packages/$(OUTPUT_NAME).tipa"

verify:
	@test -f "packages/$(OUTPUT_NAME).tipa" || (echo "ERROR: packages/$(OUTPUT_NAME).tipa not found" && exit 1)
	@echo "==> Archive layout (key files):"
	@unzip -l "packages/$(OUTPUT_NAME).tipa" | grep -E "(trollstorehelper|ldid|Info\.plist|Payload/$(NAME)\.app/$(NAME)$$)" || true
	@echo "==> Checking entitlements on main binary & trollstorehelper:"
	@rm -rf /tmp/featherts_verify && mkdir -p /tmp/featherts_verify
	@unzip -q "packages/$(OUTPUT_NAME).tipa" "Payload/$(NAME).app/$(NAME)" "Payload/$(NAME).app/trollstorehelper" -d /tmp/featherts_verify
	@$(TARGET_CODESIGN) -e "/tmp/featherts_verify/Payload/$(NAME).app/$(NAME)" | head -n 25
	@$(TARGET_CODESIGN) -e "/tmp/featherts_verify/Payload/$(NAME).app/trollstorehelper" | head -n 25
	@rm -rf /tmp/featherts_verify

clean:
	@rm -rf "$(STAGE_DIR)" packages Payload "$(APP_TMP)"

.PHONY: all package verify clean
