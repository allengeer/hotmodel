# Verification checklist

Use a clean account with a disposable library on Apple Silicon running macOS 14 and the current macOS. Record OS build, hardware, commit and result for each run.

## Automated checks

```sh
xcodegen generate
xcodebuild -project HotModel.xcodeproj -scheme HotModel -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData test
```

Tests use fixtures and temporary storage. Review test failures and any skipped cases in the result bundle before release.

## Installation and lifecycle

1. Verify the package with pkgutil --check-signature and the embedded app and widget with codesign --verify --strict --deep. Confirm LSO team, timestamp, entitlements and matching group. Check Gatekeeper assessment after notarization.
2. Install into Applications. Confirm automatic launch as the console user and a single setup window. Repeat with no desktop session and confirm the package succeeds without launching. Select a writable test folder. Verify the benchmark removes its temporary file. Decline the starter, then test accepting it in a fresh account. Verify login registration, logout/login with no setup window, menu actions and a widget refresh.
3. Change interval and sleep through a scheduled check. Wake and confirm one overdue check. Disconnect the network and confirm errors preserve the last successful timestamp. Confirm no inference endpoint or training command is invoked.
4. Start Ollama and LM Studio separately. Compare inventory with each provider and verify no external file is changed. Inspect GGUF, MLX and Safetensors variants, task filters and unavailable credentials.
5. Interrupt a transfer, quit and reopen. Confirm range requests resume. Disconnect a disposable external volume and reconnect it. Test capacity loss, corrupt payload and malformed responses. Verify the old revision remains usable after failure. Test replacement on a filesystem lacking atomic swap and confirm a safe failure.
6. Compare keep-both and replacement, manual and automatic. Confirm a fine-tune and an unrelated variant cannot trigger an update. Compare the widget to the app. Age a usage fixture beyond the threshold, check the warning, mark it used, archive and restore. Confirm moving to Trash requires approval and does not touch unrelated files.

## Rollback

Quit HotModel and disable its login item. Restore the previous signed app from a trusted package. Preserve library and database backups together. A committed replacement removes the previous copy, so choose keep-both or back up the old folder before replacement. An interrupted swap is reconciled on launch. Never remove partial storage during an active transfer.
