# Plan: HotModel (from spec.md 2026-12-29)
Status: accepted

## Files that change
Brace lists denote individual files. Generated projects and build outputs stay untracked.
- .gitignore, README.md, project.yml, .sdlc/hotmodel/{plan,review-findings}.md
- App/{Info.plist,HotModel.entitlements}, App/{HotModelApp,Setup,Menu,Library,Preferences,Coordinator}.swift
- Core/{Store,Models,Credentials,Hardware,Catalog,Inventory,Updates,Downloads,Storage,Scheduler,Snapshot}.swift
- Widget/{Info.plist,Widget.entitlements,HotModelWidget.swift}
- Tests/{StoreTests,CatalogTests,DownloadTests,StorageTests,SchedulerTests,SnapshotTests}.swift
- Scripts/{build,package}.sh, Docs/Verification.md

## Order of work
1. Generate macOS 14 app, widget and XCTest targets with installed XcodeGen. Use SwiftData for versioned inventory and checkpoints, Keychain for tokens and an app group for status snapshots.
2. Measure sequential reads with an uncached temporary file. Assess Metal, memory and disk headroom. Scan selected folders, Ollama and LM Studio. Add paginated Hugging Face search, type and GPU filters and evidence-based base-release matching. Send ambiguous matches to review.
3. Stage on the destination volume. Use URLSession ranges pinned to revisions. Resume validated chunks, retry transient errors, check capacity throughout and verify every file against a trusted checksum with CryptoKit before activation. Journal replacements and recover on launch. Support parallel versions.
4. Track usage evidence, flag inactivity after 90 configurable days and require confirmation for archive, restore or deletion. Restrict destructive operations to managed files. Hand off unsupported external actions.
5. Connect SwiftUI setup, recommendation and install, ServiceManagement login, menu, library, preferences and WidgetKit. Persist interval and automatic update settings. Run eligible automatic updates. Schedule daily by default and overdue wake checks with manual controls, errors and last success. Default to manual and keep-both. Require separate replacement consent.
6. Build locally. Package with pkgbuild and productbuild. Verify LSO app, widget, group and installer identities before signed release. Document clean installation and rollback.

## Risks
Missing metadata blocks automatic updates. Unknown usage or GPU support stays unknown. Disconnected volumes pause work. Recover the previous version before retrying failed activation. No legacy database exists. LSO credentials and release audience remain unconfirmed.

## Proof
XCTest covers missing and mismatched digests, manual defaults, interval changes, automatic keep-both and replacement consent, GGUF, MLX and Safetensors fixtures, blocked unknown lineage and incompatible variants, database reopen, matching and fine-tune rejection, pagination, GPU estimates, range retries, restart, changed content, corrupt shards, capacity loss, disconnects, rollback, parallel installs, inactivity, archive recovery, wake scheduling and widget snapshots.
On macOS 14 and current Apple Silicon, check setup, benchmarking, first install, both integrations, preferences, menu actions, login, wake, widget refresh, package signatures and clean installation. Inspect dependencies and actions for inference, training and automatic forgotten-model deletion. Record unavailable checks separately.
