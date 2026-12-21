# Disk Watch Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A tiny macOS menu bar app that explains sudden drops in free disk space and warns when space is low.

**Architecture:** One Swift package with one app target. Pure functions decide when to scan and what a report says; thin wrappers read the system; one observable `Watcher` connects them to a SwiftUI panel. Folders are measured by the system's `du` in a low-priority child process, so scan memory never counts against the app.

**Tech Stack:** Swift 6, SwiftUI `MenuBarExtra`, Swift Testing, ServiceManagement, UserNotifications. No packages.

**Spec:** `docs/superpowers/specs/2026-12-21-disk-watch-design.md`

## Global Constraints

- macOS 14 or later; Apple silicon and Intel in one app. Not sandboxed.
- App under 10 MB, idle memory under 50 MB, idle CPU close to 0%, history under 5 MB.
- No third-party packages, no network access.
- **No delete function in version 1.** App code never removes, moves or trashes the user's files. The only file it moves is its own damaged history.
- Saved data holds tool names, folder sizes and times only.
- Sizes are `Int64` bytes. 1 GB = 1,000,000,000 bytes, as in Finder. `du -k` output is multiplied by 1024.
- Commits: short imperative subject, no type prefix, no Claude or co-author lines.

## Review Focus

1. Space is cleaned up, then lost again: the later drop must still be reported (Task 2).
2. An app such as "CursorUIViewService" or "CodeMeter" must not be reported as Cursor or VS Code (Task 3).
3. A folder that could not be fully read must show as partial, not as space freed (Tasks 2 and 3).
4. The disk is full when saving: the previous history must survive (Task 4).
5. The Mac sleeps mid-scan or the clock moves backwards: no crash, no second scan at once (Tasks 2 and 5).

## Files

| File | Responsibility |
|---|---|
| `Package.swift`, `.gitignore`, `README.md` | Package, ignored build output, how to build and copy to another Mac |
| `Sources/DiskWatch/Models.swift` | Saved data types |
| `Sources/DiskWatch/Rules.swift` | Pure decisions and report arithmetic |
| `Sources/DiskWatch/SystemInfo.swift` | Free space, swap, running tools |
| `Sources/DiskWatch/Scanner.swift` | Known folders, `du`, full scan |
| `Sources/DiskWatch/Store.swift` | Load and save the JSON history |
| `Sources/DiskWatch/Watcher.swift` | Timer, state, notification |
| `Sources/DiskWatch/App.swift`, `PanelView.swift` | Menu bar item and panel |
| `scripts/build-app.sh` | Builds and signs `build/Disk Watch.app` |
| `Tests/DiskWatchTests/*.swift` | One test file per logic file |

---

### Task 1: Empty app that meets the limits

Comes first because a SwiftUI app that idles above 50 MB would sink the whole approach.

**Interfaces:** Produces `SystemInfo.freeBytes() throws -> Int64` and the build script.

- [ ] **Step 1:** Run `git init -b main` in `disk-watch`. Ignore `.build/` and `build/`. Commit the spec and plan: "Add design and build plan".
- [ ] **Step 2:** Create `Package.swift` (tools 6.0, `.macOS(.v14)`, executable `DiskWatch`, test target `DiskWatchTests`).
- [ ] **Step 3:** Write the failing test:

```swift
@Test func freeSpaceIsPlausible() throws {
    let free = try SystemInfo.freeBytes()
    #expect(free > 0 && free < 100_000_000_000_000)
}
```

- [ ] **Step 4:** Implement with `URLResourceValues.volumeAvailableCapacity` on the home folder. It matches `df`; the "important usage" variant does not, so do not use it. Create a fresh `URL` per call, since values are cached.
- [ ] **Step 5:** Add a `MenuBarExtra` (`.window` style) showing free space and a Quit button. Set `LSUIElement` so there is no Dock icon.
- [ ] **Step 6:** Write `scripts/build-app.sh`: `swift build -c release --arch arm64 --arch x86_64`, assemble the bundle with id `com.innkeeper.diskwatch` and `LSMinimumSystemVersion` 14.0, then sign ad hoc (`codesign --force --sign -`). With `--native` it builds only for the current Mac.
- [ ] **Step 7:** Verify. `swift test` passes; `lipo -archs` prints `x86_64 arm64`; `du -sh` on the app is under 10 MB. Launch it, open and close the panel once, wait a minute, then `footprint <pid>` is under 50 MB. **If it is over, stop and report to the user.**
- [ ] **Step 8:** Commit: "Add menu bar app showing free space".

