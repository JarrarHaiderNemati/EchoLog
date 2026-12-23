# EchoLog

A privacy-first native macOS app that combines playback activity from online and local sources into one personal recap.

## Features

- Track qualifying YouTube and YouTube Music playback via a Chrome/Edge extension.
- Play local audio files using the built-in player.
- Optionally track playback from the macOS Music app.
- View monthly, yearly and all-time activity, recent plays and top entries.
- Match titles and YouTube IDs, with manual renaming and merging for alternate versions.
- Queue browser playback events while the desktop app is closed and sync them when it is available.
- Reset play statistics or clear the entire entry library.
- Store activity locally without cloud services or paid APIs.

## Requirements

- Apple Silicon Mac running macOS 14 or later.
- Swift toolchain (Apple Command Line Tools or Xcode).
- Google Chrome or Microsoft Edge for online tracking.
- Node.js for browser extension tests.

## Build and run

Clone the repository, then run:

```bash
./build.sh
```

Open the resulting `EchoLog.app`. The build script creates a locally ad-hoc-signed application; it is not distributed through the Mac App Store.

## Connect the browser extension

1. Open EchoLog and select **Connect**.
2. In Chrome or Edge, navigate to `chrome://extensions` or `edge://extensions`.
3. Enable Developer mode, choose **Load unpacked**, and select the repository's `BrowserExtension` directory.
4. Copy the pairing code from the app's Connect page and paste it into the extension popup.
5. Reload any already-open YouTube tabs.

The extension checks the current video's category and playback metadata, then uses title and channel heuristics when necessary. This is not audio recognition: false positives and missed entries remain possible.

## Counting and matching

A play qualifies after 30 seconds of observed playback, or half the track's duration if shorter. Pauses and large seeks do not add listening time. A new replay can qualify separately.

EchoLog groups normalized titles and remembers YouTube video IDs. Use **Library** to merge versions that have different titles. Matches are metadata-based, not acoustic fingerprinting.

If the app is closed, the browser stores qualifying events locally until the app is reachable again. Queued events currently use their delivery time for the recap. The local audio player and optional Music monitoring require EchoLog to be running.

## Privacy

EchoLog stores its history in the user's macOS Application Support directory. The browser bridge binds only to localhost and uses a private pairing code. The extension reads YouTube playback metadata and communicates with the local app. No activity is uploaded to a cloud service.

**Clear stats** resets plays but preserves entry matches. **Clear library** also removes entries and matches, without deleting downloaded audio files or resetting your pairing code. Pending browser events can arrive after a reset.

## Tests

```bash
./tests/run.sh
```

Tests use temporary synthetic data, not your listening library.

## Current limitations

- The desktop app currently targets Apple Silicon macOS.
- Arbitrary players such as VLC, QuickTime and Safari are not monitored.
- Browser extensions are currently intended for desktop Chromium browsers.
- Playback on mobile devices and historical YouTube account statistics are not imported.
- The YouTube filter and title matching are heuristic.

EchoLog is an independent personal project, developed with AI-assisted coding. It is not affiliated with YouTube or Apple.
