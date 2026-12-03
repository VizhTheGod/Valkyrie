# Valkyrie

Valkyrie is a standalone app manager, repository browser, app modifier, and direct installer built for TrollStore. It embeds a custom root helper and signing toolchain inside the app bundle, removing the need for p12 certificates, provisioning profiles, or a local installation server.

This project is built and tuned specifically for older devices that still run TrollStore, including iPhone 6s, iPhone 7, and other TrollStore compatible devices on iOS 15 and newer.

## Screenshots

<p align="center">
  <img src="Images/screenshots/screen1.png" width="190" alt="Sources" />
  <img src="Images/screenshots/screen2.png" width="190" alt="Library" />
  <img src="Images/screenshots/screen3.png" width="190" alt="Browse" />
  <img src="Images/screenshots/screen4.png" width="190" alt="About" />
</p>

1. Sources tab for managing AltStore, ESign, and Feather repositories.
2. Library tab for importing, modifying, and installing ipa or tipa packages.
3. Browse tab combining all added repositories with search, repo filter pills, and sorting.
4. About screen with project credits and acknowledgements.

## Features

1. Unified Browse tab aggregating apps across all added repositories with live search, horizontal repository filter pills, sorting by recent updates or name, pull to refresh, direct TrollStore install, and download to Library for modding.
2. Full Bundle Identifier modification with automatic synchronization of App Groups, application identifier, keychain access groups, iCloud containers, and container entitlements across the main app and embedded extensions so cloned apps such as Telegram or NagramX work without sandbox permission errors.
3. Tweak injection for dylib, deb, and framework files with ElleKit support, plus dylib removal and custom app name, version, and icon editing.
4. Built in TrollStore Entitlements editor supporting jit enablement, sandbox disable option, and custom xml plist entitlement merging through the root helper.
5. Fast native libarchive extraction and zero zip direct app bundle installation using copy on write cloning for quick imports and installs on older hardware.
6. Installed Apps tab to open apps, enable jit, switch between User and System registration, refresh registrations, and uninstall TrollStore apps directly inside Valkyrie.
7. Storage and Cache manager in Settings to inspect real disk usage and clear temporary files or cached images in one tap.

## Installation and Build

1. Download the latest Valkyrie.tipa from GitHub Releases and install it directly with TrollStore on any supported device running iOS 15 or newer.
2. To build from source on macOS with Xcode installed, clone this repository and run make package inside the project directory to generate packages/Valkyrie.tipa.

## Credits

1. VizhTheGod (https://github.com/VizhTheGod): TrollStore port and maintainer.
2. claration (https://github.com/claration): Original Feather creator.
3. Nagata Asami (https://github.com/Nyasami): Main contributor.
4. opa334 (https://github.com/opa334): TrollStore, ChOma, and CoreTrust bypass.

## License

Valkyrie is released under the GNU General Public License v3.0. See the LICENSE file in this repository for full license terms.
