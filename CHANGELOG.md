# Changelog

Notable changes to Disk Watch, newest first.

## 0.1.1 - 2026-12-21

### Added

- Measures Cursor's app data folder. On a Mac that has it, the first drop report after updating may show the whole folder as growth.
- MIT license.
- Download link that always gets the newest release.
- Automatic tests on Apple silicon and Intel, which also start the built app.

### Changed

- Asks for permission to send notifications at launch, so the first low-space warning isn't lost.

### Fixed

- Quitting during a measurement now stops it, instead of leaving it running in the background.
- A measurement that takes longer than 15 minutes is stopped and marked partial, so it can't block later ones.
- The low-space warning also appears while the panel is open.

## 0.1.0 - 2026-12-21

### Added

- Menu bar item showing free space, checked every minute.
- Drop reports: when 2 GB or more is lost, shows which of 17 known AI and developer folders grew, swap growth, what is unexplained, and which tools were running.
- One warning when free space falls below 10 GB, re-armed above 15 GB.
- Full scan of the largest folders in the home folder and Library, with progress and cancel.
- Refresh button (⌘R) that measures right away.
- Browse the largest files and folders inside any listed folder, with "See more" and a button to show each one in Finder.
- Cautions on folders where deleting files by hand breaks a tool or loses its data.
- Past drops, kept for 90 days on this Mac only.
- Open at login.

The app only informs: it has no delete function and no network access.
