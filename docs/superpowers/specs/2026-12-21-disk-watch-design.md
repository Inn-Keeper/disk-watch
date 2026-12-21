# Disk Watch: design

Status: version 1 built. "Disk Watch" is a working name.

## Why

Free space on a 460 GB Mac drops by several GB when AI tools run (it reached 176 MB on 2026-12-21).
CleanMyMac-style scans show what is big now, not what just grew. This app explains the drop.

## Goals

- Menu bar app showing free space.
- After a drop: what grew, by how much, over what period, and which AI/dev tools were running.
- Warn when space gets low.
- Lightweight in every sense (limits below).
- Runs on several of the user's own Macs without the App Store.

## Not in version 1

- Cleanup or deletion of any kind. Second version, under the deletion rules below.
- Proving which process wrote a file. The app reports what was running, not who is guilty.
- Syncing or comparing Macs, accounts, network access, auto-update.

## Limits

| | Target |
|---|---|
| App size | under 10 MB |
| Idle memory | under 50 MB |
| Idle CPU | close to 0% |
| History on disk | under 5 MB |
| Third-party packages | none |

Failing these means the app has failed, even if its features work.

## Approaches

- A. Scan on demand: lightest, but cannot explain a drop.
- **B. Menu bar watcher (chosen by the user):** cheap free-space check, folders measured only when needed.
- C. Constant file tracking: most detail, too heavy.

SwiftUI (chosen by the user) over Tauri (large build folders) and Electron (bundles Chromium).

## How it works

1. Every 60 s: read free space, swap size and which known tools are running. No folder access.
2. A folder scan runs in the background at low priority:
   - at first launch, to have a baseline to compare with;
   - when free space is 2 GB or more below the baseline: write a report, then start a new baseline;
   - when free space is 2 GB or more above the baseline (something was cleaned up): new baseline, no
     report. Otherwise a later drop would be hidden by the old, lower level;
   - when the baseline is over a day old and free space has not fallen: new baseline, no report.
     A small ongoing loss keeps the old baseline, so slow drops add up until they are reported.
   Losses are measured from the highest free space seen since the baseline, so a loss right after a
   cleanup is reported too, with a "Freed before this drop" line for the part folders cannot show.
   At most one automatic scan every 10 minutes, and never two at once.
3. Compare with the previous scan. The report lists each folder's growth, swap growth, and
   `Unexplained = drop in free space - net change found` (shown as "other space freed" if negative).
   Swap means the space macOS has set aside on disk for it, not the part in use.
4. Free space below 10 GB: one notification. It re-arms once space is back above 15 GB.

### Known folders

Simulator devices, Xcode, Claude app, `.claude`, `.codex`, `.ollama`, `.colima`, `.npm`, `.gradle`,
`.android`, `.cache`, `~/Library/Caches`, Cursor (with its app data), VS Code (with its extensions), `/private/tmp`, `/private/var/folders`.
A fixed list in code. Folders missing on a given Mac are skipped.

Measured on this Mac at low priority, 3 at a time: 47 s for the whole list. Simulators took 47 s,
npm 22 s, Gradle 20 s; all others under 10 s. Affordable after a drop, too heavy for every minute.

### Full scan

A button measures the largest folders in the home folder and `/Library`, to chase "Unexplained".
It takes minutes, shows progress and can be cancelled.

### Browsing

Added at the user's request, so they can clean up by themselves. "See more" lists every known folder.
Any folder in the known list or a full scan opens in place to show the largest files and folders
inside it, at any depth. A button shows the item in Finder. Folders that belong to a tool carry a
short caution. Nothing here is saved, and the app still deletes nothing.

## What the user sees

    16.9 GB free
    ----------------------------------
    6.2 GB lost, 2:00 PM to 3:10 PM
      Claude VM         +3.1 GB
      Swap (low RAM)    +2.0 GB
      npm cache         +0.8 GB
      Unexplained       +0.3 GB
      Running: Claude, Codex, VS Code
    ----------------------------------
    Biggest known folders
    Past drops
    Full scan    Open at login    Quit

Numbers above are an example.

## Data

One JSON file in `~/Library/Application Support/DiskWatch/`, with a version field, written atomically.
Holds the latest baseline, plus drop reports for 90 days, at most the newest 1,000. Per-minute readings stay in memory.
Tool names, folder sizes and times only; never file names or file contents. The deletion list below
is shown on screen and not saved.

## Deletion rules

Required by the user, for any version that can delete:

- Nothing is ever deleted without the user's own action. No automatic, scheduled or background cleanup,
  and no setting that turns one on.
- Before deleting, the app shows the full path of every file to be deleted. Long lists scroll and can be
  searched, but are never shortened to "and 4,000 more".

How to honour them (builder's calls):

- Nothing is preselected. The user selects items, sees the full list with sizes, then confirms.
- Only listed files are deleted. The list is checked again right before deleting; if files were added
  or changed, nothing is deleted and the updated list is shown.
- Files go to the Trash where possible, and the app says space returns only once the Trash is emptied.
- Items that another tool must remove, such as simulators, are deleted permanently. The app lists their
  files the same way and says beforehand that this cannot be undone.

## Failure cases

- Disk full: a failed save must not crash the app or damage the existing file. It keeps going in memory
  and tries to save again every minute.
- Folder unreadable or changing during a scan: count what can be read and mark the size as partial.
  A smaller partial size is never shown as space freed.
- A folder that takes longer than 15 minutes: stop measuring it and mark it as partial.
- App quit during a scan: stop the scan too.
- Mac asleep or app closed: the report says "since <last scan>", never implying an exact moment.
- Damaged history file: set it aside, start fresh, say so in the app.
- Sizes use allocated disk blocks, so sparse VM images are not overstated. APFS clones can still be
  counted twice, so sizes are labelled estimates.
- macOS frees deleted space gradually, so growth and free space may disagree briefly.

## Building and sharing

- Swift package, no Xcode project. A script builds the `.app` for Apple silicon and Intel.
- Minimum macOS 14, to be confirmed against the other Macs.
- No App Store or paid Apple account. Either build on each Mac, or copy the app over and allow it once
  in System Settings > Privacy & Security.
- Not sandboxed, since the sandbox would block reading these folders.

## Checks

- Small tests for the logic that can be wrong: drop trigger, growth and "Unexplained" arithmetic,
  low-space re-arming, trimming history, surviving a damaged file.
- One real run: write a temporary 3 GB file in a watched folder with enough space free, confirm the
  report names that folder, then remove the file.
- Measure app size, idle memory and idle CPU against the limits.
