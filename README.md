# Disk Watch

A small macOS menu bar app that explains sudden drops in free disk space.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/panel-dark.png">
  <img src="assets/panel-light.png" width="420" alt="Disk Watch panel: 16.9 GB free, and a 6.2 GB drop explained by the Claude VM, swap and the npm cache">
</picture>

*Example data.*

It checks free space every minute, or right away with the refresh button. When 2 GB or more is lost, it measures a fixed list of AI and
developer folders and shows what grew, plus which tools were running at the time. It also warns once
when free space falls below 10 GB.

Open any folder in the lists to see the largest files and folders inside it, as deep as you like, and
use the folder button to show an item in Finder and clean up yourself.

It only informs: it has no delete function and no network access. It saves folder sizes, tool names and
times in `~/Library/Application Support/DiskWatch/`.

## Install

**[Download Disk Watch](https://github.com/Inn-Keeper/disk-watch/releases/latest/download/Disk-Watch.zip)**
(macOS 14 or later, Apple silicon or Intel)

1. Unzip it and move `Disk Watch.app` to your Applications folder.
2. Open it. macOS blocks it the first time, because the app isn't notarized by Apple.
3. Go to System Settings > Privacy & Security, scroll down and choose Open Anyway. New versions may
   need this again.
4. Click the free space in the menu bar and turn on "Open at login".

### Use it on another Mac

Download it there, or copy `Disk Watch.app` over with AirDrop or a USB drive, then follow the same
steps. Each Mac keeps its own history and starts with its own measurements. A Mac managed by an
employer may not allow the app.

## Build

Needs Xcode.

    swift test
    scripts/build-app.sh            # Apple silicon and Intel, app and zip in build/
    scripts/build-app.sh --native   # this Mac only
    open "build/Disk Watch.app"

## Reading a report

- **Unexplained** is lost space not found in the known folders. Run a full scan to look further.
- **Freed before this drop** is space that was cleaned up after the last measurement, before the loss.
- **Swap** is disk space macOS sets aside when memory runs low.
- **(partial)** means macOS did not let the app read all of a folder.
- Running tools are listed because they were open, not because they caused the drop.
- Sizes are estimates. Copies that share space on disk can be counted twice, and macOS frees deleted
  space gradually.

## Footprint

Measured for 0.1.0 on an Apple silicon Mac with macOS 26:

| | Measured | Limit |
|---|---|---|
| App size | 1.5 MB | 10 MB |
| Memory, after launch / after using the panel | 16 MB / 30 MB | 50 MB |
| CPU with the panel closed | 0.04% | close to 0% |

The panel's own scans run as separate low-priority `du` processes.

## Known gaps in 0.1.0

- Not tested on macOS 14 or on an Intel Mac.
- `du` has no time limit, so one that never finishes would stop new measurements until a restart.

- Quitting during a measurement leaves it running in the background until it finishes.
- Cursor's `~/Library/Application Support/Cursor` folder isn't in the known list.
- The low-space warning may not show while the panel is open, and macOS asks for permission only at
  the first warning.

## Project

[Design](docs/superpowers/specs/2026-12-21-disk-watch-design.md) · [Changelog](CHANGELOG.md) ·
[Guidelines](AGENTS.md) · [Review checklist](REVIEW.md)

## License

[MIT](LICENSE)
