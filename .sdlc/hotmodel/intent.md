# Intent: HotModel
Author: Unconfirmed. Status: accepted.

## Problem
Mac users need to find newer releases of their local base models promptly, finish large downloads reliably and reclaim space occupied by unused models.

## Proposed outcome
HotModel checks for releases in the background at a configurable interval. Its menu bar shows available updates and offers Check Now and Update Now. A desktop widget shows installed models and version status.

Users can browse the full Hugging Face model catalog. Only newer releases of the same base model qualify as updates. Fine-tunes are excluded from update suggestions.

Setup asks users to choose a storage location, measures its read speed, recommends a first model suited to the Mac and then installs the background service.

Users can choose model types, filter for GPU compatibility and configure automatic updates. Downloads use resumable chunks and must pass checksum verification before installation. Users can replace a model or keep both versions. Automatic updates retain the previous version by default.

HotModel monitors free space and flags models after a configurable period of inactivity, initially 90 days. Users can archive or delete flagged models.

## Affected users and systems
HotModel manages models for other local inference apps. It supports Hugging Face, Ollama and LM Studio. The repository belongs to allengeer at https://github.com/allengeer/hotmodel.

## Constraints
HotModel does not run inference. Sign the app and installer with the LSO developer account. Provide a native macOS utility, a .pkg installer, first-run setup and launch at login. Initial targets are Apple Silicon, macOS 14 or later, GGUF, MLX and Safetensors. Distinguish catalog availability from the Mac’s ability to run a model.

## Open questions
- Who should be credited as author?
- Is the installer for personal use or public distribution?
