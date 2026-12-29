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

  local plist_get
  plist_get() { /usr/libexec/PlistBuddy -c "Print :$2" "$1/Info.plist" 2>/dev/null || true; }
  local app_min_os app_short_ver app_build_ver app_exec app_minos
  app_min_os="$(plist_get "$app" MinimumOSVersion)"
  app_short_ver="$(plist_get "$app" CFBundleShortVersionString)"
  app_build_ver="$(plist_get "$app" CFBundleVersion)"
  app_exec="$(plist_get "$app" CFBundleExecutable)"
  [[ "$app_min_os" == "16.0" ]] || {
    echo "ERROR: CodaIOS.app MinimumOSVersion is '$app_min_os' (expected 16.0)!" >&2
    exit 1
  }
  app_minos="$(otool -l "$app/$app_exec" | awk '/LC_BUILD_VERSION/{f=1} f && /minos/{print $2; exit}')"
  [[ "$app_minos" == "16.0" ]] || {
    echo "ERROR: CodaIOS.app Mach-O minos is '$app_minos' (expected 16.0)!" >&2
    exit 1
  }
  echo "OK: CodaIOS.app MinimumOSVersion=16.0 minos=16.0 version=${app_short_ver} (${app_build_ver})"

  if [[ -d "$widget" ]]; then
    local widget_ent_out
    widget_ent_out="$(codesign -d --entitlements :- "$widget" 2>/dev/null || true)"
    echo "$widget_ent_out" | grep -q "group.wow.caicai.coda" || {
      echo "ERROR: CodaWidget.appex missing group.wow.caicai.coda entitlement!" >&2
      exit 1
    }
    echo "OK: CodaWidget.appex has group.wow.caicai.coda"

    local w_min_os w_short_ver w_build_ver w_exec w_minos
    w_min_os="$(plist_get "$widget" MinimumOSVersion)"
    w_short_ver="$(plist_get "$widget" CFBundleShortVersionString)"
    w_build_ver="$(plist_get "$widget" CFBundleVersion)"
    w_exec="$(plist_get "$widget" CFBundleExecutable)"
    [[ "$w_min_os" == "16.0" ]] || {
      echo "ERROR: CodaWidget.appex MinimumOSVersion is '$w_min_os' (expected 16.0)!" >&2
      exit 1
    }
    w_minos="$(otool -l "$widget/$w_exec" | awk '/LC_BUILD_VERSION/{f=1} f && /minos/{print $2; exit}')"
    [[ "$w_minos" == "16.0" ]] || {
      echo "ERROR: CodaWidget.appex Mach-O minos is '$w_minos' (expected 16.0)!" >&2
      exit 1
    }
    [[ "$w_short_ver" == "$app_short_ver" && "$w_build_ver" == "$app_build_ver" ]] || {
      echo "ERROR: Version mismatch! CodaIOS=${app_short_ver} (${app_build_ver}) vs CodaWidget=${w_short_ver} (${w_build_ver})" >&2
      exit 1
    }
    echo "OK: CodaWidget.appex MinimumOSVersion=16.0 minos=16.0 version=${w_short_ver} (${w_build_ver})"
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
