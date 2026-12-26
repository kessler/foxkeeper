# Feature map

For agents: what Foxkeeper does, where the code is, and what must stay true. [DESIGN.md](DESIGN.md) has the reasons,
[README.md](README.md) the user's view. Core = `Sources/FoxkeeperCore`, App = `Sources/FoxkeeperApp`,
Tests = `Tests/FoxkeeperCoreTests`.

## How it fits together

```
master.js + profiles/<name>.js + telemetry off  ──CompiledSettings──▶  <profile>/user.js  ──Firefox start──▶  prefs.js
```

- `Engine.load()` reads everything into a `Snapshot` (one `ProfileSnapshot` per profile). `Snapshot.rows()` turns that into
  `SettingRow`s, which is all the window shows.
- `AppModel` owns the snapshot. `change {}` edits the settings files **and applies**; `perform {}` only edits. File watchers and
  Firefox launching or quitting call `refresh()`.
- Core has no UI, and every path comes from `Paths`, so tests run in a temporary home.

| Word in code | Word in the window | Meaning |
|---|---|---|
| master | everyone | `~/.config/foxkeeper/master.js` |
| override | its own setting | `~/.config/foxkeeper/profiles/<name>.js` |
| applied | | what the profile's `user.js` contains now |
| current | | the profile's `prefs.js` |
| earlier | | a value from before Foxkeeper managed the setting, in `state.json` |

## Features

| Feature | Code | Tests |
|---|---|---|
| Find profiles, Firefox 138+ groups and older ones | Core `FirefoxProfiles.swift` | `FirefoxReadingTests` |
| Is a profile open, and since when | Core `ProfileLock.swift` | `FirefoxReadingTests` |
| Parse and edit settings files, keeping comments and order | Core `PrefParser`, `SettingsFile` | `SettingsFileTests` |
| Combine everyone, override and telemetry; file problems | Core `CompiledSettings` | `EngineTests` |
| Status of a setting (in sync, waiting, changed in Firefox…) | Core `PrefStatus` in `CompiledSettings.swift` | `EngineTests` |
| Apply, back up, put dropped settings back | Core `Engine.apply`, `finishWaitingChanges`; `UserJS`, `AppState` | `EngineTests`, `FirefoxE2ETests` |
| Restart an open profile, with a warning if its tabs won't reopen | Core `Restart.swift`; App `AppModel.restart`, `Notices`, `ProfileHeader`, the alert in `MainWindow` | `EngineTests`, `FirefoxE2ETests`, `make uitest` |
| Firefox's labels, pages, options, grouped settings | Core `Catalog`, `CatalogItems.swift` (the list), `FirefoxLabels`, `FirefoxDefaults` | `CatalogTests`, `FirefoxE2ETests` |
| Search all of about:config; explain what is left out | Core `Snapshot.aboutConfigRows`, `RecordedDefaults`, `Catalog.leftOut`; App `LeftOutList` | `CatalogTests`, `make uitest` |
| Rows, search, set for everyone or one profile, keep a change made in Firefox | Core `SettingRow.swift` | `CatalogTests` |
| Telemetry always off; Firefox's shared switches | Core `KnownPrefs`; App `TelemetryPage` | `EngineTests`, `make uitest` |
| Import from a tuned profile | Core `Importer`, `KnownPrefs.looksLikeState`; App `ImportSheet` | `EngineTests`, `make uitest` |
| Shared keyboard shortcuts | Core `Shortcuts`, `Engine.applyShortcuts`; App `ShortcutsPage`, `Presentation.swift` | `EngineTests`, `FirefoxE2ETests` |
| Shared custom styling (`chrome` folder), per profile: shared, its own or none | Core `Styling.swift`; App `StylingPage.swift` | `EngineTests`, `FirefoxE2ETests`, `make uitest` |
| Window: sidebar, list, notices | App `MainWindow.swift` | `make uitest` |
| Setting row, details panel, switches and menus | App `SettingsList.swift`, `SettingControls.swift` | `make uitest` |
| Add a setting by its about:config name | App `AddSettingSheet`, `ValueEditor` | not covered |
| Colors, profile letters, control styles | App `Theme.swift` | look at `make screenshots` |
| Permission to Firefox's folder (macOS 27) | App `FolderAccess`, `AccessView` | not covered, untested on macOS 27 |
| One running copy; quits with its window | App `SingleInstance`, `FoxkeeperApp.swift` | `make uitest` |
| Watching files | App `FileWatcher`, `AppModel.startWatching` | `make uitest` |
| Icon | `Resources/Icon/AppIcon.svg`, `scripts/make-icon.sh` | |

