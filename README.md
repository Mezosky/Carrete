<h1 align="center">
  <img src="docs/carrete.png" alt="" width="144" height="144"><br>
  Carrete
</h1>

<p align="center">
  <strong>A native video library for macOS</strong><br>
  Save video links, watch offline, and pick up where you left off.
</p>

<p align="center">
  <a href="#getting-started">Get started</a> ·
  <a href="#library">Library</a> ·
  <a href="#playback-and-downloads">Downloads</a> ·
  <a href="#keyboard-shortcuts">Keyboard shortcuts</a>
</p>

![Carrete Home with a featured video and the Continue Watching row](docs/screenshots/home.png)

## Getting started

Carrete requires macOS 14 or later and Xcode or the Xcode Command Line Tools.

```
git clone https://github.com/Mezosky/Carrete.git
cd Carrete
bash build.sh
```

The script builds and opens `build/Carrete.app`. Use `bash build.sh --no-open` to update the app without interrupting an open session. You can also open `Package.swift` in Xcode, run `swift run` for development, or run `swift test` to check the build.

Select **Add Link** to paste a video URL. On Home, select **Resume** to continue watching or use the circular arrow to start over. For downloaded videos with a known duration, **Explore Scenes** lets you jump to a specific moment. Carrete generates scene thumbnails locally.

## Library

Search by title or creator, switch between grid and list views, and sort by title, date added, or last watched. Drag a video onto a folder or choose **Move to** from its context menu. Double-click a title to edit it.

![My Library in grid view with folders and playback progress](docs/screenshots/library.png)

## Playback and downloads

Carrete plays Dailymotion videos in an embedded WebKit player. Direct links to MP4, M4V, MOV, M3U8, MP3, and M4A files use AVPlayer. Other pages open in a web view with content blocking. You can move the player into a floating window while you work.

Click the download arrow on a video or choose **Download** from its menu. Keep the app open until the download finishes. Use the cancel button to stop a download or the folder icon to reveal a saved file in Finder.

- Direct files keep their original format. Compatible Dailymotion videos are saved as MP4 files in `~/Movies/Carrete`. Carrete adds a number if the filename already exists.
- Dailymotion downloads support on-demand MP4 and unencrypted HLS with combined audio and video. Live streams, protected content, and standalone M3U8 links are excluded.
- Playback uses the local copy when available. If you delete the file, Carrete uses the original link. Removing a library entry leaves the downloaded file on disk.

![Downloads in list view with saved videos and resume times](docs/screenshots/downloads.png)

## Keyboard shortcuts

| Shortcut | Action |
| --- | --- |
| `Esc` | Close search, bring the floating player back, or exit full screen. In the player, return to the previous view. From Library or Downloads, return Home. |
| `Space` or `K` | Play or pause |
| `←` / `→` | Skip back or forward 5 seconds |
| `J` / `L` | Skip back or forward 10 seconds |
| `↓` / `↑` | Lower or raise video volume by 5% |
| `M` | Mute or unmute |
| `F` | Toggle full screen |
| `⌘[` | Go back from the player |
| `⌘1` / `⌘2` / `⌘3` | Open Home, Library, or Downloads |
| `⌘F` | Search |
| `⌘N` / `⇧⌘V` | Add a link or paste one directly |
| `⌃⌘S` | Show or hide folders |

Playback shortcuts work with direct media, downloads, and Dailymotion videos that expose playback controls to the app.

## Local storage

Carrete stores the library in `~/Library/Application Support/Carrete/library.json` and original Dailymotion artwork in `~/Library/Caches/Carrete/Portadas`. It scales and sharpens covers for display without modifying the cached originals.

## Project structure

| Files | Responsibility |
| --- | --- |
| `Models.swift`, `LinkResolver.swift` | Library storage, folders, link detection, and metadata |
| `ContentView.swift`, `HomeView.swift`, `LibraryView.swift` | Navigation, featured video, scene previews, search, and downloads |
| `Players.swift`, `PlaybackKeys.swift` | Playback sessions, floating player, watch progress, and keyboard shortcuts |
| `Blockers.swift`, `Upscaler.swift` | WebKit content rules and GPU upscaling for web playback |
| `Downloads.swift`, `DailymotionDownload.swift` | Download progress, cancellation, media selection, and MP4 export |
| `Cover.swift` | Artwork caching and Core Image scaling |
| `CarreteMark.swift`, `Scripts/MakeIcon.swift` | Vector logo and macOS app icon |

## Rebuild the app icon

```bash
mkdir -p build
swiftc Sources/Carrete/CarreteMark.swift Scripts/MakeIcon.swift -o build/MakeIcon
build/MakeIcon build/Carrete.iconset
iconutil -c icns build/Carrete.iconset -o Support/Carrete.icns
bash build.sh --no-open
```

## Screenshot credits

The screenshots show a demo library with fictional titles, creators, durations, and viewing progress. Cover images come from the NASA Image and Video Library.

- [Saturn](https://images.nasa.gov/details/PIA17172) · NASA/JPL-Caltech/SSI
- [Earthrise](https://images.nasa.gov/details/as08-14-2383) · NASA, William Anders
- [Apollo 11](https://images.nasa.gov/details/as11-40-5903) · NASA, Neil Armstrong
- [Orion Nebula](https://images.nasa.gov/details/PIA01322) · NASA/JPL-Caltech/STScI
- [Perseverance landing](https://images.nasa.gov/details/PIA24428) · NASA/JPL-Caltech
- [Venus](https://images.nasa.gov/details/PIA00271) · NASA/JPL
