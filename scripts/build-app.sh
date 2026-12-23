#!/usr/bin/env bash
# Build build/Spindle.app from the SwiftPM product and sign it.
# Signing: the SPINDLE_SIGN_IDENTITY identity (default "Spindle Release") when it exists in the
# keychain, else an ad-hoc signature with a warning.
set -euo pipefail
cd "$(dirname "$0")/.."

PRODUCT="Spindle"
BUNDLE_ID="io.github.seo650.spindle"
APP="build/Spindle.app"
PLIST="Resources/Spindle-Info.plist"
ICON_ICNS="Resources/Assets/AppIcon.icns"
ICON_PNG="Resources/Assets/app-icon.png"

CONFIG="release"
ARCH_FLAGS=(--arch arm64)
FORCE_ADHOC=0
REQUIRE_IDENTITY=0
VERSION_OVERRIDE=""

usage() {
  cat <<USAGE
Usage: scripts/build-app.sh [--universal] [--debug] [--adhoc]
                            [--require-identity] [--version X.Y.Z] [--help]
  --universal          Build for Apple silicon and Intel (default: arm64 only)
  --debug              Build the debug configuration (default: release)
  --adhoc              Sign ad-hoc even if a signing identity exists
  --require-identity   Fail when the signing identity is not found (no ad-hoc fallback)
  --version X.Y.Z      Set CFBundleShortVersionString in the bundle copy only
                       (the source Info.plist is not changed)
  --help               Show this help
Environment:
  SPINDLE_SIGN_IDENTITY  Signing identity name (default: Spindle Release)
USAGE
}

die() { echo "Error: $*" >&2; exit 1; }

while [ "$#" -gt 0 ]; do
  case "$1" in
    --universal) ARCH_FLAGS=(--arch arm64 --arch x86_64) ;;
    --debug) CONFIG="debug" ;;
    --adhoc) FORCE_ADHOC=1 ;;
    --require-identity) REQUIRE_IDENTITY=1 ;;
    --version)
      [ "$#" -ge 2 ] || { echo "Error: --version needs a value" >&2; usage >&2; exit 2; }
      VERSION_OVERRIDE="$2"; shift ;;
    --version=*) VERSION_OVERRIDE="${1#--version=}" ;;
    --help|-h) usage; exit 0 ;;
    *) echo "Error: unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
  shift
done

# Validate options before building anything.
if [ -n "$VERSION_OVERRIDE" ] && ! printf '%s' "$VERSION_OVERRIDE" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'; then
  echo "Error: --version must be X.Y.Z: $VERSION_OVERRIDE" >&2
  exit 2
fi
if [ "$REQUIRE_IDENTITY" -eq 1 ] && [ "$FORCE_ADHOC" -eq 1 ]; then
  die "--adhoc and --require-identity cannot be used together"
fi

IDENTITY_NAME="${SPINDLE_SIGN_IDENTITY:-Spindle Release}"
EXPLICIT_IDENTITY=0
if [ -n "${SPINDLE_SIGN_IDENTITY:-}" ]; then EXPLICIT_IDENTITY=1; fi

# Keep the platform_version linker flags and check the result in LC_BUILD_VERSION below.
# The minimum matches platforms: [.macOS(.v14)] in Package.swift; the SDK value is the real SDK version.
MIN_OS="14.0"
SDKVER="$(xcrun --show-sdk-version)"
SDK_FLAGS=(-Xlinker -platform_version -Xlinker macos -Xlinker "$MIN_OS" -Xlinker "$SDKVER")

swift build -c "$CONFIG" "${ARCH_FLAGS[@]}" "${SDK_FLAGS[@]}" --product "$PRODUCT"
BIN="$(swift build -c "$CONFIG" "${ARCH_FLAGS[@]}" "${SDK_FLAGS[@]}" --show-bin-path)/$PRODUCT"
[ -f "$BIN" ] || die "built binary not found: $BIN"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$PRODUCT"

# Release binaries keep linker debug symbols with build paths; strip before signing.
if [ "$CONFIG" = "release" ]; then
  strip -S "$APP/Contents/MacOS/$PRODUCT"
fi

plutil -lint "$PLIST" >/dev/null
cp "$PLIST" "$APP/Contents/Info.plist"
# Version override applies to the bundle copy only (used by release.sh). Keep it before signing.
if [ -n "$VERSION_OVERRIDE" ]; then
  plutil -replace CFBundleShortVersionString -string "$VERSION_OVERRIDE" "$APP/Contents/Info.plist"
fi

# LC_BUILD_VERSION check: minos must be 14.0 and sdk must be the real SDK version (not 14.0).
BUILD_VERSION="$(otool -l "$APP/Contents/MacOS/$PRODUCT" | grep -A4 LC_BUILD_VERSION || true)"
GOT_MINOS="$(printf '%s\n' "$BUILD_VERSION" | awk '$1 == "minos" {print $2; exit}')"
GOT_SDK="$(printf '%s\n' "$BUILD_VERSION" | awk '$1 == "sdk" {print $2; exit}')"
if [ "$GOT_MINOS" != "$MIN_OS" ] || [ -z "$GOT_SDK" ] || [ "$GOT_SDK" = "14.0" ] || [ "$GOT_SDK" != "$SDKVER" ]; then
  die "LC_BUILD_VERSION mismatch (minos ${GOT_MINOS:-missing}, sdk ${GOT_SDK:-missing}); expected minos $MIN_OS, sdk $SDKVER"