### Task 2: Rules and report arithmetic

**Interfaces:** Produces:

```swift
struct FolderSize: Codable, Equatable, Sendable { var name: String; var bytes: Int64; var partial: Bool }
struct Baseline: Codable, Equatable, Sendable { var date: Date; var free: Int64; var swap: Int64; var folders: [FolderSize] }
struct Change: Codable, Equatable, Sendable { var name: String; var bytes: Int64; var partial: Bool }
struct DropReport: Codable, Equatable, Sendable {
    var start: Date; var end: Date; var lost: Int64
    var changes: [Change]; var unexplained: Int64; var tools: [String]
}
struct History: Codable, Equatable, Sendable { var version = 1; var baseline: Baseline?; var reports: [DropReport] = [] }
enum ScanReason { case first, drop, rise, daily }

enum Rules {
    static func scanReason(free: Int64, now: Date, baseline: Baseline?, lastScanStart: Date?) -> ScanReason?
    static func report(from old: Baseline, to new: Baseline, tools: Set<String>) -> DropReport?
    static func alert(free: Int64, armed: Bool) -> (notify: Bool, armed: Bool)
    static func trim(_ reports: [DropReport], now: Date) -> [DropReport]
}
```

- [ ] **Step 1:** Write failing tests, one per line. `b` is a baseline with 20 GB free at time `t`.

| Test | Expected |
|---|---|
| No baseline | `.first` |
| 18 GB free / 18.1 GB free, one hour later | `.drop` / `nil` |
| 22 GB free, one hour later | `.rise` |
| 20 GB free, 25 hours later | `.daily` |
| 19 GB free, 25 hours later (slow loss) | `nil` |
| 15 GB free, last scan started 9 / 10 minutes ago | `nil` / `.drop` |
| Last scan start is in the future (clock moved back) | cooldown ignored: `.drop` |
| Baseline 5 GB, rise to 17 gives new baseline, then 11 | `.rise`, then `.drop` |
| Report: lost 6.2; Claude +3.1, swap +2.0, npm +0.8 | unexplained 0.3; changes largest first |
| Report: lost 2; npm +3 | unexplained -1 |
| Report: a folder shrank 1, another grew 4, lost 3 | unexplained 0; both changes listed |
| Report: free space recovered below 2 GB lost during the scan | `nil` |
| Report: folder partial in either scan | change is marked partial |
| Report: folder present in only one scan | counted from or to zero |
| Alert at 9.9 GB armed / not armed | notify and disarm / nothing |
| Alert at 12 GB not armed / 15.1 GB not armed | stays disarmed / re-arms, no notification |
| Trim: 91-day-old report; 1,001 recent reports | removed; newest 1,000 kept |

- [ ] **Step 2:** Run `swift test --filter RulesTests`. Expected: fails to compile.
- [ ] **Step 3:** Implement. Swap is a `Change` named "Swap (low RAM)". Leave out changes smaller than 50 MB from the list, but still subtract them when computing `unexplained`.
- [ ] **Step 4:** Run the tests again. Expected: all pass.
- [ ] **Step 5:** Commit: "Add drop detection rules".

### Task 3: Measure folders, swap and running tools

**Interfaces:** Produces:

```swift
extension SystemInfo {
    static func swapBytes() -> Int64                       // vm.swapusage xsu_total: space on disk, not in use
    static func processPaths() -> [String]                 // proc_listallpids + proc_pidpath
    static func tools(in paths: [String]) -> Set<String>
}
struct KnownFolder: Sendable { let name: String; let path: String }
enum Scanner {
    static let known: [KnownFolder]
    static func measure(_ folder: KnownFolder) async -> FolderSize?       // nil if missing
    static func scanKnown() async -> [FolderSize]                         // 3 at a time
    static func fullScan(progress: @Sendable (Int, Int) -> Void) async throws -> [FolderSize]
}
```

