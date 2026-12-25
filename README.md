<h1 align="center">RedditFilter</h1>

<p align="center">
  <b>The Reddit app for iPhone and iPad, without the ads.</b><br>
  Filter your feeds, swipe to vote, and read long threads more easily.
</p>

<p align="center">
  <a href="#install"><b>Install</b></a> &nbsp;·&nbsp;
  <a href="../../releases/latest"><b>Latest release</b></a> &nbsp;·&nbsp;
  <a href="#features"><b>Features</b></a> &nbsp;·&nbsp;
  <a href="#logging-in"><b>Logging in</b></a>
</p>

<p align="center">
  <img src="screenshots/swipe-post.png" width="32%" alt="A post in the Home feed swiped left, showing Upvote behind it">
  <img src="screenshots/threads.png" width="32%" alt="A comment thread with a different coloured line for each level of replies">
  <img src="screenshots/removed.png" width="32%" alt="A comment removed by moderators, shown again and marked Recovered">
</p>

<p align="center"><sub>Swipe to vote, coloured threads and recovered comments. The posts and people in these screenshots are made up.</sub></p>

Needs iOS or iPadOS 16 or later. RedditFilter is unofficial and has no connection to Reddit.

## Install

On your iPhone or iPad, tap your sideloading app below to add the source, then install RedditFilter from it. New releases will show up there.

<p>
  <a href="https://and101.github.io/RedditFilter/?app=altstore"><img src="docs/buttons/altstore.svg" height="48" alt="Add to AltStore"></a>
  <a href="https://and101.github.io/RedditFilter/?app=sidestore"><img src="docs/buttons/sidestore.svg" height="48" alt="Add to SideStore"></a>
  <a href="https://and101.github.io/RedditFilter/?app=feather"><img src="docs/buttons/feather.svg" height="48" alt="Add to Feather"></a>
  <a href="https://and101.github.io/RedditFilter/?app=signet"><img src="docs/buttons/signet.svg" height="48" alt="Add to Signet"></a>
</p>

The AltStore button is for AltStore Classic. If a button doesn't work, or you use another app that takes AltStore sources, add this address yourself:

```
https://and101.github.io/RedditFilter/source.json
```

You can also download the IPA from [Releases](../../releases), then sign and install it yourself.

Some updates keep the same Reddit version, and your app may not notice those. Install them again from the source or from Releases.

**Jailbroken?** Keep the App Store version of Reddit and install the `.deb` from [Releases](../../releases). Pick `rootless` for jailbreaks such as Dopamine or palera1n, and `rootful` for the rest. You need ElleKit or Substrate.

### Open the settings

Press and hold the menu button at the top left of Home. You can also go to your profile, open **Settings** and tap **RedditFilter**. With VoiceOver, use the **Open RedditFilter** action on the menu button.

Ads are hidden by default. Nearly everything else is off until you choose it.

## Features

### Filters

<p align="center">
  <img src="screenshots/settings.png" width="32%" alt="The main RedditFilter settings page">
  <img src="screenshots/settings2.png" width="32%" alt="Posts and ads settings, with everything hidden except NSFW posts">
  <img src="screenshots/settings3.png" width="32%" alt="Keywords settings, with words, a website and flairs to hide">
</p>

Under **Posts and ads**, turn off what you don't want to see:

| Setting | What it covers |
|---|---|
| **Promoted** | Ads in feeds, search and comments |
| **Recommended** | Suggested and related posts below a post's comments |
| **NSFW** | NSFW posts |
| **Videos for you** | The video carousel in your feed |
| **Extra cards** | Suggested communities, promos and surveys |

**Keywords** hides posts that mention a word or phrase, including in the full text of the post. Capitals don't matter, and only whole words match, so "cat" won't hide "category". **Filter comments too** hides matching comments as well. Turn off **Hide replies too** to keep the replies. These also work as keywords:

- `site:x.com` hides links to a website
- `flair:Meme` hides a flair everywhere
- `r/gaming flair:Meme` hides a flair in one community

If your Home has a Following tab, **Start on Following** always opens it first. **Sort Following** lets you sort it by Best, New, Hot, Top or Controversial, and needs a restart.

### Comments

<p align="center">
  <img src="screenshots/swipe.png" width="32%" alt="A comment swiped further left, showing Collapse thread behind it">
  <img src="screenshots/show-removed.png" width="32%" alt="A post with two removed comments and a Show removed button">
</p>

- **Swipe to collapse** closes a comment and its replies. Swipe further to close the whole thread.
- **Coloured comment threads** gives each level of replies its own colour. **Apollo style** only colours the line next to each comment.
- **AutoMod** and **Pinned comments** keep those comments collapsed until you tap them.
- **Show removed** brings back removed comments and posts. It's one of the [experimental features](#experimental-features).

### Feeds and media

- **Swipe posts**: swipe left to upvote, further left to downvote, or right to save. Swipe again to undo. Profiles keep Reddit's own swipes.
- **Play RedGIFs directly**: plays RedGIFs videos with sound, which Reddit's copies don't have. Your device contacts RedGIFs for each video as it loads, including ones you scroll past. **Prefer SD** uses less data.
- **Keep classic comment viewer**: in full screen, swipe up for comments and sideways for the next post. You'll only notice it if Reddit has moved your account to its new vertical viewer. Needs a restart.

### Appearance

Hide any of these:

- awards and scores
- the **Refresh button** on Home
- the **Games** and **Communities** tabs
- the **Banana Counter** in the Dynamic Island
- Reddit's pop-up asking you to turn on notifications
- iOS's **Liquid Glass** design, for the look Reddit has on iOS 18
- sections of the side menu, such as **Recently visited**

