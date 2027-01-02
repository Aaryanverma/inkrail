#!/bin/bash
# Install or renew this checkout in place. Do not uninstall the old copy:
# its Documents directory may contain the only copy of the user's letters.
set -euo pipefail
cd "$(dirname "$0")/.."
output="$PWD/.build/ipad-device"

device="${INKRAIL_IPAD_UDID:-}"
if [[ -z "$device" ]]; then
    device="$(xcrun devicectl list devices \
        --filter 'hardwareProperties.reality == "physical" AND hardwareProperties.productFamily == "iPad" AND connectionProperties.pairingState == "paired"' \
        --hide-default-columns --columns hardwareProperties.udid |
        awk 'NF == 1 && $1 ~ /^[A-Fa-f0-9]+-[A-Fa-f0-9]+$/ {print $1}')"
fi
if [[ ! "$device" =~ ^[A-Fa-f0-9-]{20,40}$ ]]; then
    echo "Connect one paired iPad or set INKRAIL_IPAD_UDID to its Xcode device identifier." >&2
    exit 1
fi

team="${DEVELOPMENT_TEAM:-}"
if [[ -z "$team" ]]; then
    team="$(security find-certificate -a -c 'Apple Development' -p |
        openssl crl2pkcs7 -nocrl -certfile /dev/stdin |
        openssl pkcs7 -print_certs -noout |
        sed -nE 's/^subject=.*OU[ ]*=[ ]*([A-Z0-9]{10}).*/\1/p' | sort -u)"
fi
if [[ ! "$team" =~ ^[A-Z0-9]{10}$ ]]; then
    echo "Select a signing team in Xcode or run this script with DEVELOPMENT_TEAM set to your Apple development team ID." >&2
    exit 1
fi

echo "Building Inkrail for the paired iPad. Keep it unlocked."
xcodebuild -quiet -project iPad/Inkrail.xcodeproj -scheme Inkrail -configuration Release \
    -destination "platform=iOS,id=$device" -derivedDataPath "$output" \
    -allowProvisioningUpdates -allowProvisioningDeviceRegistration DEVELOPMENT_TEAM="$team" build
app="$output/Build/Products/Release-iphoneos/Inkrail.app"
codesign --verify --strict "$app"
xcrun devicectl device install app --device "$device" "$app" --timeout 120
expiry="$(security cms -D -i "$app/embedded.mobileprovision" | plutil -extract ExpirationDate raw -)"
echo "Inkrail installed. This signing profile expires $expiry."
echo "To refresh the app, run this command again. Keep the installed app and your letters in place."
