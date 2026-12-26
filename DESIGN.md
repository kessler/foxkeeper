# Firefox Profiles UX — Design

Status: draft · macOS only · Firefox 162 · Pointsman PRs open, Foxkeeper's core built

Markers: ✅ verified (source, docs or tested) · ⚠️ unverified.

## Problem

Containers isolate cookies only; history, extensions, bookmarks, passwords and settings stay shared. Full profiles fix that, but three things make them painful on macOS:

1. **Telling profiles apart** in the Dock and Cmd-Tab.
2. **Links from other apps** (Slack, Mail) not landing in the right profile.
3. **Settings drift**: every new profile needs the same tuning, including about:config.

## Decisions

| # | Decision |
|---|---|
| D1 | **Identity:** Firefox's new profile system (profile menu, not `about:profiles`). No custom switcher. |
| D2 | **Link routing:** Pointsman, with general-purpose fixes sent upstream. No Firefox-settings features there. |
| D3 | **Settings:** a `user.js` generated for each profile from one master file plus that profile's override file. |
| D4 | **Form:** a separate native macOS app (Swift/SwiftUI). Name: Foxkeeper. |
| D5 | **Assume macOS 27's block** on other apps reading browser data folders, which it was built before. |
| D6 | **Telemetry is always off, in every profile:** zero if possible, otherwise the minimum. Override files can't turn it on. |

## D1 — Profile identity (Firefox, no work needed)

