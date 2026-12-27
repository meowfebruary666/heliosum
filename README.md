# Heliosum

Helium for iPhone: an unofficial Rust, SwiftUI and WebKit port of the [Helium](https://helium.computer) browser. It is not affiliated with Helium. Requires iOS 18.4 or newer. uBlock Origin Lite requires iOS 18.6 or newer.

## Interface

The controls sit at the bottom, laid out like Safari's compact mode: Back, the address and a menu.

- Swipe the address bar sideways to change tabs, or up to see all tabs. The page follows your finger. Swiping past the last tab opens a new one.
- The bar shrinks with your finger while you scroll down and returns when you scroll up. Pull a page down to reload it.
- The icon next to the address opens page controls: zoom, reader, find, desktop site and extensions.
- Hold Back for the pages before this one, or the address to copy it or to paste and go.
- In the tab overview, swipe a tab to the left to close it.
- Hold the app icon for New Tab and New Incognito Tab. Both, and searching, are also available in Shortcuts and Siri.

Choose a theme in Settings:

- **Helium**: colors from Helium's default theme.
- **Liquid Glass**: the system material on iOS 26 and newer, and a blur on iOS 18.
- **Nothing**: black, white and one red, with dot matrix type. Nothing's own fonts are not free to redistribute, so it uses Doto and Geist.
- **Material 3**: a floating search bar, scalloped shapes and seven color schemes to choose from. iOS does not share the wallpaper’s colors with apps.

Liquid Glass, Nothing and Material 3 also show websites in their font, except code and icons. Settings can turn that off.

Each theme draws its own switches, lists, menus, dialogs and sheet headers. Liquid Glass uses the system’s. Menus that open when something is held, the share sheet, the keyboard and the file picker always look like iOS.

Each theme also moves in its own way: bubbles and electrons in Helium, droplets in Liquid Glass, a dot matrix in Nothing and turning shapes in Material 3. Animations can be turned off in Settings, and rest in Low Power Mode and with Reduce Motion. `bash scripts/check-ios.sh 27 motion` records them.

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

Push the project to GitHub with Actions enabled. In **Actions → Build Heliosum**, open the run and download **Heliosum-iPhone-unsigned** under Artifacts. Extract the ZIP to get the IPA. It needs Apple signing before installation. The simulator tests run only when the workflow is started by hand or the commit message contains `[test]`. They also save **Screenshots** of each screen.

## Extensions

Open an extension’s page in the Chrome Web Store, Firefox Add-ons or Edge Add-ons and tap **Add to Heliosum**, or import a ZIP, CRX or XPI file in Settings. Review its access before adding it. The package is downloaded from the store directly, without cookies, and the signature of Chrome and Edge packages is checked. WebKit decides what works: extensions that need a companion app, or browser features iPhone lacks, load only in part. Extensions are not updated automatically; add one again to update it. Private tabs exclude extensions. Changing extensions reloads tabs.

## Sources

- App icon adapted from [SkyTok’s Konata icon](https://git.skytok.site/skytok/SkyTok/src/commit/454ec3a6927dbb1efe29b3436c7ba84c5bb43992/build/icons/cld_icon_konata%403x.png), © 2025–2026 @nebeesny (небесный), with the [Helium logo](https://github.com/imputnet/helium/blob/1e76334f58f7e5b8098e1724c1196fb901cdd759/resources/branding/app_icon/raw.png). The illustration was redrawn and the cloud replaced.
- [Helium](https://github.com/imputnet/helium/tree/1e76334f58f7e5b8098e1724c1196fb901cdd759) shortcut behavior, interface colors and sizes, logo and text, GPL-3.0. See LICENSE.
- [Helium Services](https://github.com/imputnet/helium-services/blob/24eb78e983a0623dbf374620526ed5219e9d1750/svc/bangs/bangs.json) shortcut index, MIT. See BANGS-LICENSE.txt.
- [uBlock Origin Lite for Safari](https://github.com/uBlockOrigin/uBOL-home/releases/tag/2026.1223.54), unmodified archive including licenses. [Source](https://github.com/gorhill/uBlock/tree/master/platform/mv3). SHA-256 `53a276b05d2e1201ba235427c2ebbf4a0b55f6c15e63b390407fe751a00a075f`.
- [Doto](https://github.com/oliverlalan/Doto), [Geist](https://github.com/vercel/geist-font) and Google Sans Flex fonts, SIL Open Font License 1.1. See App/Fonts.
- Material 3 colors made with [material-color-utilities](https://github.com/material-foundation/material-color-utilities), and sizes from the tokens in [material-web](https://github.com/material-components/material-web) and [Jetpack Compose](https://github.com/androidx/androidx), all Apache-2.0. Nothing colors from the community's [brand reference](https://nothing.wiki/nothing/brand_reference). This app is not affiliated with Nothing or Google.
