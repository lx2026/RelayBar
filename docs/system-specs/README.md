# RelayBar System Specs

Concise specifications for the behavior currently implemented: RelayBar, one macOS 14 app with the reader inside it, and the mobile app for iPhone and iPad. Installed and published builds are recorded in [Build and release](operations/build-and-release.md#release-and-installation-history).

## Modules

- [Application shell](modules/application-shell.md)
- [Tunnel management](modules/tunnel-management.md)
- [SSH command import](modules/ssh-command-import.md)
- [Process lifecycle](modules/process-lifecycle.md)
- [Browser launch](modules/browser-launch.md)
- [Reader and its remote files](modules/reader.md)
- [Markdown rendering](modules/markdown-preview.md)
- [SSH transport](modules/ssh-transport.md)
- [RelayBar for iPhone and iPad](modules/mobile-app.md)
- [Web services on iPhone and iPad](modules/mobile-web-services.md)

## Shared contracts

- [Composition and previews](shared/composition.md)
- [House style](shared/house-style.md)
- [Motion](shared/motion.md)
- [Data and state](shared/data-and-state.md)
- [Security boundaries](shared/security-boundaries.md)

## Operations

- [Build and release](operations/build-and-release.md)
- [Verification](operations/verification.md)

Update the relevant spec with behavior changes. Keep proposed behavior explicitly labeled; source code remains authoritative when a spec is stale.

The reader is RelayBar's one file window; the Remote Files window it replaced was removed in [Task 100](../task-specs/100-one-file-window.md).
