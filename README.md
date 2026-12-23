# Foxkeeper

A Mac app that keeps your Firefox settings the same across profiles, except where you want them different.

You keep one master settings file and a small override file per profile. Foxkeeper generates each
profile's `user.js` from them, which Firefox reads when that profile starts. Telemetry stays off everywhere.

```
~/.config/foxkeeper/master.js            settings for every profile
~/.config/foxkeeper/profiles/<name>.js   only what differs in that profile
```

Status: in development. See [DESIGN.md](DESIGN.md) for how it works and why.

## Build

Needs macOS 26, Xcode and an Apple Development certificate (Xcode › Settings › Accounts).

```bash
make install   # build, sign, install to /Applications and start
make test      # unit tests
make e2e       # tests against a real, headless Firefox with throwaway profiles
```
