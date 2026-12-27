# Helium for iPhone

Unofficial Rust, SwiftUI and WebKit feature port. Requires iOS 18.4 or newer. uBlock Origin Lite requires iOS 18.6 or newer.

## Interface

Follows Helium's Classic layout: tabs on top, then the toolbar and address bar, with the page in a rounded frame. Colors and sizes come from Helium's default theme and its touch metrics. iPhone changes:

- Forward appears only when there is a page to go forward to.
- Incognito tabs share the window. Switch between regular and incognito tabs with the arrow at the end of the tab strip.
- Editing the address hides the toolbar buttons.

Site icons are requested from the site you visit, without cookies. They are removed with your history, and icons from incognito tabs are never stored.

## Build

On a Mac with Xcode 27, an iOS 27 simulator, Homebrew and Rust via rustup:

```sh
brew install xcodegen
rustup target add aarch64-apple-ios aarch64-apple-ios-sim
xcodegen generate
open Helium.xcodeproj
```

Choose the Helium scheme and an iPhone. Device builds need your signing team and a unique bundle identifier. Run `cargo test --locked` for the core and `bash scripts/check-ios.sh 27` for the device build and simulator tests.

## GitHub Actions

Push the project to GitHub with Actions enabled. In **Actions → Build Helium for iPhone**, open the run and download **Helium-iPhone-unsigned** under Artifacts. Extract the ZIP to get the IPA. It needs Apple signing before installation. Check the separate iOS 27 simulator test step for results, and **Screenshots** for pictures of each screen.

## Extensions

Open the extensions button → Manage Extensions. Enable bundled extensions or import a trusted Manifest V3 ZIP with manifest.json at its root. Review site access before installing. WebKit API support varies. Native messaging, Chrome Store installation and Safari extension sharing are unavailable. Private tabs exclude extensions. Changing extensions reloads tabs.

## Sources

- App icon adapted from [SkyTok’s Konata icon](https://git.skytok.site/skytok/SkyTok/src/commit/454ec3a6927dbb1efe29b3436c7ba84c5bb43992/build/icons/cld_icon_konata%403x.png), © 2025–2026 @nebeesny (небесный), with the [Helium logo](https://github.com/imputnet/helium/blob/1e76334f58f7e5b8098e1724c1196fb901cdd759/resources/branding/app_icon/raw.png). The illustration was redrawn and the cloud replaced.
- [Helium](https://github.com/imputnet/helium/tree/1e76334f58f7e5b8098e1724c1196fb901cdd759) shortcut behavior, interface colors and sizes, logo and text, GPL-3.0. See LICENSE.
- [Helium Services](https://github.com/imputnet/helium-services/blob/24eb78e983a0623dbf374620526ed5219e9d1750/svc/bangs/bangs.json) shortcut index, MIT. See BANGS-LICENSE.txt.
- [uBlock Origin Lite for Safari](https://github.com/uBlockOrigin/uBOL-home/releases/tag/2026.1223.54), unmodified archive including licenses. [Source](https://github.com/gorhill/uBlock/tree/master/platform/mv3). SHA-256 `53a276b05d2e1201ba235427c2ebbf4a0b55f6c15e63b390407fe751a00a075f`.
