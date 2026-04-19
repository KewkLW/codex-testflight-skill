#!/usr/bin/env bash
set -euo pipefail

expand_path() {
    local value="${1:-}"
    if [[ -z "$value" ]]; then
        printf '%s\n' ""
    elif [[ "$value" == "~" ]]; then
        printf '%s\n' "$HOME"
    elif [[ "$value" == ~/* ]]; then
        printf '%s\n' "$HOME/${value#~/}"
    else
        printf '%s\n' "$value"
    fi
}

PROJECT_DIR="$(expand_path "${TF_PROJECT_DIR:-$(pwd)}")"
DEFAULT_IOS_DIR="${PROJECT_DIR}/ios/App"
IOS_DIR="$(expand_path "${TF_IOS_DIR:-$DEFAULT_IOS_DIR}")"
BUILD_DIR="${PROJECT_DIR}/build"
DERIVED_DATA="${PROJECT_DIR}-dd"
SCHEME="${TF_SCHEME:-App}"
XCODEPROJ="${TF_XCODEPROJ:-App.xcodeproj}"
KEYCHAIN="$(expand_path "${TF_KEYCHAIN:-$HOME/Library/Keychains/login.keychain-db}")"
KEYCHAIN_PASS="${TF_KEYCHAIN_PASS:-}"
API_KEY="${TF_API_KEY:-}"
API_ISSUER="${TF_API_ISSUER:-}"
TEAM_ID="${TF_TEAM_ID:-}"
PBXPROJ_PATH="${IOS_DIR}/${XCODEPROJ}/project.pbxproj"

export PATH=/opt/homebrew/bin:/usr/local/bin:$PATH

for var_name in API_KEY API_ISSUER TEAM_ID; do
    if [[ -z "${!var_name}" ]]; then
        echo "error: ${var_name} is not set" >&2
        exit 1
    fi
done

for tool_name in xcodebuild xcrun security grep sed; do
    if ! command -v "$tool_name" >/dev/null 2>&1; then
        echo "error: required tool not found: $tool_name" >&2
        exit 1
    fi
done

if [[ ! -f "$PBXPROJ_PATH" ]]; then
    echo "error: Xcode project file not found: $PBXPROJ_PATH" >&2
    exit 1
fi

echo "=== TestFlight Deploy ==="

if [[ -n "${1:-}" ]]; then
    BUILD_NUM="$1"
else
    CURRENT="$(sed -nE 's/.*CURRENT_PROJECT_VERSION = ([0-9]+);/\1/p' "$PBXPROJ_PATH" | head -n 1)"
    if [[ -z "$CURRENT" ]]; then
        echo "error: unable to determine CURRENT_PROJECT_VERSION from $PBXPROJ_PATH" >&2
        exit 1
    fi
    BUILD_NUM="$((CURRENT + 1))"
fi

sed -i '' "s/CURRENT_PROJECT_VERSION = [0-9]*;/CURRENT_PROJECT_VERSION = ${BUILD_NUM};/g" "$PBXPROJ_PATH"
echo "[1/5] Build number: ${BUILD_NUM}"

if [[ -n "$KEYCHAIN_PASS" ]]; then
    security unlock-keychain -p "$KEYCHAIN_PASS" "$KEYCHAIN"
    security default-keychain -s "$KEYCHAIN"
    security list-keychains -d user -s "$KEYCHAIN"
    security set-key-partition-list -S apple-tool:,apple:,codesign:,unsigned: -s -k "$KEYCHAIN_PASS" "$KEYCHAIN" >/dev/null 2>&1
    echo "[2/5] Keychain unlocked"
else
    echo "[2/5] Keychain unlock skipped (no TF_KEYCHAIN_PASS provided)"
fi

mkdir -p "$BUILD_DIR"
rm -rf "$BUILD_DIR/App.xcarchive" "$BUILD_DIR/export"
cd "$IOS_DIR"

CODESIGN_FLAGS=()
if [[ -n "$KEYCHAIN_PASS" ]]; then
    CODESIGN_FLAGS=(OTHER_CODE_SIGN_FLAGS="--keychain $KEYCHAIN")
fi

xcodebuild -scheme "$SCHEME" -project "$XCODEPROJ" -configuration Release \
    -archivePath "$BUILD_DIR/App.xcarchive" \
    -destination 'generic/platform=iOS' \
    -derivedDataPath "$DERIVED_DATA" \
    "${CODESIGN_FLAGS[@]}" \
    archive -quiet
echo "[3/5] Archive succeeded"

cat >"$BUILD_DIR/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key>
    <string>app-store-connect</string>
    <key>teamID</key>
    <string>${TEAM_ID}</string>
    <key>signingStyle</key>
    <string>automatic</string>
    <key>destination</key>
    <string>export</string>
</dict>
</plist>
PLIST

xcodebuild -exportArchive \
    -archivePath "$BUILD_DIR/App.xcarchive" \
    -exportPath "$BUILD_DIR/export" \
    -exportOptionsPlist "$BUILD_DIR/ExportOptions.plist" \
    -allowProvisioningUpdates -quiet
echo "[4/5] Export succeeded"

IPA_FILE="$(find "$BUILD_DIR/export" -name "*.ipa" -print -quit)"
if [[ -z "$IPA_FILE" ]]; then
    echo "error: no IPA found in $BUILD_DIR/export" >&2
    exit 1
fi

xcrun altool --upload-app \
    -f "$IPA_FILE" \
    --type ios \
    --apiKey "$API_KEY" \
    --apiIssuer "$API_ISSUER" 2>&1 | grep -E 'SUCCEEDED|FAILED|Delivery UUID|Transferred'
echo "[5/5] Upload complete"

echo
echo "Build (${BUILD_NUM}) submitted to TestFlight."
