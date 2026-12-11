# Task 117 — The mobile app gets what Task 109 brought to RelayBar

Status: Proposed

## Outcome

Where Task 109 gave RelayBar's file window something the mobile app also has a surface for, the mobile app on iPhone and iPad does the same.

## Delivery Boundary

Included: the `RelayBar only` rows of `docs/system-specs/shared/ux-parity.md` that name this task, and the Add Path… items its "Choosing a folder on a host" row names.

Excluded: saving copies of host files to the device, which mobile does not do on purpose; a size limit for streamed video.

## Work

1. **A link the reader will not open** shows a short notice saying so, in the words RelayBar uses.
2. **A video being downloaded** for local playback shows its percentage and bytes, and can be cancelled.
3. **A folder that fails to open** offers Remove from Recents when it came from the recents, and a way back to what was shown before, beside Retry.
4. **Go to** with the path of a file opens its folder with that file on show; a path that fails keeps what was typed and shows the reason.

## Acceptance

- Each item works on iPhone and iPad against the loopback SSH fixture, with a test for each.
- The four rows in `ux-parity.md` read `Same`, and `./scripts/test.sh parity` reports 0 rows to fix.
