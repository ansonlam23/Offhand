# Offhand

A macOS menu bar app that clicks and types in other apps for you, without touching your mouse.

You describe what you want in plain English ("keep clicking Queue every 3 seconds until the page says Match Found"). Offhand reads the target app's Accessibility tree (or a Chrome page over the DevTools Protocol), asks an LLM to turn your instruction into a small JSON macro, and saves it. Replays run with no LLM calls.

Everything goes through `AXUIElement` actions or Chrome DevTools Protocol commands, so your cursor never moves and the target can sit in the background. Offhand never falls back to real mouse events.

> Work in progress. See the commit log for what's done so far.

## Build and run

Needs macOS 14+ and Xcode 16 (or the matching command line tools).

```sh
make app     # builds build/Offhand.app
make run     # builds and opens it
make test    # unit tests
make cli     # builds offhandctl, a debugging CLI
```

Offhand lives in the menu bar (no Dock icon). On first launch it asks for Accessibility access.

### Signing and the Accessibility permission

macOS ties the Accessibility grant to the app's code signature. `scripts/build-app.sh` signs with the first "Apple Development" or "Developer ID Application" certificate in your keychain, so the grant survives rebuilds. Set `OFFHAND_SIGN_IDENTITY` to pick a specific one. With no certificate it falls back to ad-hoc signing, and you'll have to switch Offhand off and on again in System Settings after every build.

## offhandctl

A small CLI over the same code, handy for seeing what Offhand sees:

```sh
offhandctl apps                 # running apps
offhandctl tree Calculator      # the snapshot an LLM would get
```

It runs with your terminal's Accessibility permission, so the terminal app needs to be allowed too.

## License

MIT
