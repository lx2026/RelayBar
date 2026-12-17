# Repository instructions

## Privacy comes first

- Never publish private information, even to a private repository. Before any push, PR or upload, verify the destination and visibility. Check every outgoing commit, author, message and diff, plus PR text, screenshots, metadata and release artifacts. Run a secret scan.
- If in doubt, hold publication. Keep private records local, remove private data from the entire outgoing history and recheck before sharing.

## Sources of truth

- Active delivery work lives in `docs/task-specs/`.
- Implemented behavior is documented in `docs/system-specs/`.
- Task specs describe proposed work and must not be presented as current behavior.
- Source code remains authoritative when implemented behavior and a system spec disagree; update the affected system spec as part of the change.

## Task-spec writing

- Keep task specs concise and non-redundant.
- Use `Outcome` for the result, `Delivery Boundary` for scope, `Work` for required changes, and `Acceptance` for observable completion checks.
- Put active task specs directly in `docs/task-specs/` and move accepted specs to `docs/task-specs/archive/`.
- Number tasks with three digits (`001`, `002`, and so on).
- Omit empty, speculative, or repetitive sections.

## Task-spec completion

Before marking a task `Complete`:

1. verify every acceptance criterion against current evidence;
2. update the relevant files under `docs/system-specs/` to describe the implemented behavior;
3. run the checks relevant to the change and `git diff --check`;
4. for a change to RelayBar, install it and test the installed app as described under Local install;
5. record any required manual, visual, security, or live-SSH evidence;
6. move the accepted spec to `docs/task-specs/archive/`.

Do not commit or push merely because a task is complete; follow the Git workflow below.

## Local install

The repository holds one Mac app, RelayBar, with the reader inside it, and the mobile app for iPhone and iPad. The owner uses and tests every change in the installed app. A change to RelayBar is not done while it exists only in a build folder.

- Raise the build number above every installed and every published build. Build the release bundle, then notarize and staple it with the maintainer's profile (`docs/system-specs/operations/build-and-release.md`).
- Back up the installed bundle under `.build/app-backups/`, quit RelayBar normally, install it into `/Applications`, and relaunch it in the background. Do not force-quit it without the owner's word.
- Test the installed app itself: signature, stapled ticket and Gatekeeper, the reader's remote files through the broker, and the behaviour the change touched. For remote files, run `/Applications/RelayBar.app/Contents/MacOS/RelayBar --check-remote-files <ssh-host> <remote-folder>`; it needs no click and leaves the running app alone. Record the result in the task's verification record and the installation in `build-and-release.md`.
- Check the installed interface with `/Applications/RelayBar.app/Contents/MacOS/RelayBar --check-interface --pictures .build/interface-check/<build>`. It drives a copy of the installed app on screen, on its own data, and starts only after five minutes without keyboard or pointer use; never pass `--now` while the owner may be at the Mac. A build is done only when it exits 0 with no row failed; name each `skipped` row as unproven. Put its output in the task's verification record; the pictures stay under `.build/`.
- Do all of this without asking for approval, then say what is installed and what is left for the owner to look at.

A local install publishes nothing and is not a deployment.

## Git workflow

- Do implementation work on a feature branch, not directly on `main`.
- Create or switch to a feature branch before editing. Codex-created branches use the `codex/` prefix unless the user requests another name.
- Do not open pull requests unless the user explicitly requests one.
- Commit and push the current feature branch at each verified milestone and before handoff, after the privacy check. Respect any request to keep work local.
- If the current branch is protected or cannot be pushed, stop and report the blocker.
- Before editing, fetch remotes. If the current branch has an upstream, verify that it is synchronized; if it is new, record its base and any divergence from that base's remote.
- After a pull request is merged, switch to `main` and update it with `git pull --ff-only`.
- Never commit directly to or force-push `main`.
- Never add agent self-attribution to commits, pull requests, or code comments. No `Co-Authored-By` trailers naming an agent, no "Generated with" or "Created by" lines, and no tool or model names in commit messages or PR bodies.

## Jobs and CI

- Keep making progress when a job stalls. Check its owner, revision, current step, start time and last output. Distinguish a runner queue from an active job and from a stale process before reporting the cause.
- Give long-running work a time limit and a cleanup path. At a stall, preserve the evidence, stop only confirmed obsolete work you started, verify it exited and diagnose the cause before retrying. Avoid duplicate jobs and keep user sessions intact.
- Continue independent work and run equivalent checks on the same revision when possible. If a job stays queued or shows no progress for ten minutes, report its last confirmed step, elapsed time and next action without waiting for the owner to ask. Report failures and blockers as soon as they are known.
- Follow started jobs through completion or verified cleanup. When a hosted check is all that remains, keep its PR watch active and act on each update. Report local and hosted results separately and honor the owner's merge and release conditions.

## Deployment approval

- During development, only increment build numbers as needed. Change release versions only when explicitly asked.
- For macOS releases, first read `docs/system-specs/operations/build-and-release.md`.
  It contains the maintainer's working notarization profile and the signing,
  Sparkle, GitHub Pages, and Homebrew publication sequence. The personal
  `macos-release` skill provides the reusable local signing workflow.
- Do not deploy or publish changes until the user explicitly approves the specific deployment.
- Approval to design, implement, test, commit, or push is not deployment approval.
- Deployment includes publishing a GitHub release, uploading distributable artifacts, notarizing for distribution, changing production hosting, or running any release/deployment command against an external service.
- Notarizing a build for the owner's own Mac under Local install is not a deployment and needs no further approval. For that invocation only, set the approval variable `notarize-release.sh` requires.

## UI review

- Discuss each UI change with Neon before finalizing the design.

## UX parity

`docs/system-specs/shared/ux-parity.md` lists each behaviour a person can notice in both RelayBar and the mobile app.

- An improvement to something a person can do in more than one app is delivered in every app that has that surface: RelayBar and the mobile app on iPhone and iPad. Deliver it in the same task, or write the follow-up task spec in the same change and name it in the row.
- Every task spec for a feature or a fix a person can notice says what the other app gets, or why it has no such surface.
- A row may rest at `Mobile only`, `RelayBar only` or `To fix` only while a task that closes it is active. `Different on purpose` needs its reason in the row.
- When a change alters a listed behaviour in any app, update its row in the same change, including what the other app still owes.
- Add a row for each new behaviour a person could notice in both apps.
- Prefer one definition in `Packages/AppComposition` over a copy per app. `./scripts/test.sh parity` reports the counts.
