# RedditFilter

Filters unwanted content from the Reddit app, and adds the comment, video and link options it's missing.

To open RedditFilter, long press the sidebar button at the top left of Reddit, or go to Profile → Settings and tap the button at the top right.

To get it, see [Install](#install).

<table>
  <tr>
    <th colspan="2">Coloured comment threads</th>
    <th colspan="2">Swipe to collapse</th>
  </tr>
  <tr>
    <td align="center" width="25%"><img src="screenshots/threads.png" width="200" alt="Coloured comment threads: each reply level has its own colour, with the lines of parent comments faded"></td>
    <td align="center" width="25%"><img src="screenshots/apollo.png" width="200" alt="Apollo style: only each comment's own line is coloured"></td>
    <td align="center" width="25%"><img src="screenshots/swipe.png" width="200" alt="A reply swiped left, showing Collapse behind it"></td>
    <td align="center" width="25%"><img src="screenshots/swipe-thread.png" width="200" alt="A reply swiped further left, showing Collapse thread behind it"></td>
  </tr>
  <tr>
    <td align="center"><b>Default</b><br><sub>Parent lines faded</sub></td>
    <td align="center"><b>Apollo style</b><br><sub>Only each comment's own line</sub></td>
    <td align="center"><b>Swipe left</b><br><sub>Collapses the comment and its replies</sub></td>
    <td align="center"><b>Swipe further</b><br><sub>Collapses the whole thread</sub></td>
  </tr>
  <tr>
    <th colspan="3">Settings</th>
    <th>Safari</th>
  </tr>
  <tr>
    <td align="center" width="25%"><img src="screenshots/settings.png" width="200" alt="RedditFilter settings: root page"></td>
    <td align="center" width="25%"><img src="screenshots/settings2.png" width="200" alt="RedditFilter settings: Swipe gestures"></td>
    <td align="center" width="25%"><img src="screenshots/settings3.png" width="200" alt="RedditFilter settings: Keywords"></td>
    <td align="center" width="25%"><img src="screenshots/safari.png" width="200" alt="Steps to turn on the RedditFilter Safari extension"></td>
  </tr>
  <tr>
    <td align="center"><b>Settings</b><br><sub>Filters, display and more</sub></td>
    <td align="center"><b>Swipe gestures</b><br><sub>Collapse comments, vote and save</sub></td>
    <td align="center"><b>Keywords</b><br><sub>Words to hide, and comment options</sub></td>
    <td align="center"><b>Open Reddit links here</b><br><sub>Set up the Safari extension</sub></td>
  </tr>
</table>

<sub>Screenshots use a made-up community, post and users.</sub>

## Features

### Filters

- **Posts and ads**: hide promoted posts, ads in search results and comment ads, recommendations (including the endless **From your feed** list below a post's comments, and the related posts at the end of them), NSFW posts, the **Videos for you** carousel and extra cards such as suggested communities, promos and surveys. These switches show that content when on, so turn one off to hide it. A For You page left short by hidden posts is topped up from the next page.
- **Start on Following**: where Home has the For You and Following tabs, open Home on Following every time instead of the tab you last used. The switch is on the **Posts and ads** page, and only shows for accounts with those tabs.
- **Sort Following**: adds a sort menu to the Following tab: Best, New, Hot, or Top and Controversial for the past hour, day, week, month, year or all time. Best and New are Reddit's own menu, which it only shows to some accounts; the others are added to it. Also on the **Posts and ads** page, for accounts with the Following tab. Reddit needs a restart after it's switched.
- **Keywords**: hide posts that mention a word or phrase. Matching is whole-word and ignores capitals, and it checks a post's full text, not just the title and preview. With **Filter comments too**, comments that mention a keyword are hidden with their replies, or replaced by a placeholder if you want to keep the replies.
- **Website and flair**: add `site:x.com` to the keywords to hide posts linking to that site, `flair:Meme` to hide a flair everywhere, or `r/gaming flair:Meme` to hide it in one community.

### Privacy

- **Clean share links**: Reddit's share links (`…/s/…`) are tied to your account, so Reddit can link everyone who opens one back to you. This shares the plain link instead, without tracking.
- **Block trackers**: stops known analytics, crash report and ad trackers. Reddit's own usage data is still sent. Logging in and feeds aren't affected.

### Display

- **Appearance**: hide awards and scores on posts and comments, and give each reply level its own colour with **Coloured comment threads**. **Apollo style** colours only each comment's own line. You can also hide the floating new posts button on Home (**Refresh button**), the **Games tab** and **Communities tab** in the tab bar, Reddit's **Banana Counter** in the Dynamic Island, and Reddit's **Notifications prompt** (the pop-up asking you to turn on notifications), and turn off **Translations** to see posts and comments as they were written instead of machine-translated into your app language. The side menu's **Recently visited**, **Games on Reddit**, **Resources** and **Reddit Pro** sections can be hidden too (restart Reddit after changing them).
- **Article links**: choose how links opened from a post show: **Reddit's viewer**, **Reddit's viewer, full page** (without the votes and comments panel), or **Safari**, an in-app Safari sheet that uses your Safari content blockers. See [Safari article links](#safari-article-links). The Safari option is by [dukevin](https://github.com/dukevin).
- **Swipe to collapse**: swipe a comment to collapse it and its replies, or swipe further to collapse the whole thread. Choose left, right or both, with optional haptics. **Tap to collapse too** keeps tap and long press, and **AutoMod** always collapses AutoMod comments.
- **Swipe posts**: in feeds, swipe a post left to upvote it, or further to downvote it, and swipe right to save it. Swiping again removes the vote or unsaves the post. Profiles keep Reddit's own swipes. It's on the **Swipe gestures** page.
- **Keep classic comment viewer**: keeps the full-screen viewer for pictures and videos where swiping up opens the comments and swiping sideways shows the next post. Reddit is testing a vertical feed of posts instead, and this keeps the classic viewer if Reddit moves your account to it, so you'll only see a change then. It's on the **Swipe gestures** page and off by default. Close and reopen Reddit after changing it. By [Vinceundco](https://github.com/Vinceundco).
- **Play RedGIFs directly**: Reddit's copies of RedGIFs videos have no sound, so this plays the originals from RedGIFs instead, in feeds, on the post page and in full screen. **Prefer SD** and **Prefer SD on mobile data** keep data use down. With **Count videos**, the RedGIFs page shows how many videos were swapped today, how many have no sound on RedGIFs, and how many RedGIFs didn't answer. Your device connects to RedGIFs directly, and Reddit's silent version plays if RedGIFs can't be reached.

### Experimental features

These are new, so they're off by default. They work in any app language. They're on two pages: **Feed position** and **Archive**.

- **Keep feed position**: stay where you were in For You, and in Following and Popular while Reddit shows them as feed tabs, even after Reddit closes. Popular and Latest, which Reddit opens from the side menu, keep their place when **Reopen screens** reopens them. Reddit normally jumps back to the top after 10 minutes away. Pull down to refresh.
- **Reopen screens**: brings back Popular and Latest from the side menu, the communities, custom feeds, profiles, searches and posts you had open, up to six screens deep, on Home or in the You or Inbox tab. Posts open at the top, with a **Back to where you were** button that scrolls to the comment you were reading, even in replies you had expanded or on a later page of comments. A post you opened at a comment, from the Inbox say, reopens at that comment. If a screen can't be reopened, the ones before it still come back. Communities use their default sort. If you open Reddit from a notification or a link, that screen is shown first, and going back to Home brings back where you were, unless you went further than that screen.
- **Restore after swiping away** and **Restore for**: by default, your place only comes back if iOS closed Reddit, for 12 hours. You can also have it back after swiping Reddit away, and keep it for 24 hours or with no limit.
- **Show removed**: shows the original text of removed and deleted comments, and the title and text of removed posts, when they can be found in [Arctic Shift](https://arctic-shift.photon-reddit.com), a public archive of Reddit. Recovered ones are marked. It only works for what the archive saved before it was removed, and it sends the archive the IDs of removed posts and comments as they load (and, for a post its author deleted, the name of its community, to show the post in full), so it's off by default. On the **Archive** page.
  - **Profiles too**: people can hide their posts and comments from their profile. This shows what the archive saved of them on their profile's Posts and Comments tabs, newest first. On other profiles, posts and comments that were deleted or removed are put back where they were (when the tab is sorted by New). They're marked "Recovered". It sends the archive the usernames of the profiles you open, and the IDs of the posts their recovered comments are on (for the posts' titles).

### More

- **Favourite followed users**: Reddit's servers turn down the star next to a followed user in the side menu, so Reddit says "Sorry, can't reach Reddit". RedditFilter makes the change through Reddit's older favourites request instead. This is always on.
- **Open Reddit links here**: a separate Safari extension opens incoming Reddit links from Safari in the app, asking first each time. It does not block ads or enable the article browser.
- **Stats**: see how much has been hidden in total, today and by filter, and how many tracker requests were blocked. It stays on your device.
- **Backup**: export your settings, keywords and stats to a file, and import them later. No account details are included.
- **Diagnostics**: check whether RedditFilter still finds posts and ads in Reddit's responses, see how Reddit was last closed, check article links and settings scrolling, and share the results with a bug report. Nothing leaves your device unless you share it.
- **Update check**: RedditFilter checks GitHub once a day for a new release. Turn it off under **About**.

## Safari article links

Choose **Appearance → Article links → Safari** to read articles in Apple's in-app Safari sheet; **Done** returns to Reddit. If Safari can't take a link, it opens in Reddit's viewer, full page. Login, videos and other links work as usual.

For ad blocking, install an app with **native Safari content blockers** and turn them on in **Settings → Apps → Safari → Extensions**. RedditFilter supplies no blocking rules, and a Safari web extension or DNS blocker on its own may not work in the sheet.

**Open Reddit links here** is separate: it sends Reddit pages from Safari to RedditFilter.

If an article stays in Reddit's viewer, turn on **Diagnostics**, try the link again, and check **Article links** (no URLs are recorded). Device checks are listed in [the validation matrix](tests/ARTICLE_SAFARI_VALIDATION.md).

## Logging in

Log in as usual: **I already have an account** (or **Log in**) → **Use email or username**, then type your username and password. To add another account, open the account switcher → **Add account** → **Log in**.

Reddit no longer accepts the app's own login when it's sideloaded. Earlier versions of RedditFilter got around Reddit's App Attest check, but that workaround stopped working with Reddit's changes in November 2026. So RedditFilter now logs in for you on reddit.com instead: after you tap **Log in**, a sheet shows **Logging in as u/yourname** and ticks off each step while it fills in your details on reddit.com, then hands you over to the app. It takes a few seconds.

If reddit.com needs you, for a 2FA code or because the password was wrong, the sheet shows the page with a note saying why. Finish there and the app carries on logging in.

Your password only goes to Reddit, the same as logging in on the website.

**Continue with Google** works from the app's own login screen.

### Other options

For accounts without a Reddit password, such as ones made with Apple, or if the steps above stop working after a Reddit update, tap **Other options** at the top right of the login screen:

- **Log in with browser**: log in on the reddit.com page that opens, including with **Continue with Apple** or **Continue with Google** and any 2FA code. The app finishes logging in by itself.
- **Open login link**: first tap **Email me a login link instead**, then copy the link from Reddit's email and paste it here.

## Install

### Add the source

On your iPhone or iPad, tap the app you sideload with. New releases then appear there.

<p>
  <a href="https://and101.github.io/RedditFilter/?app=altstore"><img src="docs/buttons/altstore.svg" height="48" alt="Add to AltStore"></a>
  <a href="https://and101.github.io/RedditFilter/?app=sidestore"><img src="docs/buttons/sidestore.svg" height="48" alt="Add to SideStore"></a>
  <a href="https://and101.github.io/RedditFilter/?app=feather"><img src="docs/buttons/feather.svg" height="48" alt="Add to Feather"></a>
  <a href="https://and101.github.io/RedditFilter/?app=signet"><img src="docs/buttons/signet.svg" height="48" alt="Add to Signet"></a>
</p>

The AltStore button is for AltStore Classic. For any other app that takes AltStore sources, or if a button doesn't work, add this URL in the app:

```
https://and101.github.io/RedditFilter/source.json
```

If a release keeps the same Reddit version, your app may not show it as an update. Install it from the source again, or from [Releases](../../releases).

### Other ways

Download the IPA from [Releases](../../releases), sign it with your usual signer and install it.

On a jailbroken device, install the .deb from the same release instead: `RedditFilter_<version>_rootless.deb` for rootless jailbreaks such as Dopamine or palera1n, or `RedditFilter_<version>_rootful.deb` for rootful ones. It needs a tweak injector (ElleKit or Substrate) and works with the Reddit app from the App Store. As that is Reddit's own app, its login should work as usual.

## Build

On a Mac with Xcode and [Homebrew](https://brew.sh):

```sh
git clone https://github.com/and101/RedditFilter.git
cd RedditFilter
./build-ipa.sh /path/to/decrypted-Reddit.ipa
```

The IPA is saved in `packages/`, unsigned. The script installs anything missing (Theos, theos-jailed, insert_dylib and a few Homebrew packages) at the versions used for the released IPAs, so builds match. The Reddit IPA must be decrypted.

For jailbroken devices, `make package` builds a deb (add `THEOS_PACKAGE_SCHEME=rootless` for rootless).

## Credits

Based on original work by [level3tjg](https://github.com/level3tjg/RedditFilter) and [NicholasBly](https://github.com/NicholasBly/RedditFilter).

In-app Safari for article links by [dukevin](https://github.com/dukevin) ([#1](https://github.com/and101/RedditFilter/pull/1)).

"Keep classic comment viewer", "Translations", the side menu switches, hiding related posts and RedGIFs fixes by [Vinceundco](https://github.com/Vinceundco) ([#2](https://github.com/and101/RedditFilter/pull/2), [#5](https://github.com/and101/RedditFilter/pull/5), [#6](https://github.com/and101/RedditFilter/pull/6), [#7](https://github.com/and101/RedditFilter/pull/7), [#8](https://github.com/and101/RedditFilter/pull/8)).

The sideloaded IPA includes [RedditSideloadFix](https://github.com/level3tjg/RedditSideloadFix) by level3tjg (MIT), with fixes, and [fishhook](https://github.com/facebook/fishhook) (BSD).