- ✅ Each running profile is its own process, with its own Dock tile and Cmd-Tab entry, badged with the profile avatar ([bug 1926507](https://bugzilla.mozilla.org/show_bug.cgi?id=1926507), Firefox 134).
- ✅ The window title includes the profile name when the group has more than one profile ([bug 1976217](https://bugzilla.mozilla.org/show_bug.cgi?id=1976217)).
- Known Dock bugs: a duplicate Firefox icon can appear ([1950881](https://bugzilla.mozilla.org/show_bug.cgi?id=1950881)), and a pinned Dock icon launches the default profile ([1952429](https://bugzilla.mozilla.org/show_bug.cgi?id=1952429)).

## D2 — Pointsman

Two PRs are open upstream:

- [Ohadbasan/pointsman#1](https://github.com/Ohadbasan/pointsman/pull/1): list and open Firefox 138+ profiles.
- [Ohadbasan/pointsman#2](https://github.com/Ohadbasan/pointsman/pull/2): reload the config on file-system events instead of polling.

## D3 — Master settings with per-profile overrides

```
~/.config/foxkeeper/master.js            shared prefs
~/.config/foxkeeper/profiles/<name>.js   only what differs in that profile
        │
        ▼  master first, then the override (last line wins)
<profile folder>/user.js           generated, never edited by hand
```

Firefox reads `user.js` only at startup, so changes take effect at a profile's next restart.

**File format:** `user.js` syntax plus two functions. Firefox never reads these files, so extending the syntax is safe, and an unknown function or a typo is an error.

```js
user_pref("browser.uidensity", 1);        // enforced at every start
firefox_default("browser.uidensity");     // in an override: ignore master, use Firefox's default
set_once("sidebar.verticalTabs", true);   // starting value, then left alone
```

**File names:** an override file is named after the profile (`Work.js`). The app tracks which profile folder it belongs to, and renames the file when the profile is renamed.

**Settings that weaken security**, such as turning Safe Browsing off, are only suggested for the profile they come from, never for everyone.

Rules that keep it from being fragile:

1. **Changes made inside Firefox.** If master or the override sets the same pref, the change resets at the next restart. The app must show such changes and let the user move them to master or to the override **before** that restart.
2. **No false "changed" alerts.** ✅ Firefox usually leaves values equal to its default out of `prefs.js` (some prefs, such as `browser.uidensity`, are saved anyway), so a missing line can mean "same as default" or "reset by the user". The app needs Firefox's defaults to tell.
3. **Removed prefs.** ✅ Firefox copies `user.js` values into `prefs.js`, so deleting a line leaves the old value behind. The app records the value a pref had before it took over, and restores that when the pref is dropped.
4. **Editing `prefs.js`** (✅ removing and adding lines both work) only while the profile is closed, holding its lock (`.parentlock`) so Firefox can't start mid-write.
5. **Validate before writing.** Firefox skips over syntax errors in `user.js` almost silently.
6. **Existing files.** Never overwrite a `user.js` the app did not generate. ✅ None of the profiles had one when checked.
7. **Firefox internals.** Never manage state prefs such as `toolkit.profiles.*`, `*.migrated` or `termsofuse.*`.

### Telemetry (D6)

`user.js` alone can't guarantee this. Firefox keeps about 25 prefs in its own `SharedPrefs` table for the whole profile group and sets them again at startup, after `user.js` (✅ tested: with the shared copy on, `user.js` saying off is overruled, and the reverse). They include the main switches: `datareporting.healthreport.uploadEnabled`, `datareporting.usage.uploadEnabled`, `app.shield.optoutstudies.enabled` and `browser.crashReports.unsubmittedCheck.autoSubmit2`.

So the app:

- Sets telemetry prefs off in every generated `user.js`, after the override, so an override can't undo it.
- Reads Firefox's shared copy and warns clearly if any telemetry switch there is on.
- Doesn't warn about Studies. ✅ Firefox only runs them if technical data (`datareporting.healthreport.uploadEnabled`) is on as well, and grays out the box because `app.normandy.enabled` is off, so nobody could follow the warning.
- Also turns off `nimbus.rollouts.enabled`, "Allow Firefox to improve features, performance, and stability between updates". ✅ It's on by default and, despite the note on that page, not shared between profiles. The price: fixes Mozilla sends that way arrive with the next Firefox update instead.
- Never edits Firefox's database. The user turns the switch off in any one profile's settings. ✅ Firefox then turns it off in every profile of the group, including running ones, and it stays off after a restart.

The other shared prefs are shown as "managed by Firefox" and left alone.

**Rejected alternatives**

| Alternative | Why not |
|---|---|
| Enterprise policies | Shows a "managed by your organization" notice; can't set some prefs (vertical tabs). They do support overrides, and were tested working at user level without sudo. |
| Configuration profile | Every edit goes through System Settings and a password. |
| Autoconfig (`mozilla.cfg`) | Lives inside `Firefox.app`; breaks its signature and is at risk on every update. |
| One symlinked `user.js` | No per-profile differences. |

## D4 / D5 — The app

**Form:** a normal app with one window, open only while you use it. Firefox reads the generated files by itself, so nothing needs to run in the background. A menu bar item was tried and dropped: it added little, and macOS hides it when the menu bar is full. It would be worth it again for one thing: telling you right away that a managed setting was changed inside Firefox, before the next start resets it.

**The window** is one list of settings, not a table of internals. Decisions behind it:

- A setting has Firefox's own label and page, read from the installed Firefox. `Catalog.swift` links about:config names to them. Settings Firefox has no label for get a plain name of ours; unknown ones show their about:config name.
- Internal settings that Firefox changes together are one entry (strict tracking protection is 11 of them).
- A profile only appears under a setting where it differs. Strong colour only marks a profile or something that needs attention.
- Details are a panel on the right that can stay open or closed, not a second mode.
- A switch in the window is saved and applied at once. Files edited elsewhere, and imports, wait for Apply.
- What has to wait for a profile to close is finished when it closes, or the next time Foxkeeper opens.
- `CatalogTests` fails when a Firefox update renames a label.
- **Everything on Firefox's settings pages is offered, unless there's a reason not to.** The first list held only what one tuned profile had changed, and searching for anything else said it didn't exist. What's left out is in `Catalog.leftOut` with its reason, which search shows. Two tests compare the list with Firefox: one reads the code of its settings pages, the other opens the pages.
- What each control changes was recorded by flipping it in a running Firefox, because some change several settings. ✅ With all of them changed at once, Firefox keeps every value. The exceptions found that way: custom tracking protection only sticks with the level at "Custom", so the two go together, and Firefox locks "Require device sign in".

**Structure:** SwiftPM, like Pointsman. A pure, unit-tested core library (profile discovery, `user.js` generation, diffs) and a SwiftUI app on top.

**Profile discovery** (✅ same approach as the Pointsman PR):

- Read `~/Library/Application Support/Firefox/Profile Groups/<StoreID>.sqlite`, table `Profiles` (`id`, `path`, `name`, `avatar`, `themeId`, `themeFg`, `themeBg`), read-only.
- Take `StoreID` from `profiles.ini`; don't glob, because stale stores exist.
- Add legacy `profiles.ini` entries that have no `StoreID`.
- Identify a profile by its folder, not its name, because names can change.

**Folder access on macOS 27:** other apps get "operation not permitted" inside Firefox's data folder ([Finicky #556](https://github.com/johnste/finicky/issues/556)). The app asks the user to pick the Firefox folder once and keeps that grant, as Pointsman does. It must detect a missing grant and say so, never fail silently.

**Signing:** an ad-hoc signature changes on every build, and macOS then forgets the grant. Use a stable signing identity from the start.

## v1 scope

In build order:

1. **Core (built):** profile list, master and override files, editing in the app, import from a tuned profile, apply, changes made inside Firefox, telemetry always off, shared keyboard shortcuts. `prefs.js` is backed up before every change.
2. **Undo:** back up a profile's settings files before each apply, and roll back to any backup. Settings files only, never the whole profile, so no extra copies of cookies or logins are made.
3. **Restart to apply** (built)**:** shows how many changes are waiting per profile, with "Restart Now…" or "Later". The app quits that profile, finishes the changes and starts it again. ✅ The holder of the lock on `.parentlock` (`fcntl` `F_GETLK`) is the profile's process, however it was started; quit it with `NSRunningApplication.terminate()`, which saves settings and leaves other profiles running. Never use `SIGTERM`, which kills it. If the profile doesn't have **Open previous windows and tabs** on (`browser.startup.page` = 3), warn before restarting that its tabs won't come back. No other tab handling.
4. **Use Firefox's default:** an override can opt out of a master setting.
5. **Setting explainer:** the user's own note, Mozilla's description, the default, and flags when a Firefox update removes a setting or changes its default. Many prefs aren't in Mozilla's lists: say "not listed", never "dead".
6. **Set once, don't enforce:** write a starting value to a closed profile's `prefs.js` one time, then leave it alone.
7. **Shared styling** (built)**:** the `chrome/` folder in `~/.config/foxkeeper`, with a per-profile choice: the shared one, its own or none. ✅ Firefox reads it only at startup and never writes it, so it's written right away, like `user.js`, and doesn't depend on Foxkeeper being open when the profile closes. The choice is kept in `state.json`, not in the settings files.

Shortcuts are one file for all profiles, `~/.config/foxkeeper/customKeys.json`. Shortcuts set inside a profile are never replaced without asking.

**Later:** throwaway test profiles created from master.

**Dropped:** finding which setting broke a site.

## Checks before implementation

Tested on Firefox 162 with throwaway profiles; results are marked ✅ above.

Still open: ⚠️ on macOS 27, does the folder grant allow writing, not just reading? Needs the upgrade.
