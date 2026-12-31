#!/usr/bin/env bash
# Signs the macOS build with the Developer ID certificate, has Apple notarize it, and staples the
# tickets, so macOS opens YogurtSQL without a warning. Runs in the `macsign` job on macOS, in the
# "apple" environment (main branch only), and runs nothing from npm or crates.io.
#
#   macos-sign.sh <folder>   the folder holds YogurtSQL_<VERSION>_*.dmg and
#                            YogurtSQL_<VERSION>_universal.app.tar.gz from the build job;
#                            both are replaced by signed, notarized and stapled copies.
#
# Environment: VERSION, RUNNER_TEMP, APPLE_CERTIFICATE_P12 (base64 .p12), APPLE_CERTIFICATE_PASSWORD,
# APPLE_SIGNING_IDENTITY (the certificate's SHA-1, so no name is printed), APPLE_API_KEY_ID,
# APPLE_API_ISSUER, APPLE_API_PRIVATE_KEY (the .p8 text), APPLE_TEAM_ID.
#
# This log is public: nothing here prints the certificate's name or any secret. Tools run
# without their verbose flags, and checks use grep -q.
set -euo pipefail

dir="$1"
: "${VERSION:?}" "${RUNNER_TEMP:?}" "${APPLE_CERTIFICATE_P12:?}" "${APPLE_CERTIFICATE_PASSWORD:?}"
: "${APPLE_SIGNING_IDENTITY:?}" "${APPLE_API_KEY_ID:?}" "${APPLE_API_ISSUER:?}" "${APPLE_API_PRIVATE_KEY:?}"
: "${APPLE_TEAM_ID:?}"
id="$APPLE_SIGNING_IDENTITY"
work="$RUNNER_TEMP/macsign"
kc="$RUNNER_TEMP/yogurt-signing.keychain-db"
key="$work/notary.p8"
mnt=""

cleanup() {
  if [ -n "$mnt" ] && [ -d "$mnt" ]; then hdiutil detach "$mnt" -force -quiet || true; fi
  security delete-keychain "$kc" 2>/dev/null || true
  rm -rf "$work"
}
trap cleanup EXIT

rm -rf "$work"
mkdir -m 700 "$work"
cd "$dir"
shopt -s nullglob
dmgs=(YogurtSQL_"${VERSION}"_*.dmg)
tgz="YogurtSQL_${VERSION}_universal.app.tar.gz"
if [ "${#dmgs[@]}" -ne 1 ] || [ ! -f "$tgz" ]; then
  echo "::error::Expected one .dmg and $tgz in $dir."
  ls -l
  exit 1
fi
dmg="${dmgs[0]}"

