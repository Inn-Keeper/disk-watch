# Review checklist

Use this checklist before calling a change complete. `AGENTS.md` defines the required checks, changelog and commit rules; this file adds review depth on top.

## Pick the tier

Choose the highest applicable tier. Consider whether the rollout or any side effect could be hard to reverse.
At every tier, verify the observable result, recheck behavioral corrections, and report the evidence.

| Tier      | When                                                      | Additional checks                                                      |
| --------- | --------------------------------------------------------- | ---------------------------------------------------------------------- |
| Trivial   | Low-risk copy, styling, or docs                           | None                                                                   |
| Normal    | Features and bug fixes                                    | Independent review at low effort                                       |
| High risk | New user flows, or effects that are hard to reverse       | Independent review of affected callers, failure paths and safeguards   |

The diff, not judgement, forces High risk when it touches any of these:

- anything that deletes, moves, trashes or overwrites a file, or runs a tool that does (such as `simctl delete`)
- the saved history format in `Models.swift`, or loading and saving in `Store.swift`
- how child processes are started or ended in `Command.swift`
- a new permission, entitlement, network access, or anything that runs with administrator rights
- a new third-party package

Run real-user tests whenever the change introduces or materially alters a user flow.

## Triggered checks

Run each only when the diff matches its trigger. If a tool named in this file is unavailable, do the equivalent check manually and say so in the report.

- [ ] **Deletion**: check the change against "Deletion rules" in the design, line by line. Confirm nothing is deleted without a user action, nothing is preselected, every full path is shown, and a list that changed after review deletes nothing. Test only on files created for the test.
- [ ] **Lightweight**: for changes to the timer, scans, history or panel, measure app size (`du -sh`), idle memory (`footprint`) and idle CPU (`ps -o time=` ten minutes apart) against the limits in `AGENTS.md`.
- [ ] **Scan rules**: for changes to `Rules.swift` or `Watcher.swift`, cover the affected cases in tests: a drop after a cleanup, slow losses that add up, the cooldown, the clock moving back, and only one scan at a time.
- [ ] **History**: for a format change, raise the version and add a test that loads a file saved by the previous version. Today an unknown version is set aside, which loses past reports from view.
- [ ] **Processes**: for changes to `Command.swift` or `Scanner.swift`, confirm that cancelling, or quitting the app mid-scan, leaves no `du` running and that unreadable folders show as partial.
- [ ] **Finder**: showing an item must never launch it. Apps and other packages are selected, not opened.
- [ ] **Privacy**: confirm the history file still holds no file names or contents.
- [ ] **Accessibility**: run `a11y` on new or materially altered views. For smaller changes, check any affected keyboard interaction, focus visibility, label or contrast.

## Prove that it works

- [ ] Define the observable result and verify it the way someone uses the deliverable: in the built app, not only in tests.
- [ ] For changes to drop detection, repeat the real test: with at least 15 GB free, create a 3 GB file with `mkfile` in a new folder inside `~/.cache`, confirm the report names "Tool caches", then remove only that folder.
- [ ] Record the command or reproduction steps, the observed result, and any unverified paths. For a bug fix, show the failure on the old behavior and the pass with the fix when reproducible.
- [ ] Keep screenshots and other test output out of the repo.

## Run real-user tests

- [ ] Give a tester a goal and a starting point, such as "find out what used your disk today". Let them find their own path. Use the `real-user` agent.
- [ ] When acceptance criteria exist, verify each one with the `acceptance-tester` agent.
- [ ] Record whether the tester completed the goal, where they hesitated or got stuck, and which steps were blocked.

## Independent review

- [ ] Ask a person or agent who did not build the change to check correctness. Use `x-ray` in a subagent, at low effort for Normal and default effort for High risk. For High risk, trace affected callers and verify the failure or recovery path.
- [ ] Start the reviewer with the diff and stated intent. Give them access to requirements, callers and tests. Keep the builder's transcript and reasoning out of the initial handoff.
- [ ] When requirements are documented in `docs/`, also check the change against them for omissions and scope creep with `product-manager`.
- [ ] Record the verdict, findings, and coverage gaps. Verify every correction with a repeatable check.

## One-way versus two-way doors

An app release is a two-way door: reinstall the previous one. Its history file may not be: an older version sets aside a newer format. Deleting a user's files is a one-way door.

- [ ] Classify the release and its side effects separately. For a two-way door, identify how to reverse it.
- [ ] For anything hard to reverse, name the irreversible effect, define what must be prevented, and verify the safeguard holds during failures, retries, or concurrent changes where applicable. Treat an unproven required safeguard as blocking completion.

## Verify behavioral corrections

- [ ] For each behavioral finding corrected during review, run a repeatable check with an expected result. Prefer an automated regression test. For a manual check, record the steps and observed result.

## Report

Include the following evidence in the final report:

- files changed
- commands run and their observed results: `swift test` and `scripts/build-app.sh`
- any skipped checks
- any TODOs or manual follow-up needed

Add a dated `CHANGELOG.md` entry for the day's work.

For each direct push to main, end the body of the last commit with one line naming the tier and checks for the whole push, for example `Review: Normal; x-ray low, swift test`.

For a PR, record the tier, verification evidence and coverage gaps on the PR. Before squash-merging, confirm that CI passed for the revision being merged and blocking findings are resolved. If another push changes the diff, review the new changes and repeat that check.
