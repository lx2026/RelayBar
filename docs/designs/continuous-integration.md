# How RelayBar should use continuous integration

Maintainer guide and rollout proposal · 15 December 2026

**Prefer the release compiler and report the one actually used.** RelayBar 2.0.1 shipped with Xcode 27.3 (27C47) and Swift 6.4.4. The workflow checks both versions, gives each test suite its own step and limits execution time. [The rollout plan](#a-practical-rollout) covers the remaining decisions about merge requirements and reliability.

## Start with one change

Imagine you change the **Connect** button so Screen saves a password only after it sees the first desktop image. It works on your Mac. A teammate might use a different Swift compiler, and a failed connection might still overwrite a saved password. We want to find out before anyone downloads the app.

Continuous integration (CI) is the habit of combining small changes frequently and checking the combined code automatically. Here is one trip through GitHub Actions.

1. **Commit and push.** A commit is a snapshot of the project. Its ID identifies the exact revision. Pushing sends commits to GitHub. In this repository a feature-branch push alone has no CI run until there is a pull request.
2. **Open a pull request (PR).** The PR proposes combining your branch with `main`. GitHub normally tests a temporary merge of those two revisions. Pushing another commit to the PR starts another run. [What GitHub checks out](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#pull_request)
3. **Run the recipe.** A workflow is a file listing when to start and what to do. A run is one execution. A job is a group of steps on a machine called a runner. One step might compile the app and another might run tests. Each test describes an expected outcome, such as preserving the previous password on failure. [GitHub Actions basics](https://docs.github.com/en/actions/get-started/understand-github-actions)
4. **Read the result.** Green means the checks that ran passed. Skipped tests still need evidence. Red means a step failed. If compilation stopped, the password test may never have run. Pending means there is no answer yet. Check the latest commit on the PR before acting on a result.
5. **Merge and check again.** Merging puts the change on `main`. Another run checks the shared branch. A failure there can affect every PR opened afterwards. Repair it before stacking more changes on top.

A release is a separate decision. A green CI check does not sign, notarize, install or publish RelayBar. It cannot tell you whether a particular Mac accepts your account or your EC2 desktop opens correctly.

## What RelayBar runs today

The [workflow](../../.github/workflows/ci.yml) starts on a pull request, a push to `main` or a manual request. One read-only `test` job runs on GitHub’s `xcode-27` Mac image. A newer run supersedes older runs for the same PR or ref. Stages share build products.

| Step | Question | Reproduce from the repository root |
| --- | --- | --- |
| Verify Xcode | Which verified compiler did this image provide? | `bash scripts/select-ci-xcode.sh --hosted` |
| Compile | Does the Mac app and its test code build with warnings as errors? | `xcrun swift build --package-path Apps/RelayBar --build-tests -Xswiftc -warnings-as-errors` |
| Scripts | Do CI, packaging, feed and parity checks work? | `./scripts/test.sh --stage scripts` |
| SSH | Can the transport pass its serialized loopback checks? | `./scripts/test.sh --stage transport` |
| Shared packages | Do the libraries used by both apps pass? | `./scripts/test.sh --stage shared` |
| Mac and reader | Do the status bar, file browser and desktop viewers work together? | `./scripts/test.sh --stage relaybar` |
| Mobile packages | Do the mobile libraries pass when tested one at a time on macOS? | `./scripts/test.sh --stage mobile-package` |
| WebKit | Are the preview and network boundaries intact? | `./scripts/test.sh --stage webkit` |
| Release | Can Xcode build the unsigned Mac target? | Use the `release` command in [ci.py](../../scripts/ci.py). |

The summary runs even after a failure. It records the PR head and tested revision, stage durations, available pass and skip counts, and the command to reproduce a failing stage. The [crash reporter](../../scripts/show-crash-reports.py) checks for process crashes on failure.

Mobile package tests here run on the Mac. Device UI, live SSH and the installed interface have their own checks. The [verification guide](../system-specs/operations/verification.md) lists those boundaries.

## How we resolve the Swift 6.2 failures

**Why Swift 6.2 mattered.** At the time of PR 44 the [build requirements](https://github.com/lx2026/RelayBar/blob/v2.0.1/docs/system-specs/operations/build-and-release.md#requirements) allowed any compiler from Swift 6.2 onward. GitHub chose 6.2 and our Mac used 6.4.4. The [mobile package](../../Apps/RelayBarMobile/Package.swift) declares a minimum Swift tools version. That declaration allows newer compilers.

### Already changed in PR 44

The [feed](https://github.com/lx2026/RelayBar/actions/runs/49225384488/job/151436423512), [website](https://github.com/lx2026/RelayBar/actions/runs/49225513317/job/151436850403) and [verification](https://github.com/lx2026/RelayBar/actions/runs/49226030901/job/151438551728) runs on `main` all selected Xcode 26.0.1 with Swift 6.2. They stopped at the same four Keep Awake test calls. Two later PR runs exposed separate compiler errors in Screen. Here is what we changed.

| Where the compiler stopped | Fix in the branch | What stays the same |
| --- | --- | --- |
| [Keep Awake tests](https://github.com/lx2026/RelayBar/blob/9ef58769711fbd797c93284dcb1029dd7a7bfe24/Apps/RelayBar/Tests/RelayBarTests/KeepAwakeTests.swift#L169). Swift 6.2 could not verify how four asynchronous assertions accessed state. | [728e57ae](https://github.com/lx2026/RelayBar/commit/728e57ae3e350d94440e3d8ce86e4ae4a79343a7) uses `let expired = await waitUntil(seconds: 2) { session.mode == .normal }`, then checks `XCTAssertTrue(expired, …)`. The other three calls use the same pattern. | The test still waits for each original condition. The production timer and power settings are untouched. |
| [Screen login picker](https://github.com/lx2026/RelayBar/actions/runs/49594382444/job/152720251139). Swift rejected a direct function reference where the picker expected a concurrency-safe callback. | [0100a5ab](https://github.com/lx2026/RelayBar/commit/0100a5abc275efa7a98beaf57822917373a2e640) changes `set: chooseLogin` to `set: { chooseLogin($0) }`. Swift can infer the closure’s isolation from the binding. | The same handler receives the selected login method. |
| [Desktop preferences](https://github.com/lx2026/RelayBar/actions/runs/49597349691/job/152730823633). Two values were named `logins`. Swift 6.2 tried to index the password store as a dictionary. | [912c9631](https://github.com/lx2026/RelayBar/commit/912c9631548a43a681c5e828dbce7e4494eca78c) writes the choice to `macUserByRoute[current.id]` and passes `loginStore` to the Keychain integration. | The existing preferences key and saved credentials stay in place. |

These commits change app and test code. The CI workflow and selector are unchanged in PR 44. Warnings still fail the build. The two red PR runs were at different commits. The second passed the earlier picker compilation and reached the next file. Retrying either old commit would leave its source error in place.

### Which Xcode runs the suite

[The failed setup on main](https://github.com/lx2026/RelayBar/actions/runs/49625950339/job/152833654222) showed why the runner label alone is insufficient. [The image GitHub assigned](https://github.com/actions/runner-images/blob/xcode-27-arm64/20261123.0387/images/macos/xcode-27-arm64-Readme.md) defaulted to 27.1 and had 27.2 installed. Xcode 27.3 was in the image build configuration but absent from the deployed image.

The [selector](../../scripts/select-ci-xcode.sh) prefers Xcode 27.3 (27C47) and Swift 6.4.4. Only the hosted job can also use Xcode 27.2 (27B52) and Swift 6.4.2. Both paths run the same tests and unsigned build. The setup summary names the selected pair. If neither matches, setup fails before compilation. Local release verification remains strict. Run `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer bash scripts/select-ci-xcode.sh` to check the release toolchain.

When changing the release compiler, update the selector and its [tests](../../scripts/tests/test_ci.py), confirm the exact build is on a hosted runner and run the full workflow. Update the [build guide](../system-specs/operations/build-and-release.md#requirements) in the same change. The deployment target remains macOS 14.

## When a run takes too long

The [first attempt at 912c9631](https://github.com/lx2026/RelayBar/actions/runs/49600434164/job/152741923385) ended before GitHub assigned a Mac. The [retry](https://github.com/lx2026/RelayBar/actions/runs/49600434164/job/152755535879) acquired one and linked the Mac test bundle. The next 77 minutes produced no test output. On cancellation, GitHub terminated an orphaned XCTest process. The log cannot identify the test that stalled.

**Queued.** Open the job details. If setup has never started, report the queue time and the job link after ten minutes. Check GitHub’s capacity notice. If GitHub cancels for lack of capacity, retry once at the same revision and keep both links. A queue delay tells us nothing about source compatibility.

**Running.** Open the named stage. The job has a 35-minute execution limit. After 14 minutes in a test stage, [ci.py](../../scripts/ci.py) samples XCTest for active test names and stops the processes in that stage’s private session. SwiftPM can put XCTest in a separate process group, so stopping the launcher alone can leave tests running. Actions provides a [15-minute step limit](https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax#jobsjob_idstepssteptimeout-minutes) as a backup. The queue is outside these limits. Use the last reported test or sampled symbols as leads. A named test may be waiting on another process.

**Interrupted.** A stage with a start marker and no exit status was interrupted. Later stages that never started have no result. Run the failing step using the command in the summary. Keep the first error and skipped coverage visible in the release record.

### How to recognize a flaky test

[A hosted mobile run](https://github.com/lx2026/RelayBar/actions/runs/49634210947/job/152863575688) logged all 201 Swift Testing starts within half a second. The comment reader shares the main actor with other tests and falls back to rendered content after 400 ms. Running the mobile tests one at a time keeps unrelated WebKit and UI work out of that interval. The app keeps its normal deadline and the compiler still builds in parallel.

The same run reported four failures in one SSH desktop test. Pausing for 5.25 seconds after the handshake reproduced all four. The fixture closed the socket five seconds after acceptance, even while the desktop was meant to be idle. Each expected packet now gets a five-second deadline. A short packet stops the test at that read. The test still checks two successive channels on the same SSH session.

[The first hosted run of the new selector](https://github.com/lx2026/RelayBar/actions/runs/49629271526/job/152845564444) compiled with Swift 6.4.2 and found a PDF margin of 18.99999999999998 points. The allowed range started at 19. [The test](../../Apps/RelayBar/Tests/ReaderKitTests/PDFViewerTests.swift) now accounts for a single floating-point rounding step at the window’s scale, both while waiting for layout and when checking it. A regression case verifies that 18.999 points still fails. Running the same assertion again on a different screen could have hidden the cause.

A **flaky test** can pass and fail on unchanged code under comparable conditions. [PR 40](https://github.com/lx2026/RelayBar/pull/40) documents a filename query that took 71 ms in one run and 110 ms in another against a 100 ms budget. Both runs could find the right file. Today [the test](../../Apps/RelayBarMobile/Tests/MobileCoreTests/FileSearchPerformanceTests.swift) always checks results and reserves the performance budget for an explicit benchmark run. [PR 43](https://github.com/lx2026/RelayBar/pull/43) describes a different timing issue. Wait for the PDF page to exist before inspecting the picture.

## What to do when a check fails

Open **PR → Checks → test → Details**. Expand the first failed step. Search for the first source location with `error:`, a failing test name, or a crash signal. Record the run link, commit, selected Xcode, first useful line and which later jobs never ran.

| First useful evidence | Next action | Merge? |
| --- | --- | --- |
| Same compile error across runs | Reproduce on the recorded compiler. Fix the source or correct an unsupported runner selection. | Wait for a passing build. |
| A test expected the old password and found the replacement | Treat the reported behavior as a possible product defect. Add a focused regression test and fix the cause. | Block until the behavior is verified. |
| An occasional timeout waiting for a window, player or socket | Keep the original failure. Run the named test repeatedly, then alongside its neighbors. Check readiness, leaked state and port ownership. | A green retry alone is insufficient. |
| Runner unavailable or dependency download failed before tests | Check whether the upstream service recovered. Rerun the failed job once at the same revision and retain both links. | Wait for actual test results. |
| Skipped, cancelled or superseded | Identify the missing coverage. Check whether a newer run covers this exact revision. | Require evidence for the change being merged. |

To check the affected targets locally, run these commands from the repository root. Use the same Xcode path as CI when it is installed. Otherwise the output describes only your current compiler.

```sh
# On a Mac with that Xcode installed, select it for this shell only.
# export DEVELOPER_DIR=/Applications/Xcode_27.3.app/Contents/Developer
xcodebuild -version
xcrun swift --version
xcrun swift build --package-path Apps/RelayBar --build-tests -Xswiftc -warnings-as-errors
xcrun swift test --package-path Apps/RelayBar -Xswiftc -warnings-as-errors --filter 'KeepAwakeTests|ServerViewerTests|ScreenWindowTests'
```

Run `./scripts/test.sh` for the entire local suite. The original focused shortcuts also run the script tests. `./scripts/test.sh parity` checks the shared behavior ledger.

## How we should use CI

**Make each result readable.** Include pass and skip counts and show which stages never ran. Keep credentials, live hosts, user paths and desktop images out of logs and artifacts.

**Keep the default checks small enough to run often.** Continue testing correctness on every code PR. Keep port-binding tests serialized. Give each test its own temporary files, preferences and cleanup. Prefer a fake clock for timer logic and a bounded wait for a real UI condition. Test the failure case as well as success. Run performance budgets separately with `RELAYBAR_BENCH=1` on a known machine. Record the machine and repeat measurements before calling a slowdown a regression.

**Separate release evidence from merge evidence.** A change to Screen needs login success, refusal, cancellation and no-secret-on-failure coverage. A stable release also needs the [Mac release checks](../system-specs/operations/build-and-release.md#stable-github-release), including a prior-version upgrade. Keep signing keys, SSH credentials and publishing rights off PR runners. For release-channel edits, check that links, versions and checksums agree. A docs-only shortcut should come later, once it can identify every build input and still report an explicit check result.

## A practical rollout

1. **Check the rollout.** Use the [latest main run](https://github.com/lx2026/RelayBar/actions/workflows/ci.yml?query=branch%3Amain). Verify its compiler banner, step results and duration against the local run. Test the deployed image layout, mismatched compilers and a stalled process with `python3 -m unittest discover -s scripts/tests -p test_ci.py`.
2. **Next ten code PRs.** Keep a short log of first-attempt failures with links, cause, owner and disposition. Count pass-after-retry on unchanged code separately from passes after a fix. Measure median and slowest time to useful feedback. Split independent jobs only if their time savings justify repeated setup and Mac runner cost.
3. **Adopt a merge rule.** Once the team can explain every failure in the trial and the check consistently runs, require the named correctness check on the current PR revision. Resolve review findings before merging. A missing check needs investigation. GitHub can [enforce required checks](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-protected-branches/about-protected-branches#require-status-checks) after the repository owner approves the rule.
4. **Maintain it.** If a test is genuinely intermittent, the change author owns the diagnosis until someone accepts it. Quarantine only the smallest affected test with a linked issue, owner, expiry and alternate evidence. Keep running it visibly. Never quarantine a credential, data-loss or release integrity failure just to get a green badge.

A good outcome is that a contributor can explain what passed and what remains untested, and a maintainer can reproduce a failure without asking for another blind rerun.
