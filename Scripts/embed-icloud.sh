#!/usr/bin/env bash
# Gibt dem Release-Build der Mac-App die iCloud-Berechtigung (Issue #11): bettet das
# Developer-ID-Profil ein und signiert die App mit Config/TokenStats-iCloud.entitlements neu.
#
# Warum nicht in xcodebuild: Das Profil legt Xcode beim Developer-ID-Export selbst an
# („Mac Team Direct Provisioning Profile: de.mahype.TokenStats“, Xcode-verwaltet), und
# Xcode-verwaltete Profile nimmt xcodebuild bei manueller Signierung nicht an. Automatische
# Signierung bräuchte ein Development-Profil und damit einen registrierten Mac. codesign
# selbst prüft das nicht; macOS prüft beim Start nur Profil, Zertifikat und Entitlements.
#
# Läuft nach sign-sparkle.sh (innen vor außen), signiert nur die App selbst und behält die
# Signaturen von Frameworks und Widget-Erweiterung.
#
# Aufruf: embed-icloud.sh "Token Stats.app" "Developer ID Application" "<Profilname>" <Team-ID>
set -euo pipefail

app="${1:?App-Pfad fehlt}"
identity="${2:?Signatur-Identität fehlt}"
profile_name="${3:?Profilname fehlt}"
team="${4:?Team-ID fehlt}"
container=iCloud.de.mahype.TokenStats
bundle_id=de.mahype.TokenStats
cd "$(dirname "$0")/.."

fail() { echo "Fehler: $*" >&2; exit 1; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# Neuestes gültiges Profil dieses Namens. Xcode legt seine Profile hier ab; ältere Xcode-
# Versionen und Downloads aus dem Portal unter MobileDevice.
profile=""
newest=0
now="$(date +%s)"
for dir in "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles" \
           "$HOME/Library/MobileDevice/Provisioning Profiles"; do
    [[ -d "$dir" ]] || continue
    for file in "$dir"/*.provisionprofile; do
        [[ -f "$file" ]] || continue
        security cms -D -i "$file" > "$work/p.plist" 2>/dev/null || continue
        name="$(/usr/libexec/PlistBuddy -c 'Print :Name' "$work/p.plist" 2>/dev/null)" || continue
        [[ "$name" == "$profile_name" ]] || continue
        app_id="$(/usr/libexec/PlistBuddy -c 'Print :Entitlements:com.apple.application-identifier' "$work/p.plist")"
        [[ "$app_id" == "$team.$bundle_id" ]] || continue
        expires="$(date -j -f '%a %b %d %T %Z %Y' "$(/usr/libexec/PlistBuddy -c 'Print :ExpirationDate' "$work/p.plist")" +%s 2>/dev/null || echo 0)"
        created="$(date -j -f '%a %b %d %T %Z %Y' "$(/usr/libexec/PlistBuddy -c 'Print :CreationDate' "$work/p.plist")" +%s 2>/dev/null || echo 0)"
        (( expires > now && created > newest )) || continue
        profile="$file"
        newest="$created"
    done
done
[[ -n "$profile" ]] || fail "Kein gültiges Profil „${profile_name}“ für $team.$bundle_id gefunden.
Anlegen: siehe CLAUDE.md, Abschnitt iCloud (einmaliger Developer-ID-Export mit Xcode)."

security cms -D -i "$profile" > "$work/p.plist"
grep -q "$container" "$work/p.plist" || fail "Profil „${profile_name}“ enthält $container nicht."

# Entitlements wie Xcode sie schreiben würde: $(APP_GROUP) aufgelöst, dazu die Umgebung –
# Developer-ID-Apps sprechen immer die Production-Umgebung von CloudKit an.
sed "s/\$(APP_GROUP)/$team.$bundle_id/" Config/TokenStats-iCloud.entitlements > "$work/app.entitlements"
/usr/libexec/PlistBuddy -c 'Add :com.apple.developer.icloud-container-environment string Production' "$work/app.entitlements"
/usr/libexec/PlistBuddy -c "Add :com.apple.application-identifier string $team.$bundle_id" "$work/app.entitlements"
/usr/libexec/PlistBuddy -c "Add :com.apple.developer.team-identifier string $team" "$work/app.entitlements"

cp "$profile" "$app/Contents/embedded.provisionprofile"
codesign --force --sign "$identity" --options runtime --timestamp \
    --entitlements "$work/app.entitlements" "$app"

entitlements="$(codesign -d --entitlements - --xml "$app" 2>/dev/null)"
grep -q "$container" <<<"$entitlements" || fail "$app trägt den Container $container nicht."
grep -q CloudKit <<<"$entitlements" || fail "$app trägt icloud-services CloudKit nicht."
echo "iCloud: $container mit CloudKit, Profil „${profile_name}“ eingebettet."