echo "== Keychain"
kcpw=$(openssl rand -hex 24)
security create-keychain -p "$kcpw" "$kc"
security set-keychain-settings -lut 7200 "$kc"
security unlock-keychain -p "$kcpw" "$kc"
printf %s "$APPLE_CERTIFICATE_P12" | base64 --decode > "$work/cert.p12"
security import "$work/cert.p12" -k "$kc" -P "$APPLE_CERTIFICATE_PASSWORD" -T /usr/bin/codesign >/dev/null
rm -f "$work/cert.p12"
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$kcpw" "$kc" >/dev/null
# Put it first in the search list, keeping the runner's own keychains (Apple's CAs) after it.
existing=()
while IFS= read -r k; do existing+=("$(echo "$k" | sed -e 's/^[[:space:]]*"//' -e 's/"$//')"); done < <(security list-keychains -d user)
security list-keychains -d user -s "$kc" "${existing[@]}"
identities=$(security find-identity -v -p codesigning "$kc")
if ! grep -q "$id" <<<"$identities"; then
  echo "::error::The Developer ID certificate isn't usable for code signing (expired or revoked?)."
  exit 1
fi
printf %s "$APPLE_API_PRIVATE_KEY" > "$key"
chmod 600 "$key"

# notarize <file>: submits to Apple, waits, and prints only the result (and Apple's list of
# problems if it's refused).
notarize() {
  local file="$1" out status sub
  out=$(xcrun notarytool submit "$file" --key "$key" --key-id "$APPLE_API_KEY_ID" \
    --issuer "$APPLE_API_ISSUER" --wait --timeout 45m --output-format json 2>/dev/null) || true
  status=$(printf %s "$out" | python3 -c 'import json,sys
try: print(json.load(sys.stdin).get("status", ""))
except Exception: print("")')
  sub=$(printf %s "$out" | python3 -c 'import json,sys
try: print(json.load(sys.stdin).get("id", ""))
except Exception: print("")')
  echo "Notarization of $(basename "$file"): ${status:-no answer}"
  if [ "$status" != "Accepted" ]; then
    if [ -n "$sub" ]; then
      xcrun notarytool log "$sub" --key "$key" --key-id "$APPLE_API_KEY_ID" \
        --issuer "$APPLE_API_ISSUER" "$work/notary-log.json" >/dev/null 2>&1 || true
      python3 - "$work/notary-log.json" <<'PY' || true
import json, sys
log = json.load(open(sys.argv[1]))
print("Apple's summary:", log.get("statusSummary", ""))
for issue in log.get("issues") or []:
    print("-", issue.get("severity", ""), issue.get("path", ""), ":", issue.get("message", ""))
PY
    fi
    echo "::error::Apple refused to notarize $(basename "$file")."
    exit 1
  fi
}

sign() { codesign --force --options runtime --timestamp --sign "$id" "$@"; }

echo "== Sign the app"
mkdir "$work/app"
tar -xzf "$tgz" -C "$work/app"
app="$work/app/YogurtSQL.app"
[ -d "$app" ] || { echo "::error::YogurtSQL.app isn't in $tgz."; exit 1; }
main=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$app/Contents/Info.plist")
# Inside out: every other Mach-O file, then nested bundles, deepest first, then the app.
nested=0
while IFS= read -r f; do
  kind=$(file -b "$f")
  if grep -q 'Mach-O' <<<"$kind"; then sign "$f"; nested=$((nested + 1)); fi
done < <(find "$app/Contents" -type f ! -path "$app/Contents/MacOS/$main" \
  | awk '{ print gsub("/", "/"), $0 }' | sort -rn | cut -d' ' -f2-)
while IFS= read -r b; do sign "$b"; nested=$((nested + 1)); done < <(find "$app/Contents" -type d \
  \( -name '*.framework' -o -name '*.app' -o -name '*.xpc' -o -name '*.bundle' \) \
  | awk '{ print gsub("/", "/"), $0 }' | sort -rn | cut -d' ' -f2-)
# The hardened runtime closes the microphone: without this entitlement macOS refuses it and never
# asks the user. Voice input (0.4.10) is the only thing that needs one. It adds nothing else.
cat > "$work/app.entitlements" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>com.apple.security.device.audio-input</key>
  <true/>
</dict>
</plist>
PLIST
plutil -lint -s "$work/app.entitlements"
sign --entitlements "$work/app.entitlements" "$app"
echo "Signed the app and $nested files inside it."
codesign --verify --strict --deep "$app"
# The microphone needs both: the entitlement in the signature and the sentence macOS shows with its question.
granted=$(codesign -d --entitlements - --xml "$app" 2>/dev/null)
grep -q 'com.apple.security.device.audio-input' <<<"$granted" || { echo "::error::The app's signature lacks the microphone entitlement."; exit 1; }
/usr/libexec/PlistBuddy -c 'Print :NSMicrophoneUsageDescription' "$app/Contents/Info.plist" >/dev/null || { echo "::error::Info.plist doesn't say why the app uses the microphone."; exit 1; }
details=$(codesign -d --verbose=2 "$app" 2>&1)
grep -q "TeamIdentifier=$APPLE_TEAM_ID" <<<"$details" || { echo "::error::The app isn't signed by team $APPLE_TEAM_ID."; exit 1; }
grep -Eq 'flags=0x[0-9a-f]+\(.*runtime' <<<"$details" || { echo "::error::The app's signature lacks the hardened runtime."; exit 1; }

echo "== Notarize the app"
ditto -c -k --keepParent "$app" "$work/app.zip"
notarize "$work/app.zip"
xcrun stapler staple -q "$app"
xcrun stapler validate -q "$app"
spctl --assess --type execute "$app"
echo "macOS accepts the app."

echo "== Update bundle"
# Made the way the build job makes it: the .app folder at the archive's root, symlinks kept.
rm -f "$tgz"
python3 - "$app" "$tgz" <<'PY'
import os, sys, tarfile
src, dest = sys.argv[1], sys.argv[2]
with tarfile.open(dest, "w:gz", format=tarfile.GNU_FORMAT, dereference=False) as tar:
    tar.add(src, arcname=os.path.basename(src), recursive=True)
PY

echo "== Disk image"
# Keep Tauri's own disk image (its layout and background) and swap in the signed app.
rw="$work/rw.dmg"
hdiutil convert "$dmg" -format UDRW -o "$rw" -quiet
cur=$(hdiutil resize -limits "$rw" | tail -n 1 | awk '{ print $2 }')
hdiutil resize -sectors $((cur + 409600)) "$rw" -quiet
mnt=$(hdiutil attach "$rw" -readwrite -nobrowse -noautoopen | awk -F'\t' '/\/Volumes\// { print $NF }' | tail -n 1)
[ -d "$mnt/YogurtSQL.app" ] || { echo "::error::YogurtSQL.app isn't in $dmg."; exit 1; }
rm -rf "$mnt/YogurtSQL.app"
ditto "$app" "$mnt/YogurtSQL.app"
sync
hdiutil detach "$mnt" -quiet || { sleep 5; hdiutil detach "$mnt" -force -quiet; }
mnt=""
rm -f "$dmg"
hdiutil convert "$rw" -format UDZO -imagekey zlib-level=9 -o "$dmg" -quiet
codesign --force --timestamp --sign "$id" "$dmg"
notarize "$dmg"
xcrun stapler staple -q "$dmg"
xcrun stapler validate -q "$dmg"
spctl --assess --type open --context context:primary-signature "$dmg"
echo "macOS accepts the disk image."
ls -l
