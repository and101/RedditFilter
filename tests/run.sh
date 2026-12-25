#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
test_dir=$(mktemp -d "${TMPDIR:-/tmp}/redditfilter-tests.XXXXXX")
trap 'rm -rf "$test_dir"' EXIT HUP INT TERM
xcrun --sdk macosx clang -fobjc-arc -fblocks -framework Foundation -Isrc \
  -x objective-c src/DebugMenu.x -x none src/JSONFilter.m src/RFStats.m src/RFVersion.m tests/JSONFilterTests.m -o "$test_dir/JSONFilterTests"
"$test_dir/JSONFilterTests"

xcrun --sdk macosx clang -fobjc-arc -framework Foundation -framework CoreGraphics -Isrc \
  src/SwipeCollapseGeometry.m tests/SwipeCollapseTests.m -o "$test_dir/SwipeCollapseTests"
"$test_dir/SwipeCollapseTests"

xcrun --sdk macosx clang -fobjc-arc -framework Foundation -Isrc \
  src/RFBackup.m src/RFStats.m tests/RFBackupTests.m -o "$test_dir/RFBackupTests"
"$test_dir/RFBackupTests"

xcrun --sdk macosx clang -fobjc-arc -framework Foundation -Isrc \
  src/NotificationsPrompt.m tests/NotificationsPromptTests.m -o "$test_dir/NotificationsPromptTests"
"$test_dir/NotificationsPromptTests"

xcrun --sdk macosx clang -fobjc-arc -framework Foundation -Isrc \
  src/FeedCache.m tests/FeedCacheTests.m -o "$test_dir/FeedCacheTests"
"$test_dir/FeedCacheTests"

xcrun --sdk macosx clang -fobjc-arc -framework Foundation -Isrc \
  src/SavedPosts.m src/FeedCache.m tests/SavedPostsTests.m -o "$test_dir/SavedPostsTests"
"$test_dir/SavedPostsTests"

xcrun --sdk macosx clang -fobjc-arc -framework Foundation -Isrc \
  src/ArchiveRestore.m tests/ArchiveRestoreTests.m -o "$test_dir/ArchiveRestoreTests"
"$test_dir/ArchiveRestoreTests"

xcrun --sdk macosx clang -fobjc-arc -framework Foundation -Isrc \
  src/ArchiveRestore.m src/ArchiveProfiles.m tests/ArchiveProfilesTests.m -o "$test_dir/ArchiveProfilesTests"
"$test_dir/ArchiveProfilesTests"

xcrun --sdk macosx clang -fobjc-arc -framework Foundation -Isrc \
  src/ProfileFavourites.m tests/ProfileFavouritesTests.m -o "$test_dir/ProfileFavouritesTests"
"$test_dir/ProfileFavouritesTests"

# Real responses, made small and anonymous. The number is how many ads they hold.
replay_log="$test_dir/replay.log"
tests/replay.sh tests/fixtures 10 >"$replay_log" || { cat "$replay_log"; exit 1; }
tail -1 "$replay_log"
