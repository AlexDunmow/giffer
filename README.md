# Giffer

A Flutter app for finding, collecting, and copying animated GIFs. Giffer opens
to your local library, keeps the GIFs you use, and makes favourites easy to find
again. Desktop integrations put it in the GNOME top bar or macOS menu bar.

![Giffer's desktop library showing four geometric sample GIFs](docs/images/giffer.webp)

*Actual app screenshot with an illustrative sample library. The four geometric
animations were created for this capture; they are not bundled with the app.*

## What it does

- **Keep a local library.** Import GIF files, paste GIF data or a GIF URL, or
  download directly from an HTTP(S) URL. Identical imports are deduplicated.
- **Find the right GIF.** Search saved display names locally, or search Tenor
  and an optional GIPHY source with independent pagination.
- **Copy and keep.** Selecting a GIF saves it to the library and puts animated
  GIF data on the system clipboard.
- **Organise your collection.** Star favourites, rename saved GIFs, and remove
  items from the library. Renaming changes the display name without changing
  the stored GIF.
- **Export on desktop.** Choose **Save As…** from a GIF's three-dot menu in
  My library, Favourites, or Search. Exporting a search result also keeps a
  library copy.

Giffer is a standalone app with a clipboard workflow. The mobile projects use
the same library and search interface; they do not provide a system keyboard
extension. Whether a pasted GIF remains animated depends on the receiving app's
clipboard support. **Save As…** is available on desktop only.

## Build and install

Use a Flutter SDK whose bundled Dart version satisfies `^3.10.7`, as specified
in [pubspec.yaml](pubspec.yaml), plus the build tools for your target platform.
Start with:

```sh
git clone https://github.com/AlexDunmow/giffer.git
cd giffer
flutter doctor
flutter pub get
```

### Linux / GNOME

Install the [Flutter Linux build prerequisites](https://docs.flutter.dev/platform-integration/linux/setup).
The local installer targets **x86-64 GNOME** and also needs Python 3 and
`gsettings`. The extension declares GNOME Shell versions 45–50.

```sh
./scripts/install-local.sh
```

This builds a release bundle, installs it under `~/.local/lib/giffer`, adds a
launcher at `~/.local/bin/giffer`, installs the GNOME extension, and registers
**Ctrl+Alt+G**. The top-bar menu provides **Open Giffer** and **Quit Giffer**.
If the top-bar button does not appear after the first install, log out and back
in once.

To run from source without installing the GNOME integration:

```sh
flutter run -d linux
```

To uninstall the app, extension, and shortcut:

```sh
./scripts/uninstall-local.sh
```

The uninstaller preserves your data under `~/.giffer`, including the library.

### macOS

On a Mac with the [Flutter macOS toolchain](https://docs.flutter.dev/platform-integration/macos/setup):

```sh
flutter build macos --release
open build/macos/Build/Products/Release/Giffer.app
```

Closing the window keeps Giffer available from its menu-bar icon. Use **Open
Giffer** to reopen it or **Quit Giffer** to exit.

### Android and iOS

The repository includes Android and iOS application projects. With the Android
SDK configured, including on Linux:

```sh
flutter build apk
```

The APK is written to `build/app/outputs/flutter-apk/app-release.apk`.

iOS builds require macOS and the [Flutter iOS toolchain](https://docs.flutter.dev/platform-integration/ios/setup),
including Xcode. Configure your signing team in the Xcode project for a signed
device build:

```sh
flutter build ios
```

These are source-build instructions; the presence of a platform project does
not establish device testing or App Store availability.

## Search source setup

**Tenor** requires no key entry in Giffer. The app loads the public web-client
configuration from `tenor.com` and caches its endpoint and web key in memory.
This integration depends on Tenor's website structure and can stop working if
the site changes. Provider failures are handled separately, so available GIPHY
results and your local library remain usable.

**GIPHY** is optional and needs your own developer API key. Follow the
[GIPHY API quickstart](https://developers.giphy.com/docs/api/),
then open **Search source settings** using the tune icon at the top right of
Giffer and save your key. For development, the app also reads `GIPHY_API_KEY`
from its environment when no stored key is present. A stored key takes priority.

## Local data

| Platform | Storage |
| --- | --- |
| Linux | `~/.giffer/config.json` and `~/.giffer/library/` |
| macOS, Android, iOS | `config.json` and `library/` inside the platform application-support directory |

The library's `.library.json` records display names, favourites, and source
mappings. Back up the whole library directory to preserve that information
alongside your GIFs. Imports must contain GIF data and are limited to 64 MiB
per file; an image-page URL is not a direct GIF download.

The GIPHY key is stored in `config.json`, not in an operating-system keychain.
On Linux and macOS, saves set the configuration directory to owner-only access
and the file to owner read/write. Keep this personal configuration out of the
repository. Web searches and remote imports make network requests; saved GIFs
can be browsed and copied locally.

## Development and validation

```sh
flutter analyze
flutter test
```

The tests exercise provider pagination and failure handling, controller save
and copy behaviour, GIF export, and widgets including the compact layout and
window hide/reopen lifecycle. Native clipboard behaviour and desktop shell
integration should also be checked on the target system.

To check the live Tenor integration separately:

```sh
dart run tool/tenor_probe.dart "search terms"
```

This probe makes a real network request and is separate from the test suite.

The main code is in [lib/src](lib/src): the controller coordinates the app,
services handle storage, clipboard, exports, and search, and screens/widgets
render the interface. Native desktop integration lives in [linux](linux),
[macos](macos), and [packaging/gnome-extension](packaging/gnome-extension).
