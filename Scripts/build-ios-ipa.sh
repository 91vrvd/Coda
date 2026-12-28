#!/usr/bin/env bash
# Builds and/or verifies an unsigned/TrollStore-ready Coda iOS IPA with guaranteed
# App Group entitlements on BOTH CodaIOS.app and PlugIns/CodaWidget.appex.
#
# Usage:
#   Scripts/build-ios-ipa.sh [--public|--personal] [--verify-only <path/to.ipa>] [--output <path/to.ipa>]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT"

MODE="public"
VERIFY_ONLY=""
OUT_IPA=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --public) MODE="public"; shift ;;
    --personal) MODE="personal"; shift ;;
    --verify-only) VERIFY_ONLY="$2"; shift 2 ;;
    --output) OUT_IPA="$2"; shift 2 ;;
    *) echo "Unknown arg: $1" >&2; exit 2 ;;
  esac
done

APP_ENT="$ROOT/Sources/iOS&iPadOS/Config/CodaIOS.entitlements"
WIDGET_ENT="$ROOT/ios/CodaWidget/CodaWidget.entitlements"

verify_ipa() {
  local ipa="$1"
  local tmp
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' RETURN
  unzip -q "$ipa" -d "$tmp"
  local app
  app="$(find "$tmp/Payload" -maxdepth 1 -name '*.app' | head -n1)"
  [[ -n "$app" ]] || { echo "ERROR: no .app in $ipa" >&2; exit 1; }
  local widget="$app/PlugIns/CodaWidget.appex"

  echo "=== Checking entitlements for $ipa ==="
  local app_ent_out
  app_ent_out="$(codesign -d --entitlements :- "$app" 2>/dev/null || true)"
  echo "$app_ent_out" | grep -q "group.wow.caicai.coda" || {
    echo "ERROR: CodaIOS.app missing group.wow.caicai.coda entitlement!" >&2
    exit 1
  }
  echo "OK: CodaIOS.app has group.wow.caicai.coda"

  if [[ -d "$widget" ]]; then
    local widget_ent_out
    widget_ent_out="$(codesign -d --entitlements :- "$widget" 2>/dev/null || true)"
    echo "$widget_ent_out" | grep -q "group.wow.caicai.coda" || {
      echo "ERROR: CodaWidget.appex missing group.wow.caicai.coda entitlement!" >&2
      exit 1
    }
    echo "OK: CodaWidget.appex has group.wow.caicai.coda"
  fi

  if [[ "$MODE" == "public" ]]; then
    if find "$app" -name '*.codaplugin' -o -name '*.debug.dylib' | grep -q .; then
      echo "ERROR: Public IPA contains forbidden .codaplugin or .debug.dylib!" >&2
      find "$app" -name '*.codaplugin' -o -name '*.debug.dylib' >&2
      exit 1
    fi
    echo "OK: Public IPA clean (zero .codaplugin, zero .debug.dylib)"
  fi
}

if [[ -n "$VERIFY_ONLY" ]]; then
  verify_ipa "$VERIFY_ONLY"
  exit 0
fi

DERIVED="$(mktemp -d)"
trap 'rm -rf "$DERIVED"' EXIT

echo "=== Building CodaIOS (Release, generic/platform=iOS) ==="
xcodebuild -project "$ROOT/ios/CodaIOS.xcodeproj" \
  -scheme CodaIOS \
  -configuration Release \
  -destination "generic/platform=iOS" \
  -derivedDataPath "$DERIVED" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  ENABLE_DEBUG_DYLIB=NO \
  build

APP_SRC="$DERIVED/Build/Products/Release-iphoneos/CodaIOS.app"
[[ -d "$APP_SRC" ]] || { echo "ERROR: build product missing at $APP_SRC" >&2; exit 1; }

STAGE="$DERIVED/Payload"
mkdir -p "$STAGE"
cp -a "$APP_SRC" "$STAGE/CodaIOS.app"

# CRITICAL: TrollStore & AltStore/SideStore inspect embedded Mach-O entitlements.
# When Xcode builds with CODE_SIGNING_ALLOWED=NO, NO entitlements plist is embedded,
# which silently strips `group.wow.caicai.coda` and breaks Widgets & Live Activities!
if [[ -d "$STAGE/CodaIOS.app/PlugIns/CodaWidget.appex" ]]; then
  codesign --force --sign - --entitlements "$WIDGET_ENT" "$STAGE/CodaIOS.app/PlugIns/CodaWidget.appex"
fi
codesign --force --sign - --entitlements "$APP_ENT" "$STAGE/CodaIOS.app"

if [[ -z "$OUT_IPA" ]]; then
  OUT_IPA="$ROOT/.build/Coda-iOS-${MODE}.ipa"
fi
mkdir -p "$(dirname "$OUT_IPA")"
rm -f "$OUT_IPA"
(cd "$DERIVED" && zip -qry "$OUT_IPA" Payload)

verify_ipa "$OUT_IPA"
echo "=== Built & verified $OUT_IPA ==="
