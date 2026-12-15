#!/bin/bash
# Builds the sideload IPA on macOS, the same way the released IPAs are built.
#
#   ./build-ipa.sh /path/to/decrypted-Reddit.ipa
#
# Output: packages/RedditFilter_<Reddit version>-<RedditFilter version>.ipa (unsigned).
#
# Needs Xcode and Homebrew. Installs anything else that's missing, at the versions below.
set -euo pipefail

THEOS_COMMIT=6e7b8c40e0f5f9f5b2377800dc1e42cd2560d24a
THEOS_JAILED_COMMIT=2a861c0fbdf1306050c3a8bc02dc01e12ae9b3a3
INSERT_DYLIB_COMMIT=eb7278162af8fcc372e7f2946a2dee6a386b17d8
BREW_PACKAGES=(ldid-procursus dpkg xmlstarlet libplist)

cd "$(dirname "$0")"
ROOT=$PWD
TOOLS=$ROOT/.build
export THEOS=${THEOS:-$HOME/theos}

fail() { echo "Error: $1" >&2; exit 1; }
step() { echo "==> $1"; }

[ $# -eq 1 ] || fail "usage: ./build-ipa.sh /path/to/decrypted-Reddit.ipa"
IPA=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
[ -f "$IPA" ] || fail "IPA not found: $1"
[ "$(uname)" = Darwin ] || fail "this script runs on macOS"
# Use Xcode even when xcode-select points to the Command Line Tools.
if [ -z "${DEVELOPER_DIR:-}" ]; then
  DEVELOPER_DIR=$(xcode-select -p)
  [[ "$DEVELOPER_DIR" == *CommandLineTools* && -d /Applications/Xcode.app ]] &&
    DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
export DEVELOPER_DIR
xcrun --sdk iphoneos --show-sdk-path >/dev/null 2>&1 ||
  fail "Xcode's iOS SDK isn't available. Install Xcode, or set DEVELOPER_DIR to its Developer folder."

step "Checking Homebrew packages"
command -v brew >/dev/null || fail "Homebrew is required: https://brew.sh"
for package in "${BREW_PACKAGES[@]}"; do
  brew list --versions "$package" >/dev/null || brew install "$package"
done

step "Checking Theos"
if [ ! -d "$THEOS/.git" ]; then
  git clone https://github.com/theos/theos.git "$THEOS"
  git -C "$THEOS" checkout -q "$THEOS_COMMIT"
  git -C "$THEOS" submodule update -q --init --recursive
elif [ "$(git -C "$THEOS" rev-parse HEAD)" != "$THEOS_COMMIT" ]; then
  echo "Warning: Theos at $THEOS isn't at the tested commit ${THEOS_COMMIT:0:7}; builds may differ." >&2
fi

step "Checking theos-jailed"
JAILED_SRC=$TOOLS/theos-jailed
if [ ! -d "$JAILED_SRC/.git" ]; then
  git clone -q --recursive https://github.com/level3tjg/theos-jailed.git "$JAILED_SRC"
fi
if [ "$(git -C "$JAILED_SRC" rev-parse HEAD)" != "$THEOS_JAILED_COMMIT" ] || [ ! -d "$THEOS/mod/jailed" ]; then
  git -C "$JAILED_SRC" checkout -q "$THEOS_JAILED_COMMIT"
  git -C "$JAILED_SRC" submodule update -q --init --recursive
  "$JAILED_SRC/install"
fi

# theos-jailed ships an Intel-only insert_dylib, so build one for this Mac.
step "Checking insert_dylib"
INSERT_DYLIB=$TOOLS/insert_dylib
# Rebuilt when the pinned commit changes (the stamp says which one the cached build is from).
if [ ! -x "$INSERT_DYLIB" ] || [ "$(cat "$INSERT_DYLIB.commit" 2>/dev/null)" != "$INSERT_DYLIB_COMMIT" ]; then
  rm -rf "$TOOLS/insert_dylib-src"
  git clone -q https://github.com/Tyilo/insert_dylib.git "$TOOLS/insert_dylib-src"
  git -C "$TOOLS/insert_dylib-src" checkout -q "$INSERT_DYLIB_COMMIT"
  clang -O2 -o "$INSERT_DYLIB" "$TOOLS/insert_dylib-src/insert_dylib/main.c"
  echo "$INSERT_DYLIB_COMMIT" >"$INSERT_DYLIB.commit"
fi

CHECK=$(mktemp -d)
trap 'rm -rf "$CHECK"' EXIT
unzip -Z1 "$IPA" >"$CHECK/files"
APP_DIR=$(grep -oE '^Payload/[^/]+\.app/' "$CHECK/files" | sort -u | head -1)
unzip -p "$IPA" "${APP_DIR}Info.plist" >"$CHECK/Info.plist"
APP_VERSION=$(plutil -extract CFBundleShortVersionString raw -o - "$CHECK/Info.plist")
unzip -p "$IPA" "$APP_DIR$(plutil -extract CFBundleExecutable raw -o - "$CHECK/Info.plist")" >"$CHECK/binary"
otool -l "$CHECK/binary" >"$CHECK/load-commands" || fail "couldn't read the app's binary in the IPA"
grep -q 'cryptid 1' "$CHECK/load-commands" && fail "the IPA is encrypted; use a decrypted IPA"

step "Building RedditFilter for Reddit $APP_VERSION"
OUTPUT=packages/RedditFilter_$APP_VERSION-$(grep -E '^PACKAGE_VERSION = ' Makefile | cut -d' ' -f3).ipa
[ -e "$OUTPUT" ] && [ "$IPA" -ef "$OUTPUT" ] && fail "the input IPA is where the build writes its output; use Reddit's IPA"
rm -f "$OUTPUT" # so an IPA from an earlier build can't pass for this one
make clean >/dev/null
make package FINALPACKAGE=1 SIDELOADED=1 IPA="$IPA" APP_VERSION="$APP_VERSION" INSERT_DYLIB="$INSERT_DYLIB"

[ -f "$OUTPUT" ] || fail "the build didn't produce $OUTPUT"
unzip -Z1 "$OUTPUT" >"$CHECK/output-files"

# SideStore and AltStore don't re-sign extensions in Extensions/, so iOS rejects the install.
awk -v prefix="${APP_DIR}Extensions/" '
  index($0, prefix) == 1 {
    relative = substr($0, length(prefix) + 1)
    split(relative, parts, "/")
    if (parts[1] ~ /\.appex$/) print prefix parts[1] "/"
  }' "$CHECK/output-files" | sort -u >"$CHECK/extension-bundles"
while IFS= read -r appex; do
  unzip -p "$OUTPUT" "${appex}Info.plist" >"$CHECK/extension.plist"
  extension_point=$(plutil -extract EXAppExtensionAttributes.EXExtensionPointIdentifier raw \
    -o - "$CHECK/extension.plist" 2>/dev/null || true)
  if [ "$extension_point" = com.apple.crash-reporter.extension ]; then
    zip -qd "$OUTPUT" "${appex}*"
    unzip -Z1 "$OUTPUT" >"$CHECK/output-files"
    if grep -Fxq "$appex" "$CHECK/output-files"; then
      zip -qd "$OUTPUT" "$appex"
    fi
    step "Removed ExtensionKit crash reporter ${appex%/}"
  fi
done <"$CHECK/extension-bundles"

unzip -Z1 "$OUTPUT" >"$CHECK/output-files"
if ! grep -F "${APP_DIR}Extensions/" "$CHECK/output-files" |
  grep -Fvx "${APP_DIR}Extensions/" >/dev/null; then
  zip -qd "$OUTPUT" "${APP_DIR}Extensions/" || [ $? -eq 12 ]
fi

unzip -Z1 "$OUTPUT" >"$CHECK/output-files"
awk -v prefix="${APP_DIR}Extensions/" '
  index($0, prefix) == 1 {
    relative = substr($0, length(prefix) + 1)
    split(relative, parts, "/")
    if (parts[1] ~ /\.appex$/) print prefix relative
  }' "$CHECK/output-files" >"$CHECK/remaining-extensions"
[ ! -s "$CHECK/remaining-extensions" ] ||
  fail "an ExtensionKit extension is still in the IPA and SideStore/AltStore can't sign it"
awk -v prefix="${APP_DIR}PlugIns/" '
  index($0, prefix) == 1 {
    relative = substr($0, length(prefix) + 1)
    split(relative, parts, "/")
    if (parts[1] ~ /\.appex$/) print parts[1]
  }' "$CHECK/files" | sort -u >"$CHECK/source-plugins"
while IFS= read -r appex; do
  grep -Fq "${APP_DIR}PlugIns/$appex/" "$CHECK/output-files" ||
    fail "the $appex PlugIns extension is missing from $OUTPUT"
done <"$CHECK/source-plugins"
if [ "${SAFARI_EXTENSION:-1}" = 1 ]; then
  grep -Fq "${APP_DIR}PlugIns/RedditFilterSafari.appex/" "$CHECK/output-files" ||
    fail "RedditFilterSafari.appex is missing from $OUTPUT"
fi

for library in RedditFilter RedditSideloadFix; do
  grep -qE "^Payload/[^/]+\.app/Frameworks/$library\.dylib$" "$CHECK/output-files" ||
    fail "$library.dylib is missing from $OUTPUT"
done
step "Built $OUTPUT"
