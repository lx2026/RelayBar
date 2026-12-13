# Task 125 — Adaptive workspace and Liquid Glass

Status: Complete. [Verification](../../verification/125-adaptive-mobile-workspace.md) records the iPad hardware checks and iPhone and Duo simulator coverage.

## Outcome

Keep the selected reader and website easy to reach when an iPhone Duo opens or folds, an iPhone rotates or an iPad window resizes. Make the controls legible without covering the reading surface.

## Delivery Boundary

This is mobile navigation and layout work. The Mac uses its existing windows and menus. VNC login and remote control behavior remain shared.

## Work

- Adapt the workspace to the current window, sharing selection and history across compact and expanded presentations.
- Use the active fold’s reserved region when positioning a split and keep the preferred divider position when the window changes.
- Use system glass for groups of related controls. Keep content legible with large text, Reduce Transparency and Reduce Motion.

## Acceptance

- Test compact navigation, fold geometry, temporarily constrained panes, divider limits and history restoration.
- Check the reader, location controls, VNC form and split interactions on applicable iPhone, iPad and Duo layouts. Record which transitions ran on a device or simulator and which only ran in tests.
- Record runtime storage changes and preserve existing simulators.
