# Spec: HotModel (from intent.md 2026-12-29)
Status: accepted

## Source intent
[Accepted intent](intent.md) prioritizes reliable downloads, timely base-model updates and storage management.

## Requirements
1. Deliver an LSO-signed app and .pkg for Apple Silicon running macOS 14 or later.
2. On first launch, select a folder, measure sequential reads in MB/s, recommend a model with reasons, offer installation and enable the menu bar service at login.
3. Browse the full Hugging Face catalog. Filter by model type and estimated GPU compatibility. Show unknown compatibility explicitly. Cover GGUF, MLX and Safetensors.
4. Inventory Ollama, LM Studio and selected local folders. Offer updates only for verified newer releases of the same base model. Exclude fine-tunes and unrelated variants.
5. Check daily by default, allow interval changes and check overdue models on wake. Show last successful check, errors, Check Now and Update Now.
6. Default to manual updates. Offer automatic updates, keeping both versions by default. Require explicit opt-in for replacement.
7. Resume interrupted chunks after restart. Verify every file against a trusted checksum before activation. Preserve the working version on failure.
8. Check available space before and during downloads. Flag observed inactivity after 90 configurable days. Offer confirmed archive, restore and deletion.
9. Show model names, versions, update status and last refresh in a desktop widget.

## Non-goals
HotModel never runs inference, trains models or automatically removes forgotten models.

## Design
A SwiftUI menu bar app runs per user. The installer places the app and WidgetKit extension in Applications. Setup registers login launch. A scheduler queues checks and retries transient failures with backoff.

Provider adapters match publisher, base lineage, release order and compatible artifact variants. Ambiguous matches require review. A download manager stages files on the destination volume, verifies all shards and switches versions with rollback. Use provider-supported operations for external stores. Never overwrite shared blobs.

## Data and interfaces
Use Hugging Face metadata and HTTP range requests, the local Ollama API and LM Studio inventory interfaces. Store credentials in Keychain. Keep model IDs, revisions, paths, digests, usage evidence, preferences and chunk progress in a versioned local database. Share a read-only status snapshot with the widget. Restart affected downloads if remote content changes.

## Flagged concerns
- LSO signing: LSO must confirm team identity, app group and signing credentials before signed delivery, blocking release.
- Release identity: missing lineage or checksums prevent safe automatic updates for affected artifacts, non-blocking for catalog browsing.
- External stores: unavailable management operations require a visible manual handoff for affected models, non-blocking.
- Usage and GPU estimates: incomplete evidence must display as unknown. Never infer inactivity from installation age alone, non-blocking.
- Distribution and attribution: the owner still needs to confirm release audience and author credit, non-blocking for development.

## Verification strategy
Test base releases against fine-tunes and ambiguous metadata. Simulate network loss, relaunch, changed content, corrupt shards, full disks and disconnected volumes. Verify rollback, side-by-side installs, archive restoration and inactivity thresholds. On macOS 14 and a current Mac, test setup, login, sleep and wake, both integrations, widget refresh, signatures and clean installation.

The repository contains an MIT license and README. No additional applicable organization or project policies were identified.
