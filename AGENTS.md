# AGENTS.md

Guidelines for Disk Watch: a macOS menu bar app that explains sudden drops in free
disk space. Design: `docs/superpowers/specs/2026-12-21-disk-watch-design.md`.

## Hard rules

- **Never delete the user's files without their own action.** The app only informs today: it has no
  delete function. Any future one must follow "Deletion rules" in the design: nothing automatic,
  nothing preselected, and the full path of every file shown before the user confirms.
- **Stay lightweight.** App under 10 MB, idle memory under 50 MB, idle CPU close to 0%, saved history
  under 5 MB. Missing a limit is a failure, even if the feature works.
- No third-party packages, no network access.
- Save only folder sizes, tool names and times: never file names or file contents. Browsing shows file
  names on screen only.

## Project

One Swift package with one app target, macOS 14 or later, Apple silicon and Intel.
No Xcode project. Tests use Swift Testing.

| File in `Sources/DiskWatch/`     | What it is                                                                  |
| -------------------------------- | --------------------------------------------------------------------------- |
| `Rules.swift`                    | Pure decisions: when to scan, what a report says, when to warn, what to keep |
| `Models.swift`                   | Saved data types                                                            |
| `SystemInfo.swift`               | Free space, swap, running tools                                             |
| `Scanner.swift`                  | Known folders, folder contents and full scan, measured with `du`            |
| `Command.swift`                  | One child process: cancel, time limit, stopped when the app quits           |
| `Store.swift`                    | History file: atomic saves, damaged files set aside                         |
| `Watcher.swift`                  | One-minute timer that connects the parts above                              |
| `PanelView.swift`, `App.swift`   | Menu bar item, panel, low-space notification                                |
| `Wording.swift`                  | Sizes, dates and labels shown to the user                                   |
| `ItemList.swift`                 | Browsable file and folder list, "Show in Finder"                            |
| `FullScan.swift`                 | State of the on-demand full scan                                            |

**Decide in `Rules`, act elsewhere**: thresholds and arithmetic stay pure and tested. Anything that
touches the clock, disk or processes is passed into `Watcher`, so tests can replace it.

## Working Principles

- YAGNI over SOLID: no overengineering, tech theater, or overkill solutions.
- Mind cyclomatic complexity.
- Keep views small.
- Write comments that explain what and why.
- Keep descriptions concise.

- Keep changes small, focused, and reviewable.
- Avoid unrelated refactors.
- Prefer existing project patterns over introducing new ones.
- Preserve accessibility and type safety.
- Never print, log, or commit secrets.

## Before Making Changes

- Inspect the relevant files first.
- Identify existing conventions for naming, testing, and file structure.
- Ask questions when requirements are unclear.

## Changelog

`CHANGELOG.md` records notable changes, newest entry first, grouped into Added / Changed / Fixed.
Add a dated entry for each day's work and leave earlier entries untouched: the file is a history,
never a summary of the latest state.

## After Making Changes

Run `swift test`, then `scripts/build-app.sh`, and open the built app.
CI does all three, on Apple silicon and Intel, on every push to main and every pull request.

If a command is unavailable or fails because of unrelated existing issues,
summarize what happened clearly.

## Commits

Commit only when asked. Short imperative subject, no type prefix. Commits and pull requests are
attributed to the repository owner only: no AI co-author trailers or "generated with" footers.

## Releases

1. Set the version in `scripts/build-app.sh` and move the changelog entry under it.
2. Run `swift test` and `scripts/build-app.sh`.
3. Tag `vX.Y.Z` and attach `build/Disk-Watch.zip` to the GitHub release. Keep that name: the README's
   download link depends on it.

## Review Expectations

Before calling a change complete, follow `REVIEW.md`: pick its risk tier and run
the triggered checks that match the diff. Its Report section lists what to include
when summarizing work.
