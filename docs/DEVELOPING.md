# Developing cowcat.ai

Everything a contributor needs lives here; user documentation is in
[GUIDE.md](../GUIDE.md) and [README.md](../README.md).

## Requirements

- macOS 14+ on Apple silicon, Xcode 15+ (Swift 5.10 toolchain).
- [LM Studio](https://lmstudio.ai) for local or LM Link models (optional for
  development, required for manual testing).
- Python 3.9+ for the dispatcher when running from source.

## Layout

| Path | Purpose |
| --- | --- |
| `Sources/BionicMetal` | SwiftUI app + Metal transcript renderer (directory keeps the former project codename) |
| `Dispatcher` | Python model router (quota, routing, cost ledger) |
| `scripts` | Build and packaging helpers |
| `.github/workflows` | CI: release build + test run on macOS |

The dispatcher is bundled into the app at build time; the shipped app is
self-contained and the Python core is never installed system-wide.

## Build and test

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
swift build -c release
./scripts/make_app.sh          # assembles cowcat.ai.app
```

Self-tests (all take `--flag`, print JSON, exit non-zero on failure):

```sh
.build/release/CowcatAI --selftest
.build/release/CowcatAI --ws-switch-test
.build/release/CowcatAI --model-server-test
.build/release/CowcatAI --model-selection-test
.build/release/CowcatAI --dispatch-catalog-test
.build/release/CowcatAI --server-launcher-test
.build/release/CowcatAI --device-policy-test
.build/release/CowcatAI --import-bionic-test
```

Dispatcher tests:

```sh
cd Dispatcher && python3 -m unittest discover -s tests
```

## Versioning

`VERSION` (app) and `Dispatcher/VERSION` move independently; both are shown in
the app and the dispatcher selftest enforces they match their Swift constants.

## Security notes for contributors

- Never commit API keys or personal paths; the dispatcher key lives in the
  user's Keychain.
- State under `~/Library/Application Support/cowcat.ai` is owner-only; any
  new file written there must be created 0600 and its directory 0700.
- Peer/LAN features are LAN-only by design; do not add internet-facing
  listeners.