- [ ] **Step 1:** Write failing tests:
  - `tools(in:)` maps `/Applications/Claude.app/Contents/MacOS/Claude` and `…/native-binary/claude` to "Claude"; `/Applications/ChatGPT.app/…/CodexCLI.app/Contents/MacOS/codex` to "Codex"; `/Applications/Visual Studio Code.app/…` to "VS Code".
  - It returns nothing for `…/CursorUIViewService.xpc/Contents/MacOS/CursorUIViewService` and `/Applications/CodeMeter.app/Contents/MacOS/CodeMeter`.
  - `measure` on a temporary folder with a 5 MB file returns 5 to 6 MB, not partial.
  - `measure` on a missing path returns `nil`; on a folder with an unreadable (mode 000) subfolder returns a partial size.
  - `measure` on a folder with a 1 GB sparse file (`truncate`) returns under 1 MB.
  - Cancelling the task running `measure` ends its `du` process within 2 seconds.
- [ ] **Step 2:** Run `swift test --filter "ScannerTests|SystemInfoTests"`. Expected: fails to compile.
- [ ] **Step 3:** Implement tool matching on a whole `.app` path component or the exact executable name:

| Tool | App | Executables |
|---|---|---|
| Claude | `Claude.app`, `claude.app` | `claude` |
| Codex | | `codex` |
| ChatGPT | `ChatGPT.app` | |
| Cursor | `Cursor.app` | |
| VS Code | `Visual Studio Code.app` | |
| Ollama | `Ollama.app` | `ollama` |
| Docker/Colima | `Docker.app` | `colima`, `limactl` |
| Xcode | `Xcode.app`, only when the executable is `Xcode` | `xcodebuild` |
| iOS Simulator | `Simulator.app` | `launchd_sim` |

  A Codex inside `ChatGPT.app` counts as both.
- [ ] **Step 4:** Implement `measure` with `/usr/sbin/taskpolicy -b /usr/bin/du -skx <path>`, passing arguments as an array, never through a shell. Discard error output. A non-zero exit with a size means partial; without a size, return 0 bytes and partial. Cancelling terminates the process, and `du` itself must be the process that ends.
- [ ] **Step 5:** Add the 17 known folders:

| Name | Path (`~` = home) |
|---|---|
| iOS simulators | `~/Library/Developer/CoreSimulator/Devices` |
| Xcode files | `~/Library/Developer/Xcode` |
| Claude app and VM | `~/Library/Application Support/Claude` |
| Claude Code | `~/.claude` |
| Codex | `~/.codex` |
| Ollama models | `~/.ollama` |
| Colima (Docker) | `~/.colima` |
| npm cache | `~/.npm` |
| Gradle | `~/.gradle` |
| Android | `~/.android` |
| Tool caches | `~/.cache` |
| App caches | `~/Library/Caches` |
| Cursor | `~/.cursor` |
| VS Code | `~/Library/Application Support/Code` |
| VS Code extensions | `~/.vscode` |
| Temporary files | `/private/tmp` |
| System temporary files | `/private/var/folders` |
- [ ] **Step 6:** Implement `fullScan`: measure each direct child of home, `~/Library` and `/Library` (skipping `~/Library` itself in the home pass), 3 at a time. Name results by path. Return the 30 largest. Results stay in memory.
- [ ] **Step 7:** Run the tests. Expected: all pass.
- [ ] **Step 8:** Commit: "Add folder and tool measurement".

### Task 4: Save history

**Interfaces:** Produces:

```swift
struct Store: Sendable {
    let url: URL     // default: ~/Library/Application Support/DiskWatch/history.json
    func load() -> (history: History, wasDamaged: Bool)
    func save(_ history: History) throws
}
```

- [ ] **Step 1:** Write failing tests in a temporary folder: a saved history loads back equal; a missing file gives an empty history, not damaged; invalid JSON gives an empty history, damaged, and the original bytes remain in a `history-damaged-<timestamp>.json` beside it; an unknown version is treated the same way; a save into a read-only folder throws and leaves the old file unchanged; 1,000 reports with 18 changes each save under 5 MB.
- [ ] **Step 2:** Run `swift test --filter StoreTests`. Expected: fails to compile.
- [ ] **Step 3:** Implement with `JSONEncoder` and `Data.write(options: .atomic)`. Create the folder on save.
- [ ] **Step 4:** Run the tests. Expected: all pass.
- [ ] **Step 5:** Commit: "Save drop history".

