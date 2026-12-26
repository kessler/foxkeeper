<p align="center">
  <img src="docs/images/icon.png" width="128" alt="Foxkeeper's icon: a fox asleep in its den">
</p>

<h1 align="center">Foxkeeper</h1>

<p align="center">
  <b>Tune Firefox once. Use it in every profile.</b><br>
  A native Mac app that keeps your Firefox settings the same everywhere, except where you want them different.
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: light)" srcset="docs/images/window-light.png">
    <img src="docs/images/window-dark.png" width="900" alt="Foxkeeper's window: profiles and topics on the left, one list of settings in the middle, and details of the selected setting on the right">
  </picture>
</p>

Firefox profiles are great for keeping work, personal and testing apart. But every new profile starts from
zero: vertical tabs, strict tracking protection, that one about:config tweak from two years ago. And once you have
three profiles, they slowly drift apart.

Foxkeeper keeps one set of settings for everyone, plus a short list of exceptions for each profile. Flip a switch,
and every profile has it the next time it starts.

## What it does

**One list instead of about:config.** It has the settings from Firefox's own settings pages, with the same names, read from your
own copy of Firefox. The few that can't be shared are explained when you search for them. A profile only shows up under a setting when it does something different.

**Exceptions, where you want them.** Vertical tabs everywhere, but not at work? Flip it for that profile only. Everything else
still follows the rest.

**The about:config names are one click away.** The details panel shows where to find a setting in Firefox and what it's called
internally. Search finds it by either name, covers everything in about:config, and tells you why something can't be shared.

<p align="center"><img src="docs/images/search.png" width="760" alt="Searching for “containers” finds the settings from Firefox's settings pages, more in about:config, and an explanation of what can't be shared"></p>

<table>
<tr>
<td width="38%"><img src="docs/images/changed.png" alt="A setting that was changed inside Firefox, with buttons to keep it in that profile or use it everywhere"></td>
<td>

**It notices when you change something in Firefox.** Instead of silently undoing it, Foxkeeper shows what changed and asks:
keep it in this profile, or use it everywhere?

**It shares keyboard shortcuts too.** Customize them in one profile, then give them to all of them.

**It shares custom styling.** If you changed how Firefox looks with `userChrome.css`, every profile can look the same. A
profile can also keep its own styling, or have none.

**It restarts a profile for you.** Some changes need Firefox to restart. Foxkeeper offers to do it, one profile at a time, and
warns you first if that profile won't bring its tabs back.

**It starts from what you have.** Import the settings of a profile you already like, and choose what every profile should
share and what should stay put.

**It doesn't run in the background.** Open it when you want to change something, and close it when you're done. Firefox loads
the settings by itself.

</td>
</tr>
</table>

**Telemetry stays off.** In every profile, always, and so do studies and the changes Mozilla makes to your settings remotely.
Firefox shares a few of these switches between profiles and doesn't let
anyone else set them, so Foxkeeper checks them and shows you exactly where to turn them off.

<p align="center"><img src="docs/images/telemetry.png" width="760" alt="The telemetry page, explaining where to turn off the daily usage ping in Firefox"></p>

## Your settings are plain files

```
~/.config/foxkeeper/master.js            everyone
~/.config/foxkeeper/profiles/Work.js     only what's different in Work
~/.config/foxkeeper/customKeys.json      keyboard shortcuts
~/.config/foxkeeper/chrome/              custom styling
```

Edit them in the app or in your own editor, and put them in your dotfiles. They use Firefox's `user.js` syntax, plus one
function:

```js
user_pref("sidebar.verticalTabs", true);   // set each time the profile starts
firefox_default("sidebar.verticalTabs");   // only in a profile's file: use Firefox's default
```

From these, Foxkeeper writes a `user.js` into each profile. That is Firefox's own, long-standing way of loading settings, so there
is no extension, and nothing inside Firefox is patched.

## Is it safe for my profiles?

Foxkeeper is careful with them:

- It only touches settings, keyboard shortcuts and custom styling. It never opens your cookies, logins, history or bookmarks.
- While Firefox has a profile open, it only writes the `user.js` it owns and the shared styling, which Firefox reads at the next start. Everything else waits until you quit.
- It backs up `prefs.js`, your shortcuts and a profile's own styling before changing them, in `~/Library/Application Support/Foxkeeper/Backups`.
- It never overwrites a `user.js` it didn't write.
- When you stop managing a setting, the profile goes back to what it had before.
- It makes no network connections.

## Install

There's no download yet, so you build it yourself. You need macOS 26, Xcode, and a signing certificate, which is free: in Xcode, open
Settings › Accounts, add your Apple ID, and create an *Apple Development* certificate.

```bash
git clone https://github.com/kessler/foxkeeper.git
cd foxkeeper
make install
```

Then:

1. Choose **Import from a Profile…** and pick the one you've already tuned. This changes nothing in Firefox yet.
2. Click one profile, **Apply** to it, and open it in Firefox to see if you like it.
3. Apply to the rest.

It works with the profiles from Firefox's own profile menu (Firefox 138 and later) and with older ones from `about:profiles`.

## Development

```bash
make test         # unit tests
make e2e          # against a real, headless Firefox with throwaway profiles
make uitest       # clicks through the app on made-up profiles
make screenshots  # rebuilds the pictures on this page

# try the app without touching your real profiles
make app
./scripts/demo-home.sh /tmp/demo
FOXKEEPER_HOME=/tmp/demo build/Foxkeeper.app/Contents/MacOS/Foxkeeper
```

It's Swift and SwiftUI with no dependencies. `FoxkeeperCore` holds the logic and `FoxkeeperApp` the interface.
[DESIGN.md](DESIGN.md) explains how it works and why.

The names of settings live in [`Catalog.swift`](Sources/FoxkeeperCore/Catalog.swift). If one of yours only shows its about:config
name, adding it there is a small and very welcome pull request.

## Credits

Finding Firefox profiles, watching files and asking for folder access started as code from
[Pointsman](https://github.com/Ohadbasan/pointsman), which sends each link you click to the right browser or profile. The two go well
together. See [third-party notices](THIRD_PARTY_NOTICES.md).

The icon was traced from a picture made with Gemini.

Foxkeeper is an independent project. It isn't made or endorsed by Mozilla. Firefox is a trademark of the Mozilla Foundation.

## License

Copyright 2026 kessler. [Apache 2.0](LICENSE), except the parts that came from Pointsman, which stay under
[its MIT license](THIRD_PARTY_NOTICES.md).
