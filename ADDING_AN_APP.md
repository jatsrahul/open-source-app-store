# Adding an app to the Open Source App Store

1. **Repository:** `jatsrahul/open-source-ios-app-<name>`, **public** (the store builds it without
   a token). Keep the original licence and credit the original authors; copyleft code (GPL/AGPL)
   must stay public anyway, since everyone who gets the app must be able to get its source.
2. **`oss/app.json`:** `name`, `slug`, `bundleIdentifier` (`io.github.jatsrahul.oss.<name>`),
   `developerName`, `subtitle`, `description`, `category`, `tintColor`, `minOSVersion`, `icon`
   (path to a 1024 px PNG), `sourceRepo`, `license`, and `privacy` (usage descriptions).
3. **`oss/build-ipa.sh`:** builds an **unsigned** `.ipa` on macOS into `oss/dist/<slug>-<version>.ipa`
   and writes `IPA`, `VERSION` and `SLUG` to `$GITHUB_ENV`. Only the main app target: extensions,
   widgets and Watch apps need a paid Apple account.
4. **Store update card:** the app reads `https://jatsrahul.github.io/open-source-app-store/source.json`
   on start, finds its own `bundleIdentifier`, and offers `sidestore://` or
   `livecontainer://install?url=<ipa>` when a newer version is listed.
5. **No workflows in the app repo.** Release by running **Build and publish app** here with the app
   repo's name and the branch, tag or commit. It builds the public code, creates the release
   `<slug>-v<version>` and updates the feed with this repository's own short-lived token.
6. **Before every release:** run the checks on the Cloudflare code runner (install, unit tests,
   web or Swift syntax checks, shell and workflow lint). Start the GitHub workflow only when they
   pass.