### Task 5: Connect the watcher

**Interfaces:** Produces:

```swift
@MainActor @Observable final class Watcher {
    init(store: Store, readFree: @escaping () throws -> Int64, readSwap: @escaping () -> Int64,
         readTools: @escaping () -> Set<String>, scan: @escaping @Sendable () async -> [FolderSize],
         notify: @escaping (Int64) -> Void, now: @escaping () -> Date)
    private(set) var free: Int64?
    private(set) var history: History
    private(set) var isScanning: Bool
    private(set) var notice: String?      // damaged history or failed save
    func start()                          // ticks now, then every 60 s with 10 s tolerance
    func tick() async
}
```

- [ ] **Step 1:** Write failing tests with fake readings:
  - First tick saves a baseline and creates no report.
  - 20 GB then 14 GB creates one report, and the next baseline has 14 GB free.
  - A tool seen only between the two scans is listed in the report; the list then resets.
  - A second `tick()` during a slow scan does not start another scan.
  - A failed save sets `notice` and keeps the report in memory.
  - Low space notifies once over three ticks at 9 GB.
  - A failed free-space reading leaves the last value and does not scan.
- [ ] **Step 2:** Run `swift test --filter WatcherTests`. Expected: fails to compile.
- [ ] **Step 3:** Implement. Read free space and swap again after the scan ends for the new baseline. Ask for notification permission at the first low-space alert, not at launch.
- [ ] **Step 4:** Run the tests. Expected: all pass.
- [ ] **Step 5:** Commit: "Watch free space and report drops".

### Task 6: The panel

**Interfaces:** Consumes `Watcher` and `Scanner.fullScan`. Produces `PanelView`.

- [ ] **Step 1:** Build the panel in the spec's order: free space, latest drop, biggest known folders (top 5), past drops, full scan, open at login, Quit. Exact copy:
  - `6.2 GB lost since 2:00 PM` (add the date when it is not today)
  - `Unexplained`, or `Other space freed` when negative
  - `Running: Claude, Codex, VS Code`, with the note `Running at the time, not proof of cause`
  - Partial sizes end in `(partial)`; the folder list is titled `Biggest known folders (estimates)`
  - Before the first drop: `No drops recorded yet`
  - During a scan: `Measuring folders…`; damaged history: `Past history was damaged and has been set aside`
- [ ] **Step 2:** Full scan shows `12 of 90` style progress and a Cancel button, then full paths with sizes.
- [ ] **Step 3:** "Open at login" uses `SMAppService.mainApp`, shows its real state, and shows the error text if it fails.
- [ ] **Step 4:** Accessibility: every control has a text label, meaning never depends on colour alone, and everything works by keyboard.
- [ ] **Step 5:** Verify by hand in the built app: light and dark mode, keyboard only, full scan started and cancelled (no `du` left running), and Open at login turned on then off.
- [ ] **Step 6:** Commit: "Add drop report panel".

### Task 7: Prove it on the real Mac

- [ ] **Step 1:** Confirm at least 15 GB is free; otherwise stop and tell the user. Launch the app and wait for a baseline and the 10-minute cooldown.
- [ ] **Step 2:** Create `~/.cache/disk-watch-test/` with a real 3 GB file (`mkfile 3g`). Within about 3 minutes the panel must report the drop with "Tool caches" near +3 GB. Remove only that test folder.
- [ ] **Step 3:** With the panel closed and no scan running, record app size, `footprint`, and CPU time used over 10 minutes. Put the numbers in the README. Any miss of a limit is a failure to report, not to round away.
- [ ] **Step 4:** Confirm the app has no delete function: `grep -rnE "removeItem|trashItem|unlink|simctl|/bin/rm" Sources` prints nothing.
- [ ] **Step 5:** Write the README: what it does, building, copying to another Mac (System Settings > Privacy & Security > Open Anyway), and what "Unexplained" means.
- [ ] **Step 6:** Run the full `swift test`, then the `review-gate` skill. Commit: "Document building and measured limits".