fi

RES="$APP/Contents/Resources"

for d in Resources/*.lproj; do
  [ -d "$d" ] || die "no .lproj folders found in Resources"
  cp -R "$d" "$RES/"
done

# App icon: a prebuilt icns is copied as is; a PNG source is converted when no icns exists.
ICON_TMP=""
cleanup() {
  if [ -n "$ICON_TMP" ] && [ -d "$ICON_TMP" ]; then rm -rf "$ICON_TMP"; fi
}
trap cleanup EXIT
if [ -f "$ICON_ICNS" ]; then
  cp "$ICON_ICNS" "$RES/AppIcon.icns"
elif [ -f "$ICON_PNG" ]; then
  ICON_TMP="$(mktemp -d)"
  ICONSET="$ICON_TMP/AppIcon.iconset"
  mkdir -p "$ICONSET"
  for sz in 16 32 128 256 512; do
    sips -z "$sz" "$sz" "$ICON_PNG" --out "$ICONSET/icon_${sz}x${sz}.png" >/dev/null
    sips -z "$((sz * 2))" "$((sz * 2))" "$ICON_PNG" --out "$ICONSET/icon_${sz}x${sz}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o "$RES/AppIcon.icns"
else
  die "app icon not found: $ICON_ICNS (or PNG source $ICON_PNG)"
fi
cp Resources/Assets/obsidian-mark.svg "$RES/"
[ -s "$RES/AppIcon.icns" ] || die "AppIcon.icns was not created in the bundle"

plutil -lint "$APP/Contents/Info.plist"
# Lint the copies inside the bundle so a missing or broken file stops the build.
for f in "$RES"/*.lproj/InfoPlist.strings; do
  [ -f "$f" ] || die "InfoPlist.strings missing in a .lproj folder: $f"
  plutil -lint "$f"
done
for f in "$RES"/*.lproj/Localizable.strings; do
  [ -f "$f" ] || continue
  plutil -lint "$f"
done
# The declared CFBundleLocalizations must match the number of .lproj folders in the bundle.
WANT_LPROJ="$(plutil -extract CFBundleLocalizations raw "$PLIST")"
APP_LPROJ="$(find "$RES" -maxdepth 1 -type d -name '*.lproj' | wc -l | tr -d ' ')"
if [ "$WANT_LPROJ" -ne "$APP_LPROJ" ]; then
  die "lproj count mismatch: CFBundleLocalizations has $WANT_LPROJ, bundle has $APP_LPROJ"
fi

# Look up the identity WITHOUT -v: the certificate is self-signed and not trusted, so the
# "valid identities only" list (-v) leaves it out.
SHA1="$(security find-identity -p codesigning | grep -F "\"$IDENTITY_NAME\"" | awk '{print $2}' | head -n1 || true)"
if [ -n "$SHA1" ] && ! printf '%s' "$SHA1" | grep -Eq '^[0-9A-Fa-f]{40}$'; then
  die "could not read the hash of identity \"$IDENTITY_NAME\": $SHA1"
fi

if [ "$REQUIRE_IDENTITY" -eq 1 ] && [ -z "$SHA1" ]; then
  if [ "$EXPLICIT_IDENTITY" -eq 1 ]; then
    die "signing identity \"$IDENTITY_NAME\" (SPINDLE_SIGN_IDENTITY) was not found in the keychain"
  fi
  die "signing identity \"$IDENTITY_NAME\" was not found in the keychain; create it with scripts/make-identity.sh"
fi

MODE="ADHOC"
if [ -n "$SHA1" ] && [ "$FORCE_ADHOC" -eq 0 ]; then
  codesign --force --options runtime --timestamp=none --identifier "$BUNDLE_ID" \
    --sign "$SHA1" \
    --requirements "=designated => identifier \"$BUNDLE_ID\" and certificate leaf = H\"$SHA1\"" \
    "$APP"
  MODE="IDENTITY"
else
  codesign --force --sign - --identifier "$BUNDLE_ID" "$APP"
  if [ "$FORCE_ADHOC" -eq 1 ]; then
    echo "Warning: signing ad-hoc because --adhoc was given." >&2
  elif [ "$EXPLICIT_IDENTITY" -eq 1 ]; then
    echo "Warning: signing ad-hoc because identity \"$IDENTITY_NAME\" (SPINDLE_SIGN_IDENTITY) was not found in the keychain." >&2
  else
    echo "Warning: signing ad-hoc because identity \"$IDENTITY_NAME\" was not found in the keychain." >&2
    echo "         To sign with a stable identity, run scripts/make-identity.sh." >&2
  fi
fi

codesign --verify --strict "$APP"

codesign -dr- "$APP" 2>&1 || true
echo "Signing mode: $MODE"
if [ "$MODE" = "IDENTITY" ]; then
  echo "Signing identity: $IDENTITY_NAME"
fi
echo "App: $APP"
