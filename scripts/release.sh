#!/usr/bin/env bash
# Prepare a Spindle release on this Mac: tests -> universal build with the release identity ->
# dist/Spindle-VERSION.zip -> SHA-256 -> fill packaging/homebrew/spindle.rb.
# Nothing is published. No git, gh or tap command is run; the publish commands are only printed.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=""
APP="build/Spindle.app"
CASK="packaging/homebrew/spindle.rb"
BUNDLE_ID="io.github.seo650.spindle"
REPO="Seo650/Spindle"
TAP_NAME="Seo650/tap"

usage() {
  cat <<USAGE
Usage: scripts/release.sh VERSION [--help]
  VERSION  Release version in X.Y.Z form (for example 0.1.0)
Runs the tests, builds a universal app with --require-identity and --version VERSION,
zips it to dist/Spindle-VERSION.zip, prints its SHA-256, and writes the version and
SHA-256 into $CASK. It does not publish; it prints the commands to run by hand.
Signing uses SPINDLE_SIGN_IDENTITY or the "Spindle Release" identity (scripts/make-identity.sh).
USAGE
}

fail() { echo "Error: $*" >&2; exit 1; }

while [ "$#" -gt 0 ]; do
  case "$1" in
    --help|-h) usage; exit 0 ;;
    --*) echo "Error: unknown option: $1" >&2; usage >&2; exit 2 ;;
    *)
      [ -z "$VERSION" ] || { echo "Error: only one VERSION can be given: $1" >&2; usage >&2; exit 2; }
      VERSION="$1" ;;
  esac
  shift
done

[ -n "$VERSION" ] || { echo "Error: VERSION is required" >&2; usage >&2; exit 2; }
printf '%s' "$VERSION" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' \
  || fail "VERSION must be X.Y.Z: $VERSION"

TMP=""
cleanup() {
  if [ -n "$TMP" ] && [ -f "$TMP" ]; then rm -f "$TMP"; fi
}
trap cleanup EXIT

echo "(1) Tests"
scripts/test.sh

echo "(2) Build (universal, release identity)"
scripts/build-app.sh --universal --require-identity --version "$VERSION"

echo "(3) Bundle checks"
[ -d "$APP" ] || fail "build output not found: $APP"
codesign --verify --strict "$APP"
REQ="$(codesign -dr- "$APP" 2>&1 || true)"
printf '%s' "$REQ" | grep -q 'certificate leaf = H"' \
  || fail "designated requirement has no certificate leaf: $REQ"
if printf '%s' "$REQ" | grep -q 'cdhash'; then
  fail "bundle is signed ad-hoc (designated requirement uses cdhash): $REQ"
fi
ARCHS="$(lipo -archs "$APP/Contents/MacOS/Spindle")"
case "$ARCHS" in
  *arm64*x86_64*|*x86_64*arm64*) echo "  Architectures: $ARCHS" ;;
  *) fail "build is not universal: $ARCHS" ;;
esac
BUNDLE_VERSION="$(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist")"
[ "$BUNDLE_VERSION" = "$VERSION" ] \
  || fail "bundle version ($BUNDLE_VERSION) does not match VERSION ($VERSION)"
BUNDLE_ID_GOT="$(plutil -extract CFBundleIdentifier raw "$APP/Contents/Info.plist")"
[ "$BUNDLE_ID_GOT" = "$BUNDLE_ID" ] \
  || fail "bundle identifier ($BUNDLE_ID_GOT) is not $BUNDLE_ID"

echo "(4) Zip"
mkdir -p dist
ZIP="dist/Spindle-$VERSION.zip"
rm -f "$ZIP"
# --norsrc: without it the zip holds ._ files, and plain unzip then leaves an app with a broken signature.
ditto -c -k --norsrc --keepParent "$APP" "$ZIP"
LIST="$(unzip -Z1 "$ZIP")"
FIRST_SEGMENTS="$(printf '%s\n' "$LIST" | awk -F/ 'NF {print $1}' | sort -u)"
[ "$FIRST_SEGMENTS" = "Spindle.app" ] \
  || fail "zip top level is not a single Spindle.app: $FIRST_SEGMENTS"
VERIFY="$(mktemp -d)"
unzip -q "$ZIP" -d "$VERIFY"
codesign --verify --deep --strict "$VERIFY/Spindle.app" || fail "the signature is broken after unzipping: $VERIFY"
rm -rf "$VERIFY"
ZIP_HASH="$(shasum -a 256 "$ZIP" | awk '{print $1}')"
printf '%s' "$ZIP_HASH" | grep -Eq '^[0-9a-f]{64}$' \
  || fail "could not read the SHA-256 of $ZIP: $ZIP_HASH"
echo "  Zip: $ZIP"
echo "  SHA-256: $ZIP_HASH"

echo "(5) Homebrew cask"
[ -f "$CASK" ] || fail "cask not found: $CASK"
TMP="$(mktemp "packaging/homebrew/.spindle.rb.XXXXXX")"
sed -e "s/^  version \".*\"/  version \"$VERSION\"/" \
    -e "s/^  sha256 \".*\"/  sha256 \"$ZIP_HASH\"/" \
    "$CASK" > "$TMP"
ruby -c "$TMP" >/dev/null || fail "rendered cask has a Ruby syntax error"
grep -q "^  version \"$VERSION\"\$" "$TMP" || fail "cask version was not filled in"
grep -q "^  sha256 \"$ZIP_HASH\"\$" "$TMP" || fail "cask sha256 was not filled in"
mv "$TMP" "$CASK"
chmod 644 "$CASK"
TMP=""
echo "  Updated: $CASK (version $VERSION)"

echo
echo "Release files are ready. Nothing has been published."
echo "To publish Spindle $VERSION, run these commands by hand:"
cat <<EOF

  # 1. Create the GitHub repository and push the source (first release only)
  git init -b main && git add -A && git commit -m "Spindle $VERSION"
  gh repo create $REPO --public --source . --remote origin --push

  # 2. Tag this version and push the tag
  git tag "v$VERSION"
  git push origin "v$VERSION"

  # 3. Create the GitHub release with the zip
  gh release create "v$VERSION" "$ZIP" --repo $REPO --title "Spindle $VERSION" --generate-notes

  # 4. Copy the cask to the tap repository and push it
  TAP="\$(brew --repository $TAP_NAME)"
  cp "$CASK" "\$TAP/Casks/spindle.rb"
  git -C "\$TAP" add Casks/spindle.rb
  git -C "\$TAP" commit -m "spindle $VERSION"
  git -C "\$TAP" push
EOF
