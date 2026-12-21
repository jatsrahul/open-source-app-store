# Open Source App Store

Free, open-source iPhone apps, installed **without the App Store and without a paid Apple
account**. Each person signs the apps with their own free Apple ID through
[SideStore](https://sidestore.io) inside [LiveContainer](https://github.com/LiveContainer/LiveContainer),
so Apple's 3-app limit for free accounts doesn't apply, and updates arrive over the air.

**Install page:** https://jatsrahul.github.io/open-source-app-store/

## Set up an iPhone (once)

On a Mac, plug in the iPhone (or keep it unlocked on the same Wi-Fi if it has trusted this Mac before), open Terminal and run:

```bash
bash <(curl -fsSL https://jatsrahul.github.io/open-source-app-store/install.sh)
```

It installs the Mac tools it needs, pairs with the iPhone, installs **LiveContainer + SideStore**
if it's missing (through [iloader](https://iloader.app), signed with your Apple ID), and shows a QR
code for this store's page, where each app installs inside LiveContainer with one tap. On the phone you still tap a few things Apple insists on:
**Trust** this computer, install **LocalDevVPN** from the App Store if your country has it (SideStore uses it to keep LiveContainer signed), trust your Apple ID under
*VPN & Device Management*, and turn on **Developer Mode**. Run it again any time: it only fixes
what's missing. `--status` just checks, `--cli` installs from the terminal with
[plumesign](https://github.com/claration/Impactor) instead of iloader.

Your Apple ID password only ever goes to Apple, through iloader or plumesign on your own Mac.

## Apps

| App | What it is | Source |
|---|---|---|
| **Gym** | Free workout tracker; all data stays on the iPhone; JSON/CSV export. Based on [openGym](https://github.com/DuarteSantos8/openGym) | [open-source-ios-app-gym](https://github.com/jatsrahul/open-source-ios-app-gym) |

The live list, with versions, is the store feed: [`docs/source.json`](docs/source.json).

## How it works

```
app repo (open-source-ios-app-<name>, public)
  code + oss/app.json + oss/build-ipa.sh
      │  checks pass on the Cloudflare code runner
      ▼
this repo: "Build and publish app" (manual)
  checks out the public app code ─► builds the .ipa on macOS
  ─► release <name>-v<version> ─► docs/source.json updated ─► GitHub Pages
                                                                  │
             the app shows an "Update available" card on open; one tap
             installs the new version inside LiveContainer
```

- **Feed:** `docs/source.json` (AltStore/SideStore source format), served by GitHub Pages.
- **Releases:** every app's `.ipa` lives in this repository's releases, tagged `<slug>-v<version>`.
- **Install page:** `docs/index.html`. **Installer:** `docs/install.sh`.
- **Adding an app:** [ADDING_AN_APP.md](ADDING_AN_APP.md).

GitHub Actions only run by hand, and only after the code has passed its checks on the Cloudflare
code runner: never on every push, and builds use free public-repo minutes.

## Licence

The hub (installer, page, scripts) is MIT. Each app has its own licence, linked from its entry.
