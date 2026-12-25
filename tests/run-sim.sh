#!/bin/sh
# Runs tests/NetworkTests.m in the iOS Simulator: the real network hook from src/Tweak.xm against stubbed
# Reddit responses, with Show removed's archive (src/ArchiveRestore.m) and button (src/ArchiveAsk.x). Needs
# Xcode, Theos (for its Logos preprocessor) and a booted simulator, or pass a simulator's ID. Built with DEBUG_MENU's flag for the login notes (the tests turn Diagnostics on), and as a
# sideloaded build, so the app's own password login is tested with a stand-in for the browser sheet.
# Also runs tests/ColoredCommentsTests.mm on the color rules in src/ColoredComments.x, and tests of the hooks
# in src/ArticleSafari.x, src/NotificationsPrompt.x, src/ProfileCommentsRefresh.x, src/FeedSwipe.x and src/LiquidGlass.m.
set -eu
cd "$(dirname "$0")/.."
: "${THEOS:=$HOME/theos}"
: "${DEVELOPER_DIR:=/Applications/Xcode.app/Contents/Developer}"
export DEVELOPER_DIR
device=${1:-booted}
test_dir=$(mktemp -d "${TMPDIR:-/tmp}/redditfilter-sim-tests.XXXXXX")
trap 'rm -rf "$test_dir"' EXIT HUP INT TERM

flags="-target arm64-apple-ios16.0-simulator -fobjc-arc -Isrc -Isrc/include -DREDDITFILTER_DEBUG=1 -DRF_SIDELOADED=1"
"$THEOS/bin/logos.pl" -c generator=internal src/Tweak.xm >"$test_dir/Tweak.mm"
xcrun --sdk iphonesimulator clang++ $flags -Wno-module-import-in-extern-c -c "$test_dir/Tweak.mm" -o "$test_dir/Tweak.o"
"$THEOS/bin/logos.pl" -c generator=internal src/TrackerBlock.x >"$test_dir/TrackerBlock.m"
"$THEOS/bin/logos.pl" -c generator=internal src/ArchiveAsk.x >"$test_dir/ArchiveAsk.m"
xcrun --sdk iphonesimulator clang $flags -framework UIKit -framework CoreGraphics -framework Network -lc++ \
  -DRF_VERSION='"1.3.4"' src/ArchiveRestore.m src/FeedCache.m src/SavedPosts.m src/ProfileFavourites.m src/JSONFilter.m src/RFStats.m src/Redgifs.m src/UpdateChecker.m src/RFVersion.m src/LiquidGlass.m RedditSideloadFix/fishhook/fishhook.c tests/NetworkTests.m \
  "$test_dir/TrackerBlock.m" "$test_dir/ArchiveAsk.m" -x objective-c src/DebugMenu.x -x none "$test_dir/Tweak.o" \
  -o "$test_dir/NetworkTests"
cp "$test_dir/NetworkTests" "$test_dir/ShowRemovedTests"
xcrun simctl spawn "$device" "$test_dir/ShowRemovedTests" show-removed &
show_removed=$!
xcrun simctl spawn "$device" "$test_dir/NetworkTests"
wait $show_removed

"$THEOS/bin/logos.pl" -c generator=internal src/ColoredComments.x >"$test_dir/ColoredComments.mm"
xcrun --sdk iphonesimulator clang++ $flags -framework UIKit -framework CoreGraphics -DCOLORED_COMMENTS_SOURCE="\"$test_dir/ColoredComments.mm\"" \
  tests/ColoredCommentsTests.mm -o "$test_dir/ColoredCommentsTests"
xcrun simctl spawn "$device" "$test_dir/ColoredCommentsTests"

"$THEOS/bin/logos.pl" -c generator=internal src/ArticleSafari.x >"$test_dir/ArticleSafari.mm"
xcrun --sdk iphonesimulator clang++ $flags -framework UIKit -framework SafariServices -framework WebKit -framework CoreGraphics \
  -DARTICLE_SAFARI_SOURCE="\"$test_dir/ArticleSafari.mm\"" \
  tests/ArticleSafariTests.mm -x objective-c src/DebugMenu.x -x none -o "$test_dir/ArticleSafariTests"
xcrun simctl spawn "$device" "$test_dir/ArticleSafariTests"