You can also turn off **Translations** to read posts as they were written. The tabs, side menu and **Liquid Glass** need a restart to change.

### Privacy

- **Clean share links** shares the plain link. Reddit's own share links are tied to your account, so Reddit can connect you to the people who open them.
- **Block trackers** stops known analytics, crash report and ad trackers. Reddit still gets its own usage data.

### Safari

**Read articles in Safari.** Set **Appearance → Article links** to **Safari**, and links in posts open in a Safari sheet inside the app. Safari content blockers work there if you've turned them on in iOS Settings, but DNS blockers and Safari web extensions may not. Anything Safari can't open goes to Reddit's viewer. You can also keep Reddit's viewer but make it full page.

**Open Reddit links in the app.** The sideloaded app includes a Safari extension that offers to open Reddit links in the app, asking each time. Tap **Open Reddit links here** in RedditFilter's settings to set it up.

### Experimental features

These are off by default, and a Reddit update could break them.

**Keep feed position** stops Home jumping back to the top after 10 minutes away. Add **Reopen screens** to bring back the communities and posts you had open too, with a **Back to where you were** button on posts. Your place is kept for 12 hours if iOS closes Reddit. You can keep it for longer, or after swiping the app away. Nothing is kept from incognito.

**Show removed** finds the original text of removed and deleted posts and comments in [Arctic Shift](https://arctic-shift.photon-reddit.com), a public archive of Reddit. It can only show what was saved before it was removed. Anything recovered is marked, and comments the archive doesn't have say "Not in the archive".

To do this, it sends Arctic Shift the IDs of removed posts and comments as you browse, and sometimes the community a deleted post was in. Two more settings affect what it sends:

- **Only when asked** adds a **Show removed** button and sends nothing about a post's page until you tap it. It only counts while that post is open. The button isn't in the full-screen viewer's comments, so open the post itself.
- **Profiles too** shows archived posts and comments on profiles that hide them, and puts deleted ones back on other profiles when sorted by New. It sends the usernames of profiles you open and the IDs of related posts, even with **Only when asked** on.

### Everything else

- **Stats** counts what's been hidden. It stays on your device.
- **Backup** exports your settings, keywords and stats to a file you can import later. Your account isn't included.
- **Check for updates** asks GitHub once a day for a new release. You can turn it off under **About**.
- Adding followed users to your favourites works again, without Reddit's "Sorry, can't reach Reddit" message.

## Logging in

Tap **I already have an account** or **Log in**, choose **Use email or username**, and enter your details as usual. **Continue with Google** works too. To add another account, open the account switcher and tap **Add account**, then **Log in**.

Reddit usually turns down the login check in sideloaded apps. RedditFilter then opens a sheet and logs you in through reddit.com instead. If Reddit asks for a 2FA code, enter it there. Your password only goes to Reddit.

If that doesn't work, or you use Sign in with Apple, tap **Other options** at the top right of the login form:

- **Log in with browser** uses Reddit's website, including its Apple and Google buttons.
- **Open login link** is for the link Reddit can email you. Tap **Email me a login link instead** first, then copy the link from the email and paste it.

On a jailbroken device, Reddit's own login should work as normal.

## Something not working?

**Ads or hidden posts are back.** Turn on **Diagnostics**, use Reddit for a minute, then tap **Share report** and attach it to a [new issue](../../issues/new/choose). Nothing leaves your device unless you share it.

**An article won't open in Safari.** Turn on **Diagnostics**, open the link again, then look under **Article links**. Web addresses aren't recorded. The [test notes](tests/ARTICLE_SAFARI_VALIDATION.md) list what has been checked.

## Build it yourself

You need a Mac with Xcode and [Homebrew](https://brew.sh), and a decrypted Reddit IPA.

```sh
git clone https://github.com/and101/RedditFilter.git
cd RedditFilter
./build-ipa.sh /path/to/decrypted-Reddit.ipa
```

The script installs the other tools it needs and puts an unsigned IPA in `packages/`.

For a jailbreak package, run `make package`, or `make package THEOS_PACKAGE_SCHEME=rootless` for rootless.

## Credits

RedditFilter is based on the original by [level3tjg](https://github.com/level3tjg/RedditFilter) and [NicholasBly's version](https://github.com/NicholasBly/RedditFilter).

- [dukevin](https://github.com/dukevin) added Safari for article links ([#1](https://github.com/and101/RedditFilter/pull/1)).
- [Vinceundco](https://github.com/Vinceundco) added the classic comment viewer, Translations and side menu settings, hid related posts and fixed RedGIFs bugs ([#2](https://github.com/and101/RedditFilter/pull/2), [#5](https://github.com/and101/RedditFilter/pull/5), [#6](https://github.com/and101/RedditFilter/pull/6), [#7](https://github.com/and101/RedditFilter/pull/7), [#8](https://github.com/and101/RedditFilter/pull/8)).
- [kaiffeetasse](https://github.com/kaiffeetasse) reported the ads that opened when swiping between posts ([#12](https://github.com/and101/RedditFilter/issues/12)) and added a safeguard against ads in the full-screen viewer ([#13](https://github.com/and101/RedditFilter/pull/13)).

The sideloaded app also includes a modified [RedditSideloadFix](https://github.com/level3tjg/RedditSideloadFix) by level3tjg (MIT) and [fishhook](https://github.com/facebook/fishhook) (BSD).
