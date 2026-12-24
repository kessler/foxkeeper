# Foxkeeper

A Mac app that keeps your Firefox settings the same across profiles, except where you want them different.

You keep one master settings file and a small override file per profile. Foxkeeper generates each
profile's `user.js` from them, which Firefox reads when that profile starts. Telemetry stays off everywhere.

```
~/.config/foxkeeper/master.js            settings for every profile
~/.config/foxkeeper/profiles/<name>.js   only what differs in that profile
~/.config/foxkeeper/customKeys.json      keyboard shortcuts for every profile
```

In the app, settings have the names and pages Firefox itself uses, and a switch counts right away: it's saved,
and each profile uses it the next time it starts. The details panel shows the about:config names.

You can also edit the files in your own editor. They use Firefox's `user.js` syntax, plus one function:

```js
user_pref("browser.uidensity", 1);       // enforced each time the profile starts
firefox_default("browser.uidensity");    // in a profile's file: ignore everyone's value, use Firefox's default
```

## First use

1. **Import from a Profile…** takes settings and shortcuts from the profile you already tuned. This only fills in the files above.
2. Click a profile, **Apply** to it, open that profile and check it.
3. Apply to the rest. Closed profiles pick the settings up when you next open them.

Before Foxkeeper changes a profile's `prefs.js` or shortcuts, it keeps a copy in
`~/Library/Application Support/Foxkeeper/Backups`.

Status: in development. See [DESIGN.md](DESIGN.md) for how it works and why.

## Build

Needs macOS 26, Xcode and an Apple Development certificate (Xcode › Settings › Accounts).

```bash
make install   # build, sign, install to /Applications and start
make test      # unit tests
make e2e       # tests against a real, headless Firefox with throwaway profiles
make uitest    # clicks through the app on made-up profiles

# try the app on made-up data
./scripts/demo-home.sh /tmp/demo
FOXKEEPER_HOME=/tmp/demo build/Foxkeeper.app/Contents/MacOS/Foxkeeper
```