# In a folder of its own: the test puts Reddit's words next to itself, where the app has them.
mkdir "$test_dir/prompt"
"$THEOS/bin/logos.pl" -c generator=internal src/NotificationsPrompt.x >"$test_dir/NotificationsPrompt.m"
xcrun --sdk iphonesimulator clang $flags -framework UIKit -DNOTIFICATIONS_PROMPT_SOURCE="\"$test_dir/NotificationsPrompt.m\"" \
  src/NotificationsPrompt.m tests/NotificationsPromptHookTests.m -o "$test_dir/prompt/NotificationsPromptHookTests"
xcrun simctl spawn "$device" "$test_dir/prompt/NotificationsPromptHookTests"

"$THEOS/bin/logos.pl" -c generator=internal src/ProfileCommentsRefresh.x >"$test_dir/ProfileCommentsRefresh.m"
xcrun --sdk iphonesimulator clang $flags -framework UIKit -framework QuartzCore -DPROFILE_COMMENTS_SOURCE="\"$test_dir/ProfileCommentsRefresh.m\"" \
  tests/ProfileCommentsRefreshTests.m -o "$test_dir/ProfileCommentsRefreshTests"
xcrun simctl spawn "$device" "$test_dir/ProfileCommentsRefreshTests"

# In a folder of its own: the test puts Reddit's words next to itself, where the app has them.
mkdir "$test_dir/prompt"
"$THEOS/bin/logos.pl" -c generator=internal src/NotificationsPrompt.x >"$test_dir/NotificationsPrompt.m"
xcrun --sdk iphonesimulator clang $flags -framework UIKit -DNOTIFICATIONS_PROMPT_SOURCE="\"$test_dir/NotificationsPrompt.m\"" \
  src/NotificationsPrompt.m tests/NotificationsPromptHookTests.m -o "$test_dir/prompt/NotificationsPromptHookTests"
xcrun simctl spawn "$device" "$test_dir/prompt/NotificationsPromptHookTests"

"$THEOS/bin/logos.pl" -c generator=internal src/ProfileCommentsRefresh.x >"$test_dir/ProfileCommentsRefresh.m"
xcrun --sdk iphonesimulator clang $flags -framework UIKit -framework QuartzCore -DPROFILE_COMMENTS_SOURCE="\"$test_dir/ProfileCommentsRefresh.m\"" \
  tests/ProfileCommentsRefreshTests.m -o "$test_dir/ProfileCommentsRefreshTests"
xcrun simctl spawn "$device" "$test_dir/ProfileCommentsRefreshTests"

# In a folder of its own: the test puts its icons next to itself.
mkdir "$test_dir/swipe"
"$THEOS/bin/logos.pl" -c generator=internal src/FeedSwipe.x >"$test_dir/FeedSwipe.m"
xcrun --sdk iphonesimulator clang $flags -framework UIKit -framework QuartzCore -framework CoreGraphics -DFEED_SWIPE_SOURCE="\"$test_dir/FeedSwipe.m\"" \
  src/SwipeCollapseGeometry.m src/SavedPosts.m src/FeedCache.m tests/FeedSwipeTests.m -o "$test_dir/swipe/FeedSwipeTests"
xcrun simctl spawn "$device" "$test_dir/swipe/FeedSwipeTests"

# iOS picks the design once per process, so each case is a run of its own.
xcrun --sdk iphonesimulator clang $flags -dynamiclib -install_name @rpath/LiquidGlassStandIn.dylib \
  tests/LiquidGlassStandIn.c -o "$test_dir/LiquidGlassStandIn.dylib"
xcrun --sdk iphonesimulator clang $flags -framework UIKit tests/LiquidGlassTests.m RedditSideloadFix/fishhook/fishhook.c \
  "$test_dir/LiquidGlassStandIn.dylib" -rpath "$test_dir" -o "$test_dir/LiquidGlassTests"
xcrun --sdk iphonesimulator clang $flags -DWITHOUT_REDDITS_CHECKS -framework UIKit tests/LiquidGlassTests.m \
  RedditSideloadFix/fishhook/fishhook.c -o "$test_dir/LiquidGlassTestsWithoutChecks"
for mode in on off late; do xcrun simctl spawn "$device" "$test_dir/LiquidGlassTests" $mode; done
xcrun simctl spawn "$device" "$test_dir/LiquidGlassTestsWithoutChecks" without