## What must stay true

Breaking one of these can damage someone's Firefox profile or quietly break a promise in the README.

1. **`prefs.js` and `customKeys.json` are only written while the profile is closed**, inside `ProfileLock.hold`, after a backup.
   Firefox overwrites them when it's open. `user.js` and the `chrome` folder can be written at any time.
2. **Never overwrite a `user.js` that isn't ours**, or that was edited by hand. The checksum in its header tells.
3. **`state.json` is saved before `user.js`**, so nothing needed to undo a setting is lost. A damaged `state.json` is an error,
   never replaced.
4. **Telemetry is compiled last**, so no settings file can turn it on.
5. **Cookies, logins, history and session files are never opened**, and the app makes no network connections.
6. **A click in the window applies right away. Imports and edits made in another editor wait for Apply.**
7. **Shortcuts and styling set inside a profile are never replaced without asking.** Its own `chrome` folder is copied to Backups first,
   and those copies are never thinned out. If the folder is a link, only the link is replaced.
8. **Restarting never forces Firefox to quit, never touches a program that isn't Firefox, and always asks first**, with a stronger
   warning when the profile won't reopen its tabs.
9. **`state.json` is read, changed and saved under `Engine.turn`**, because a restart, a refresh and a click run at the same time.
10. **New fields in `AppState.Profile` are optional**, or `state.json` files from older versions can't be read.

## Firefox facts that are easy to get wrong

- `profiles.ini` lists one profile per group. The rest are in `Profile Groups/<StoreID>.sqlite`. Pick the store by `StoreID`; stale
  ones stay behind. A profile's identity is its folder, because names change.
- Firefox sets about 25 shared settings (`SharedPrefs` in that store) again **after** reading `user.js`, main telemetry switches
  included. We can only warn about those. Not about Studies: it's ignored without the technical data switch, and its box is grayed out.
- A value equal to Firefox's default is usually missing from `prefs.js`. Defaults come from files in `Firefox.app`, and from
  `Catalog.compiledDefaults` for those compiled into Firefox (`RecordedDefaults`, only trusted for settings in the catalog). Otherwise the status is `unknown`, or `waitingForRestart` after any
  newer apply.
- `.parentlock` always exists. Only the `fcntl` lock on it says whether the profile is open, and by which process. Its date is the
  last start. Closing any descriptor of it drops our own lock, so everything goes through `ProfileLock`.
- Quit Firefox with `NSRunningApplication.terminate()`. `SIGTERM` kills it without saving.
- Open one profile next to others with `--profile <folder>` and `createsNewApplicationInstance`.
- The test interface (Marionette) changes some defaults itself, so a few statuses differ from a real profile.

## macOS facts that are easy to get wrong

- If macOS has saved window state for the app, it opens no window by itself. Ours opts out of restoring, so `Main` also sets
  `ApplePersistenceIgnoreState`. Without it the app can start with no window at all.

## Working on it

| Command | What it does |
|---|---|
| `make test` | Unit tests |
| `make e2e` | A real, headless Firefox with throwaway profiles. Takes about 45 seconds |
| `make record-defaults` | After a Firefox update: writes `RecordedDefaults.swift` from a running Firefox |
| `make uitest` | Clicks through the app on made-up profiles. Shows a window for about 40 seconds, so run it once, not in a loop |
| `make screenshots` | Rebuilds `docs/images`, with made-up profiles |
| `make install` | Builds, installs to `/Applications` and restarts the app |

- Never test on real profiles. `scripts/demo-home.sh` creates made-up ones, and `FOXKEEPER_HOME` points the app at them.
- **A Firefox update added a setting:** `everySettingOnFirefoxsPagesIsAccountedFor` or `everyControlOnFirefoxsPagesIsAccountedFor` fails.
  Add it to `Catalog.items`. Use `leftOut` only with a reason that people will understand, and tell the user what you left out.
- If a control changes settings that belong to another item, put those in the option's `also`, and save with `toSet`, not `values`.
- **New setting name:** add an item to `Catalog.items`, with Firefox's label id if it has one. `CatalogTests` checks ids, wording and
  defaults against the installed Firefox, so it can also fail after a Firefox update.
- **Clearer name than Firefox's:** set the option's `inFirefox`, so the details panel says what Firefox calls it. DNS over HTTPS does.
- **New step in the click-through:** `Sources/FoxkeeperApp/DebugUITest.swift`. Controls are found by accessibility label.
- Signing must use a real certificate: macOS ties the folder permission to it.
