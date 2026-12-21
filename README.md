# Disk Watch

A small macOS menu bar app that explains sudden drops in free disk space.

It checks free space every minute. When 2 GB or more is lost, it measures a fixed list of AI and
developer folders and shows what grew, plus which tools were running at the time. It also warns once
when free space falls below 10 GB.

It only informs: it has no delete function and no network access. It saves folder sizes, tool names and
times in `~/Library/Application Support/DiskWatch/`.

## Build

Needs macOS 14 or later and Xcode.

    swift test
    scripts/build-app.sh            # Apple silicon and Intel
    scripts/build-app.sh --native   # this Mac only
    open "build/Disk Watch.app"

Move the app to `/Applications` before turning on "Open at login".

## Use it on another Mac

Copy `build/Disk Watch.app` over and open it. macOS blocks it the first time: go to
System Settings > Privacy & Security and choose Open Anyway. New versions may need this again.

## Reading a report

- **Unexplained** is lost space not found in the known folders. Run a full scan to look further.
- **Swap** is disk space macOS sets aside when memory runs low.
- **(partial)** means macOS did not let the app read all of a folder.
- Running tools are listed because they were open, not because they caused the drop.
- Sizes are estimates. Copies that share space on disk can be counted twice, and macOS frees deleted
  space gradually.
