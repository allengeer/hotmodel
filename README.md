# HotModel

A macOS 14+ menu bar utility for managing local models on Apple Silicon. Use HotModel to discover, compare, download and update models. You choose where to run them.

[☕ Buy me a coffee](https://buymeacoffee.com/allengeer)

## HotModel with and without GPU Pipeline

**HotModel works on its own.** If you use one app to run models, you can keep that setup. [GPU Pipeline](https://github.com/allengeer/gpupipeline) is an optional companion for apps that share a Mac and frequently switch between models.

| What happens | HotModel alone | HotModel with GPU Pipeline |
| --- | --- | --- |
| Find and download models | HotModel manages your library and download queue. | The same HotModel features and download queue are available. |
| Run a model | Open a compatible model in your preferred app. | Connected apps send requests to a shared queue. GPU Pipeline runs one request at a time using llama.cpp or MLX. |
| Switch between models | Each app decides when to load or unload a model. | GPU Pipeline keeps one model loaded and can group requests to reduce reloads, taking priority and wait time into account. |

For example, if three requests arrive for models A, B and A, GPU Pipeline may run both A requests together. That saves a reload, though the B request may wait longer.

### Use a HotModel download with GPU Pipeline

Expand the model in **Library** to find its path. In GPU Pipeline’s [configuration](https://github.com/allengeer/gpupipeline#readme), set `path` to the GGUF file for `llama.cpp` or the model directory for `mlx`. Install the matching runtime and connect your client to GPU Pipeline. Installing both apps alone won’t register models or route requests automatically.

## Install with Homebrew

Use the [shared Homebrew tap](https://github.com/allengeer/brews) on Apple Silicon with macOS 14 or later.

```sh
brew tap allengeer/brews https://github.com/allengeer/brews.git
brew trust --cask allengeer/brews/hotmodel
brew install --cask allengeer/brews/hotmodel
```

Skip the trust command if your Homebrew version doesn’t support it. If you already installed HotModel outside Homebrew, keep using the original installer. For a previous tap, see the [migration guide](https://github.com/allengeer/brews#moving-from-separate-taps).

### Manage the Homebrew installation

Use Homebrew to update the app and **Check Now** in HotModel to check for new model revisions. Removing the cask leaves your model library and preferences in place.

To upgrade, run

```sh
brew update
brew upgrade --cask allengeer/brews/hotmodel
```

To uninstall, run `brew uninstall --cask allengeer/brews/hotmodel`. Keep the [shared tap](https://github.com/allengeer/brews) if you use its other casks. [View the cask definition](https://github.com/allengeer/brews/blob/main/Casks/hotmodel.rb).

## Get started

Run the package in Installer. On the startup volume, HotModel opens automatically for the logged-in desktop user when installation finishes. If no desktop is active, open HotModel from Applications after login. The local build is ad hoc signed and the package is unsigned. Use a verified LSO release for distribution.

1. Choose a writable library folder. Setup times sequential reads of a temporary 64 MiB file and checks available disk space and Metal memory. Setup previews existing models in the chosen folder and lists detected Ollama and LM Studio models. Empty libraries can install Qwen2.5 0.5B. Check the model's license and terms on Hugging Face before installing.
2. Choose whether to start at login. macOS may require approval in System Settings under Login Items. The box in the menu bar opens HotModel. Quitting stops background checks.
3. Use Discover to search Hugging Face. Set filters before searching. Expand a repository to see supported downloads. GPU fit estimates weight size plus 35% overhead against a conservative memory budget. They cannot confirm runtime operators or context length.
4. Check Now refreshes inventory and checks managed releases. Update Now offers a separate copy or replacement. Preferences controls the interval, inactivity window and automatic behavior. Automatic downloads are off by default. Replacement requires separate consent.
5. Open **Hot Today** to review trending models. Select **Choose download** to inspect formats, sizes and hardware fit, then **Download** to queue a verified installation.
6. Add the HotModel widget from the macOS widget gallery. Small, medium and large widgets read a local status snapshot. The widget highlights today’s featured model and its trend or benchmark signal. The large size also shows library versions. Click the widget to open today’s picks when featured or the library otherwise. Registration and shared access depend on the signing environment.

## Reliability and scope

- Only changed weights on a verified descendant revision in the same repository and variant qualify. New repositories, ambiguous lineage, fine-tunes and incompatible variants require manual review. This intentionally misses some releases. External folders, LM Studio and Ollama provide inventory and usage hints. Manage their files in the source app.
- Downloads pin a commit, check free space, resume after interruptions and verify persisted bytes against upstream SHA-256 or Git blob IDs. These checks establish integrity relative to the provider, not publisher trust. Never execute untrusted model code.
- Keep the selected volume mounted. Partial transfers live under `.hotmodel-partials`. Removing a queued job can leave partial bytes there. Archive moves a managed directory to `.hotmodel-archive` on the same volume. It does not reclaim space. Moving a model to Trash requires confirmation.
- Last use comes from available Spotlight metadata, file access observations or Mark Used Today. Reads by other tools can affect estimates. Unknown use never triggers a forgotten warning.
- Inventory and settings stay on the Mac. Hugging Face receives Hub searches and managed Hub model requests. Choosing Civitai sends searches and download requests to Civitai. Displaying saved Civitai LoRAs in Library, comparison or stacks can also request version metadata and sample thumbnails from Civitai and its CDN. Local LoRAs use adjacent images first. Files named like `22800-2633358-name.safetensors` can request artwork by version number. HotModel checks both IDs before displaying the image. Disable this lookup in Preferences → Library. On macOS 26 or later with Apple Intelligence available, descriptions use the on-device model. Otherwise the library shows metadata. A read token is optional and stored in Keychain. The app queries local provider APIs on ports 11434 and 1234. No telemetry.

## Build

Install Xcode with a macOS SDK and XcodeGen. From the repository root run

```sh
Scripts/build.sh
Scripts/package.sh
```

The package script also builds the app. Outputs are `build/HotModel.app` and `build/HotModel.pkg`. Regenerate with `xcodegen generate` after adding sources.

For a signed build, set LSO_TEAM_ID, LSO_APPLICATION_IDENTITY and LSO_INSTALLER_IDENTITY to confirmed LSO values and run `Scripts/package.sh --release`. Install the corresponding Developer ID certificates and private keys in Keychain first. Confirm app group access for both targets. Verify and notarize before external distribution. See [verification](Docs/Verification.md).

MIT license. Model licenses are separate.

## Apple identifiers

The registered macOS app ID is `codes.lonestar.hotmodel` under Lone Star Observatories LLC (Z4XV8FPRJF). The widget uses `codes.lonestar.hotmodel.widget` and the Developer ID build shares `Z4XV8FPRJF.codes.lonestar.hotmodel`. The installer receipt is `codes.lonestar.hotmodel.pkg`. Earlier local builds used a different namespace. Settings, library records and Keychain entries are not automatically migrated.

## Reading the model list

Expand a model to see its path and weight files. Numbered shards and components under a pipeline manifest share a row. Standalone files remain separate. Size sums the detected weights for local groups and the install manifest for managed downloads. Totals exclude unavailable sizes.

Search the library with words in any order. The index includes names, paths, component files, variants, formats and cached Hub metadata. For example, `mlx image` finds entries matching both terms. Combine format, source and activity filters and sort by name, size, last use, frequency, rating, downloads or likes. The arrow reverses the order. Unknown measurements sort last. Frequency counts calendar days with evidence of activity over the last 30 days. Repeated observations on the same day count once. A loaded model, file access or Mark Used Today can count as activity. The app cannot recover a complete history from before installation.

## HotModel releases

[Latest signed installer](https://github.com/allengeer/hotmodel/releases/latest/download/HotModel.pkg) · [Release history](https://github.com/allengeer/hotmodel/releases)

HotModel checks GitHub for stable app updates at launch and daily while running. Choose **Check for App Updates** from the menu bar or Preferences to check manually. This is separate from model updates. Pause active model transfers before updating. After confirmation, HotModel checks the GitHub SHA-256 digest and LSO Developer ID Installer signature, extracts the app and verifies its identity, version and Gatekeeper assessment. Direct installs in a writable Applications folder on the startup volume exchange the app bundles and restart. Homebrew users should upgrade through Homebrew.

GitHub Actions runs XCTest and creates a development package on pull requests and pushes to main. CI artifacts are unsigned and never distributed as app updates. To publish a new version, update MARKETING_VERSION and CURRENT_PROJECT_VERSION, push the matching version tag, then run the following from the tagged checkout with the signing variables set and NOTARY_PROFILE naming your Apple notarytool Keychain profile. Stop on any error or if Apple does not return Accepted.

```sh
Scripts/package.sh --release
xcrun notarytool submit build/HotModel.pkg --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple build/HotModel.pkg
xcrun stapler validate build/HotModel.pkg
spctl --assess --type install --verbose=2 build/HotModel.pkg
tag="v$(plutil -extract CFBundleShortVersionString raw build/HotModel.app/Contents/Info.plist)"
(cd build && shasum -a 256 HotModel.pkg > HotModel.pkg.sha256)
gh release create "$tag" --verify-tag --draft --generate-notes build/HotModel.pkg build/HotModel.pkg.sha256
gh workflow run macos.yml --ref "$tag" -f publish=true
```

Always calculate the checksum after stapling. Publication requires a valid stapled ticket and a passing Gatekeeper assessment. The release job tests and packages again, verifies the draft installer and publishes only on success. Signing keys remain on the release Mac.

### Model details

Discover lists standalone SafeTensors checkpoints at a repository’s root by filename alongside component folders. Choose the checkpoint for a single-file download. A local pipeline groups its component folders while root checkpoints remain separate. Complete numbered shard sets stay together.

In Discover, choose **Compact** or **Expanded**. Use **Group by** to collapse and expand branches by creator or model type on either source. For Hugging Face, enter a search in the first field. The second field filters the loaded pages by name, task, tags, license, platform or input and output types. Scroll towards the end to fetch the next page automatically. If a local filter leaves too few results to scroll, clear it to keep browsing. Hot Today supports the same local filter. Sort loaded results by name, downloads, likes, trend score or personal rating. Use the arrow to reverse the order.

Select a star to rate a repository on this Mac. Select the same star again to clear it. Ratings apply to all variants of a repository. External models use their local path. Hearts show Hub likes and the download count covers the last 30 days. Missing statistics stay blank.

Expand a repository to read an excerpt when available, or open **Model card** for the publisher’s full description. The excerpt comes from the current main branch. Input and output labels describe the published task. Runtime labels are hints. HotModel caches metadata for managed repositories and keeps local filenames private.

### Compare library models

Select two to four rows and choose **Compare**. Selections persist across searches and filters. Compare sizes, variants, base models, categories, activity and ratings. A dash indicates unavailable data. Choose **Filter** to combine source, format, activity, base and category. Base and category filters require Civitai metadata.

### Civitai and LoRA stacks

Search stacks by name, member, filename, version or category. Filter by base and category, or sort stacks by size, name or member count. For local files such as `Ink.safetensors`, place `Ink.preview.png` or `Ink.jpg` alongside the weights to show artwork. Missing images use a placeholder. Civitai previews may include mature content.

Choose **Discover → Civitai**. Search LoRAs, checkpoints, embeddings or all types. Choose tiles for compact previews or switch to the list for inline details. Click a tile to see versions and downloads. Scroll for more results. Filter loaded models by base, creator, category, tag, version or trigger word. Sort by name, creator, downloads, likes or personal rating. Ask Discover compares the loaded Civitai results using the catalog’s own counts. Search sends `browsinglevel=31` and includes mature results. HotModel checks sample level flags locally against the same mask. Click a thumbnail for a larger view, adjust zoom and scroll to pan. Video examples open as stills. Choose a model type for the remote search or a base to filter loaded results. Expand a model to see more samples, versions, trigger words and file sizes.

Choose **Add to stack → New stack** on a LoRA version. Give the stack a name and category, then add other LoRAs with the same published base. Open **LoRA Stacks** to edit categories, remove members or download all missing files. Stacks are saved groups of pinned versions. They do not merge weights or run inference. Each file installs separately. Already installed, archived or queued files are skipped by SHA-256.

Direct downloads require a primary SafeTensors file with successful scan results and a SHA-256 hash. Other versions link to the source page. Check the creator’s license and access terms. If required, save a Civitai API key in Preferences. You can also set the key from **LoRA Stacks**. HotModel checks the account before replacing a key, then reads it back from Keychain. **Verify Saved Key** rechecks the stored key. Civitai versions stay pinned and are excluded from Hugging Face update checks.

New LoRAs install in managed folders under `<library>/loras/`. Existing installations stay where they are. Local SafeTensors and GGUF files found under `loras` appear in the library and LoRA Stacks. Files without registry metadata can be revealed in Finder.

### Downloads

Open **Downloads** from the sidebar or **View queue** from the menu bar to see transfer order and progress. Pause before removing the active job. Removing a job leaves partial data on disk.

### Ask Discover

Choose **Ask Discover** after a search. Each session starts with every model loaded across all Discover pages, including rows hidden by the local filter. Questions stay on this Mac. The answer panel uses published metadata, task keywords and local ratings. Try “Which models are best for transcribing audio?” or “What’s most popular under 8B?”. After asking about a task, you can refer to it as “this”.

Choose **Compare all** or select models and choose **Compare**. Enter a purpose such as “coding on Apple silicon” when prompted. You can also ask “Compare for image generation” directly. Ask Discover explains its recommendation and ranks up to ten matches. Exact task and tag matches take priority, with downloads and likes breaking ties. You can request a specific ordering such as highest rated or smallest. Parameter limits require reported Safetensors totals. Apple silicon searches use MLX metadata. These rankings cannot establish task performance.

Choose **View** to see download options or **Reset** to restore the full context. Load more pages in Discover to expand the pool.

### Downloads

Use the up and down arrows to reorder waiting transfers. Pause the queue and wait for the transfer to stop before moving the first item. Changes are saved immediately.

### How Hot Today works

**Images** and **Video** request weekly popular Civitai models with matching sample images or video stills. **For your models** requests popular LoRAs by selected base and hides known installed and queued models. Base labels come from managed Civitai models and matching entries in `loras/catalog/*.json`. Civitai receives the selected base, and results may include mature content. Check the version and workflow before downloading. Local preview images are cached under the user’s Caches folder. The large featured widget links to each category.

**Text** highlights trending Hugging Face models.

When no app or model update is pending, HotModel checks Hugging Face once per local day. **Refresh** requests a fresh list. The public request sends no token or library inventory. The app considers GGUF and Safetensors repositories among the 100 trending text-generation models. It hides managed and queued repositories and shows up to 12 picks. A new repository is at most 30 days old.

The list prioritizes the highest reported scores for GPQA Diamond, MMLU-Pro and SWE-bench Verified when at least three repositories report the same task. A local high beats a previous observation on this Mac. Scores may be self-reported and evaluation settings can differ. These comparisons cannot establish a global record. Other picks use the Hub trend score as a popularity signal. Picking a model never starts inference or an automatic download.
