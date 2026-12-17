# Xcode statt der Command Line Tools verwenden, auch wenn xcode-select anders steht.
export DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer

BUILD_DIR := build
APP := $(BUILD_DIR)/Build/Products/Debug/Token Stats.app
RELEASE_APP := $(BUILD_DIR)/Build/Products/Release/Token Stats.app
VERSION := $(shell sed -n 's/.*MARKETING_VERSION: "\(.*\)"/\1/p' project.yml)
DMG := $(BUILD_DIR)/Token-Stats-$(VERSION).dmg

.PHONY: project build test core-test run screenshots release publish clean ios ios-run

# iCloud-Übertragung an die iOS-App (Issue #11). Die Entitlements mit iCloud-Container verlangen
# ein Provisioning-Profil, darum gelten sie nur für die App, nicht für die Widget-Erweiterung:
# - `make release` baut immer mit iCloud: Scripts/embed-icloud.sh bettet das Developer-ID-Profil
#   ICLOUD_PROFILE ein und signiert die App mit iCloud-Entitlements neu (Profil anlegen: CLAUDE.md).
#   `ICLOUD=0` baut ohne.
# - `make build` nur mit `ICLOUD=1`; dazu braucht der Debug-Build (Bundle-ID …debug) ein
#   Development-Profil mit iCloud, Name über PROVISIONING_PROFILE_SPECIFIER (TOKENSTATS_APP_* in
#   project.yml).
ICLOUD ?=
ICLOUD_PROFILE ?= Mac Team Direct Provisioning Profile: de.mahype.TokenStats
ICLOUD_SIGNING := $(if $(filter-out 0,$(ICLOUD)),TOKENSTATS_APP_ENTITLEMENTS=Config/TokenStats-iCloud.entitlements \
	$(if $(PROVISIONING_PROFILE_SPECIFIER),TOKENSTATS_APP_PROFILE="$(PROVISIONING_PROFILE_SPECIFIER)",),)
RELEASE_ICLOUD := $(if $(filter 0,$(ICLOUD)),,1)

project:
	xcodegen generate --quiet

