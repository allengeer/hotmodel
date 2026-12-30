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

## Implementation notes
- Chunk hashes live alongside staged files so validated progress survives a volume disconnect. SwiftData stores the job, pinned release and destination identity. The resume tests exercise the two-stage design with interrupted transfers.
- A managed update is limited to a descendant revision in the same repository with changed weights. Unknown external provenance stays read-only. This can miss releases published under new repository names.
- Local builds use ad hoc app signing and an unsigned installer until LSO identities are confirmed. They do not establish release readiness.
- pkgbuild generated a component without BundleIsRelocatable on this host. The script now sets the key whether or not it exists. Verify the expanded installer destination.
- The owner supplied the registered bundle ID codes.lonestar.hotmodel. The Apple Developer portal confirmed the ID and LSO team Z4XV8FPRJF. Derived widget, test, shared group and installer IDs now follow that namespace. Release builds disable injected debugging entitlements and verify the signed group from XML.
- Owner requested automatic launch at installation completion. Scripts/package.sh embeds a postinstall script that opens the installed app in the active desktop session on the startup volume. Verify script permissions and simulate user selection and failure paths before a signed clean install.
- Owner requested a logo, one-page brand guide and existing-model preview in setup. Brand/ contains the guide and logo variants. The app embeds Brand/HotModel.png for setup. Setup enumerates local providers and scans the selected folder separately before offering a starter. Added inventory fixtures for independent weights, split files and nested models.
- Owner requested branded lists, grouped components, size, last use, frequency, filters and sorting. Existing Library and Setup share a list. Activity records use an optional field for backward compatibility. Count distinct observed days in the last 30 days, never estimate inference counts. Verify layout at two widths and test grouping, missing values and sort direction.
- Owner authorized publishing 1.0, GitHub CI and in-app updates. Added App/AppUpdater.swift, Tests/AppUpdaterTests.swift and .github/workflows/macos.yml. CI builds isolated development packages. Publishing requires an explicit version tag and signed draft. The updater checks stable GitHub releases, validates the SHA-256 digest and LSO installer signature, and hands installation to macOS after approval.
- Owner requested About with a repository link and a Finder icon. Version 1.0.1 build 2 adds the window to both menu and preferences. App/AppIcon.icns contains ten sizes rendered from Brand/HotModel-Icon.svg. Test the repository URL and bundle icon, inspect rendered views and verify the signed installer.
