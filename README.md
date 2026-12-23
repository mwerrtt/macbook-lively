<div align="center">

<img src="docs/images/icon.png" width="120" alt="MacBook Lively icon">

# MacBook Lively

**Free, open-source live wallpapers for your Mac, on the desktop and the lock screen.**

[**Download for macOS**](https://github.com/mwerrtt/macbook-lively/releases/download/v1.2.0/MacBook-Lively-1.2.0.zip) · [Install](#install) · [Lock screen](#the-lock-screen) · [YouTube](#youtube) · [Development](#development) · [Türkçe](README.tr.md)

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-1f6feb) ![Swift](https://img.shields.io/badge/Swift-SwiftUI-f05138) ![License: MIT](https://img.shields.io/badge/license-MIT-2ea043)

<img src="docs/images/library.png" width="860" alt="The MacBook Lively library with a live preview of the current wallpaper">

</div>

## What it does

- **Moves your desktop.** Any video plays behind your icons, on every display and every Space.
- **Moves your lock screen.** One click adds your video to macOS's own moving wallpapers. One click puts the old one back.
- **Adds videos from YouTube.** Paste a link, pick a quality, and keep the whole video or only a part. Right-click a video later to change its quality.
- **Adds your own files.** Choose MP4, MOV or M4V files, or drop them on the window.
- **Stays out of the way.** It pauses by itself when you can't see it.
- **Speaks English and Turkish.** It follows your system language, or the one you pick in settings.

## Included wallpapers

Three original 4K loops, ready on first launch.

<img src="docs/images/wallpapers.gif" width="100%" alt="Northern Lights, Dusk Dunes and Drifting Deep, animated">

<div align="center"><b>Northern Lights</b> · <b>Dusk Dunes</b> · <b>Drifting Deep</b></div>

## Easy on the battery

<img src="docs/images/settings.png" width="640" alt="Power settings">

| The wallpaper pauses when | Default |
| --- | --- |
| The display is locked or asleep | Always |
| A window covers the desktop | On |
| Low Power Mode is on | On |
| The Mac gets hot | On |
| You use any other app | Optional |
| The Mac runs on battery | Optional |

Videos are decoded by the Mac's media hardware, and displays that show the same wallpaper share one decoder. You can also have added video files converted to a lower resolution or 30 fps when you add them.

## Install

1. Download **[MacBook-Lively-1.2.0.zip](https://github.com/mwerrtt/macbook-lively/releases/download/v1.2.0/MacBook-Lively-1.2.0.zip)** and unzip it. You need macOS 14 or later.
2. Drag **MacBook Lively** into your Applications folder and open it.
3. macOS blocks the first launch, because the app isn't signed with a paid Apple developer certificate. Open **System Settings > Privacy & Security**, scroll down and click **Open Anyway**. You only do this once.

The app stays in the menu bar after you close the window.

<details>
<summary><b>Build it yourself instead</b></summary>

You need Xcode or its Command Line Tools.

```bash
git clone https://github.com/mwerrtt/macbook-lively.git
cd macbook-lively
./scripts/build.sh
open dist
```

</details>

## The lock screen

<img src="docs/images/lockScreen.png" width="640" alt="The lock screen page">

macOS only lets its own moving wallpapers play on the lock screen. MacBook Lively adds your video to your user's copy of that list and selects it.

- No administrator password is needed, and no system file is changed.
- It replaces the macOS wallpaper on all desktops. Your previous choice is backed up, and **Restore previous** brings it back.
- This list isn't an official Apple interface, so a macOS update may break this feature. It was built and tested on macOS 26.
- If the app says the lock screen isn't ready, pick any moving landscape once in System Settings > Wallpaper.

## YouTube

The first time you add a link, the app downloads [yt-dlp](https://github.com/yt-dlp/yt-dlp) and [Deno](https://github.com/denoland/deno) from their official releases (about 80 MB) and checks them against the published SHA-256 sums. Only the picture is downloaded, never the sound.

Quality goes up to 4K on Macs that decode AV1 in hardware (M3 and later), and up to 1080p on others. Only add videos you have the right to use; downloading may be against YouTube's terms.

## Development

```bash
swift test                                      # run the tests
swift run -c release LoopRenderer <folder>      # render the included wallpapers again
LIVELY_HOME=/tmp/lively "dist/MacBook Lively.app/Contents/MacOS/MacBookLively"   # use a throwaway library
```

| Folder | Contents |
| --- | --- |
| `Sources/LivelyCore` | Library, YouTube links, pause rules, lock screen catalog |
| `Sources/MacBookLively` | Interface, desktop engine, importing |
| `Sources/LoopRenderer` | Metal shaders that draw the included wallpapers |
| `docs/PLAN.md` | Project plan (Turkish) |

## License

[MIT](LICENSE). The included wallpapers are covered by the same license.
