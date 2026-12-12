#!/bin/bash
# Opt-in, live check against the signed-in Mac's private Development database.
set -euo pipefail
cd "$(dirname "$0")/.."
source_app="build/macos/export/Open Authenticator.app"
codesign --verify --deep --strict "$source_app"
work=$(mktemp -d "$PWD/build/cloud-check.XXXXXXXX")
trap 'rm -r "$work"' EXIT
contents="$work/CloudChecks.app/Contents"
mkdir -p "$contents/MacOS"
cp "$source_app/Contents/"{Info.plist,embedded.provisionprofile} "$contents/"
plutil -replace CFBundleExecutable -string CloudChecks "$contents/Info.plist"
codesign -d --entitlements :- "$source_app" > "$work/entitlements.plist" 2>/dev/null
environment=$(/usr/libexec/PlistBuddy -c 'Print :com.apple.developer.icloud-container-environment' "$work/entitlements.plist")
test "$environment" = Development
# Only the shared Keychain and CloudKit transport are exercised.
for key in com.apple.security.application-groups com.apple.security.device.camera \
           com.apple.security.files.user-selected.read-only \
           com.apple.developer.authentication-services.autofill-credential-provider; do
  /usr/libexec/PlistBuddy -c "Delete :$key" "$work/entitlements.plist"
done
xcrun swiftc apple/SharedVault.swift apple/CloudVault.swift apple/Tests/CloudChecks.swift \
    -o "$contents/MacOS/CloudChecks"
codesign --sign "Apple Development" --entitlements "$work/entitlements.plist" "$work/CloudChecks.app"
codesign --verify --strict "$work/CloudChecks.app"
"$contents/MacOS/CloudChecks" "$@"