# Debug-Builds signieren mit einem „Apple Development“-Zertifikat aus dem Schlüsselbund, sonst
# mit „Developer ID Application“, sonst ad hoc. Die Widgets brauchen die Team-Signatur: Die App
# Group heißt <Team-ID>.de.mahype.TokenStats.debug (project.yml, Debug), und macOS lässt nur
# Apps desselben Teams an den Container. Ad hoc signiert läuft die App, aber die Widgets bleiben
# bei „Token Stats öffnen“ – darum die Warnung bei build, run und test.
# Die Team-ID ist das OU des Zertifikats, nicht die Kennung in Klammern im Namen.
ifndef DEV_IDENTITY
DEV_IDENTITY := $(shell ids="$$(security find-identity -v -p codesigning 2>/dev/null)"; \
	id="$$(printf '%s\n' "$$ids" | sed -n 's/.*"\(Apple Development: [^"]*\)".*/\1/p' | head -1)"; \
	[ -n "$$id" ] || id="$$(printf '%s\n' "$$ids" | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -1)"; \
	printf '%s' "$$id")
endif
ifndef DEV_TEAM
DEV_TEAM := $(shell [ -n "$(DEV_IDENTITY)" ] && security find-certificate -c "$(DEV_IDENTITY)" -p 2>/dev/null | openssl x509 -noout -subject 2>/dev/null | sed -n 's/.*OU *= *\([A-Z0-9]*\).*/\1/p')
endif
DEBUG_SIGNING := $(if $(DEV_TEAM),CODE_SIGN_IDENTITY="$(DEV_IDENTITY)" DEVELOPMENT_TEAM=$(DEV_TEAM),)
ADHOC_WARNING := $(if $(DEV_TEAM),,@printf '\n\033[1;31m%s\033[0m\n%s\n\n' \
	"WARNUNG: ad hoc signiert – Widgets bekommen keine Daten." \
	"Kein Zertifikat „Apple Development“ oder „Developer ID Application“ mit Team-ID im Schlüsselbund (security find-identity -v -p codesigning)." >&2)

build: project
	$(ADHOC_WARNING)
	xcodebuild -project TokenStats.xcodeproj -scheme TokenStats -configuration Debug \
		-derivedDataPath $(BUILD_DIR) -quiet build $(DEBUG_SIGNING) $(ICLOUD_SIGNING)
	$(ADHOC_WARNING)

test: project
	$(ADHOC_WARNING)
	xcodebuild -project TokenStats.xcodeproj -scheme TokenStats -configuration Debug \
		-derivedDataPath $(BUILD_DIR) -quiet test $(DEBUG_SIGNING)

# Tests des gemeinsamen Kerns (Änderungserkennung, Timeline der Widgets) ohne Xcode: Mit den
# Command Line Tools findet `swift test` das Testing-Framework nicht von selbst.
CLT := /Library/Developer/CommandLineTools
CLT_TESTING := -Xswiftc -F -Xswiftc $(CLT)/Library/Developer/Frameworks \
	-Xlinker -rpath -Xlinker $(CLT)/Library/Developer/Frameworks -Xlinker -rpath -Xlinker $(CLT)/Library/Developer/usr/lib

core-test:
	cd Packages/TokenStatsCore && $(if $(wildcard $(DEVELOPER_DIR)/usr/bin/xcodebuild),swift test,DEVELOPER_DIR=$(CLT) swift test $(CLT_TESTING))

run: build
	-pkill -x "Token Stats"
	@while pgrep -qx "Token Stats"; do sleep 0.2; done; sleep 1
	open "$(APP)"
	$(ADHOC_WARNING)

# Rendert die README-Bilder nach screenshots/ (nur Demo-Werte).
screenshots: build
	-pkill -x "Token Stats"
	@while pgrep -qx "Token Stats"; do sleep 0.2; done
	TOKENSTATS_SCREENSHOTS="$(CURDIR)/screenshots" "$(APP)/Contents/MacOS/Token Stats"

# Release-Build (Universal: Apple Silicon und Intel) als DMG: mit Developer ID signiert,
# von Apple notarisiert und gestapelt. Ohne `-destination` baut Xcode 27 trotz
# ONLY_ACTIVE_ARCH=NO nur für die Architektur dieses Macs. Braucht das Zertifikat „Developer ID Application“
# im Schlüsselbund und das notarytool-Profil (siehe CLAUDE.md).
TEAM_ID := 2GA7DQ3P3Z
SIGN_IDENTITY ?= Developer ID Application
NOTARY_PROFILE ?= notary

release: project
	xcodebuild -project TokenStats.xcodeproj -scheme TokenStats -configuration Release \
		-destination 'generic/platform=macOS' -derivedDataPath $(BUILD_DIR) -quiet build \
		CODE_SIGN_IDENTITY="$(SIGN_IDENTITY)" DEVELOPMENT_TEAM=$(TEAM_ID) \
		OTHER_CODE_SIGN_FLAGS=--timestamp CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO
	Scripts/sign-sparkle.sh "$(RELEASE_APP)" "$(SIGN_IDENTITY)"
	$(if $(RELEASE_ICLOUD),Scripts/embed-icloud.sh "$(RELEASE_APP)" "$(SIGN_IDENTITY)" "$(ICLOUD_PROFILE)" $(TEAM_ID))
	codesign --verify --strict --deep "$(RELEASE_APP)"
	Scripts/make-dmg.sh "$(RELEASE_APP)" "$(DMG)"
	codesign --sign "$(SIGN_IDENTITY)" --timestamp "$(DMG)"
	xcrun notarytool submit "$(DMG)" --keychain-profile "$(NOTARY_PROFILE)" --wait
	xcrun stapler staple "$(DMG)"
	spctl --assess --type open --context context:primary-signature -vv "$(DMG)"
	shasum -a 256 "$(DMG)"

# Tag, GitHub-Release und Sparkle-Appcast für das DMG aus `make release`.
publish:
	Scripts/publish.sh

# iOS-App (Issue #11) im Simulator: bauen, installieren, mit Demo-Werten starten.
# Auf ein Gerät kommt sie nur mit Team-Signatur und Profil (Xcode, Signing & Capabilities).
SIMULATOR ?= iPhone 18 Pro
IOS_APP := $(BUILD_DIR)/Build/Products/Debug-iphonesimulator/Token Stats.app

ios: project
	xcodebuild -project TokenStats.xcodeproj -scheme TokenStatsiOS -configuration Debug \
		-destination 'platform=iOS Simulator,name=$(SIMULATOR)' -derivedDataPath $(BUILD_DIR) -quiet build

ios-run: ios
	xcrun simctl boot "$(SIMULATOR)" 2>/dev/null || true
	-open -b com.apple.iphonesimulator
	xcrun simctl install booted "$(IOS_APP)"
	SIMCTL_CHILD_TOKENSTATS_DEMO=1 xcrun simctl launch --terminate-running-process booted de.mahype.TokenStats >/dev/null

clean:
	rm -rf $(BUILD_DIR) TokenStats.xcodeproj
