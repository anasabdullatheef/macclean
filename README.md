# macclean

A fast, interactive Mac storage cleanup tool built with Swift. Scans your Mac for space-hogging caches, build artifacts, and temporary files — then lets you pick what to remove.

![macclean screenshot](https://img.shields.io/badge/platform-macOS%2013%2B-blue) ![Swift 5.9+](https://img.shields.io/badge/swift-5.9%2B-orange)

## What it cleans

| Category | Typical Size |
|----------|-------------|
| Xcode Derived Data & Archives | 3-20 GB |
| iOS/tvOS/watchOS/xrOS Simulator Runtimes | 10-100+ GB |
| Yarn / npm / pnpm caches | 2-10 GB |
| Homebrew cache | 1-5 GB |
| CocoaPods cache | 0.5-3 GB |
| pip cache | 0.5-2 GB |
| Gradle / Android build caches | 2-10 GB |
| Dart/Flutter pub cache | 1-5 GB |
| Adobe, Playwright, browser caches | 1-5 GB |
| Time Machine local snapshots | 2-20 GB |
| Downloads folder | varies |

## Install

### Homebrew (easiest)

```bash
brew tap anasabdullatheef/tap
brew install macclean
```

### Download binary

Download the latest release from [Releases](https://github.com/anasabdullatheef/macclean/releases), then:

```bash
chmod +x macclean
sudo mv macclean /usr/local/bin/
```

### Build from source

Requires Xcode or Swift toolchain (5.9+):

```bash
git clone https://github.com/anasabdullatheef/macclean.git
cd macclean
swift build -c release
sudo cp .build/release/macclean /usr/local/bin/
```

## Usage

```bash
macclean
```

The tool will:

1. Scan your Mac for cleanable files
2. Show a color-coded table with sizes
3. Let you pick items to clean (by number, range, or "all")
4. Ask for confirmation before deleting
5. Show how much space was freed

### Example output

```
  macclean — Mac Storage Cleanup Tool
  ─────────────────────────────────────────

  Scanning your Mac for cleanable files...

  #   Category                       Size           Detail
  ──  ─────────────────────────────  ─────────────  ──────────────────────────────
   1  Xcode Derived Data             3.2 GB         Build caches, index data
   2  Yarn Cache                     7.1 GB         Yarn package cache
   3  Homebrew Cache                 2.0 GB         Downloaded formulae & casks
   4  Other App Caches               1.8 GB         5 app caches (excl. Google & Apple)
      ──  ─────────────────────────────  ─────────────
      Total cleanable:                14.1 GB
      Current free space:             44.0 GB

  Select items to clean (e.g. 1,3,5 or "all", q to quit): all

  Will clean 4 item(s) totaling 14.1 GB
  Proceed? (y/n): y

  Cleaning Xcode Derived Data... done (3.2 GB)
  Cleaning Yarn Cache... done (7.1 GB)
  Cleaning Homebrew Cache... done (2.0 GB)
  Cleaning Other App Caches... done (1.8 GB)

  ─────────────────────────────────────────
  Freed:       14.1 GB
  Free space:  44.0 GB → 58.1 GB
```

## How it works

- Uses only Foundation APIs and `xcrun simctl` — no third-party dependencies
- Scans directories to calculate actual sizes
- Skips Google and Apple system caches by default
- Removes only safe-to-delete caches and build artifacts
- Always asks for confirmation before deleting

## Requirements

- macOS 13 (Ventura) or later
- Xcode Command Line Tools (for simulator cleanup)

## License

MIT
