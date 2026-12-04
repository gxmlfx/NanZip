# Development Log

## 2026-11-27 — Migration and feature expansion kickoff

User request:

- Move the ArcBox project to `~/Projects/NanZip`.
- Rename the product to NanZip.
- Add compression, Finder context menu, Quick Look preview, and encrypted compression.
- Adopt macOS 27 Liquid Glass with macOS 14+ compatibility.
- Research Keka, Bandizip, and ArcZip using official/GitHub/manual sources.
- Create Git/GitHub repository, commit, and push.
- Persist enough state that development can resume after context loss.

Work completed so far:

- Verified Xcode 27.2 and Swift 6.4.2 are running from the external APFS image.
- Verified the system libarchive has read/write support for ZIP, TAR, and 7-Zip; ZIP options include AES-128/AES-256 encryption.
- Inspected the macOS 27.2 SDK SwiftUI interfaces:
  - `glassEffect(_:in:)` is available macOS 26+.
  - `GlassEffectContainer` is available macOS 26+.
  - `.buttonStyle(.glass)` and `.glassProminent` are available macOS 26+.
- Moved the source from the temporary output directory to `$HOME/Projects/NanZip`.

Next actions:

- Rename package, targets, bundle IDs, resources, and build script from ArcBox to NanZip.
- Split shared archive code into `NanZipCore`.
- Add compression and verify encrypted ZIP creation.
- Add Finder Sync and Quick Look extension bundles.
- Apply Liquid Glass availability-gated styling.
- Research products and write `docs/ROADMAP.md` and `docs/UPSTREAM_RESEARCH.md`.
- Create Git and GitHub repository, commit, push, and verify remote.

## 2026-11-27 — Rename, compression, extensions, Liquid Glass

Completed:

- Renamed package/product/bundle IDs from ArcBox to NanZip.
- Added shared `NanZipCore` module for app and Quick Look.
- Added compression formats: ZIP, 7Z, TAR.GZ, TAR.BZ2, TAR.XZ.
- Added WinZip AES-256 encrypted ZIP creation using libarchive options and passphrase.
- Added compression UI with file/folder input, output path, format, level and password.
- Added custom URL handoff: `nanzip://compress` and `nanzip://extract`.
- Added Finder Sync extension. Per user feedback, actions are grouped inside one `NanZip` submenu.
- Added Quick Look Preview extension with archive contents table.
- Added sandbox entitlements for both extensions.
- Added macOS 26/27 `.glassEffect`, `GlassEffectContainer`, `.buttonStyle(.glass)` and `.glassProminent` progressive enhancement while retaining macOS 14 materials fallback.
- Added `AGENTS.md`, context handoff, testing and upstream research docs.

Verification:

- `NanZipCore`, main app, Finder extension and Quick Look extension compile.
- Nested extension signatures have hardened runtime flags and sandbox entitlements.
- Finder and Quick Look extensions register with `pluginkit` and can be enabled.
- Finder menu observed: `NanZip > 压缩 / 解压`.
- Quick Look process loaded `NanZipQuickLook.appex` and displayed archive entries.
- GUI-created encrypted ZIP required a password and extracted successfully with `nanzip123`.
- ZIP/7Z/TAR compression round trips passed.
- UI displayed Liquid Glass surfaces on macOS 27.2.1.

Issue discovered and fixed:

- `codesign --deep` on the main app re-signed nested extensions and removed their entitlements/runtime flags. Final app signing now signs each extension first and signs the app without `--deep`.
- `pluginkit` registration can be invalidated after rebuilding extensions and must be refreshed.

Remaining immediate work:

- Complete GitHub CLI sudo authentication.
- Initialize Git, create GitHub repository and push.
- Verify remote contents after push.

## 2026-11-27 — Local Git checkpoint

- Initialized Git repository on branch `main`.
- Local root commit: `f23887e` (`feat: launch NanZip with compression and macOS extensions`).
- Working tree contains the complete source, extension packaging, entitlements, tests and research documentation.
- GitHub CLI login has reached GitHub sudo-mode confirmation. Manual account authentication is required before repository creation and push.


## 2026-11-27 — GitHub publication

- Created public repository: `https://github.com/<GITHUB_OWNER>/NanZip`.
- Added `origin` as `https://github.com/<GITHUB_OWNER>/NanZip.git`.
- Pushed branch `main` successfully.
- Initial commits published:
  - `f23887e` feature implementation
  - `1c769a1` local checkpoint and handoff docs
- Next documentation commit records the verified remote and final project state.

## 2026-11-28 — Bandizip layout, 7-Zip engine and archive editing

User requirements:

- Improve the UI layout using official Bandizip web screenshots, not the locally installed app.
- Replace macOS system libarchive with a faster open-source engine.
- Add archive-content replacement if absent.
- List remaining Bandizip-style features.

Changes:

- Removed the `CArchive`/system-libarchive bridge.
- Bundled open-source 7-Zip 26.06 as `Contents/Resources/Helpers/7zz`.
- Rewrote archive listing, extraction, compression and testing around the 7-Zip process.
- Added archive editing service for add, replace and delete operations using atomic working copies.
- Added progress parsing from 7-Zip output and password error classification.
- Added recursive TAR.GZ/TAR.BZ2/TAR.XZ extraction.
- Reworked the main window:
  - Bandizip-style icon command bar.
  - Left archive tree.
  - Multi-column file table with packed size, original size, ratio, modified date and method.
  - Bottom selection and archive statistics.
  - New Archive page with input list and labeled settings.
- Added UI actions for Add, Replace, Delete and Test.
- Added bundled 7-Zip third-party notice.

Official screenshot research:

- macOS screenshots: https://www.bandisoft.com/bandizip.mac/screenshots/
- Windows screenshots: https://www.bandisoft.com/bandizip/screenshots/
- Detailed notes: `docs/BANDIZIP_UI_RESEARCH.md`

Verification:

- ZIP/7Z/TAR/TAR.GZ/TAR.BZ2/TAR.XZ creation passed.
- ZIP/7Z password creation passed.
- ZIP/7Z/encrypted ZIP entry replacement passed.
- 7-Zip executable is signed inside the app and runs from the bundle.
- Finder and Quick Look extension packaging still signs successfully.
- Feature gap checklist: `docs/BANDIZIP_FEATURE_GAP.md`.

## 2026-11-28 — NanZip 0.4 archive-manager expansion

User requirements:

- Split/multi-volume compression.
- Filename encoding and code-page selection.
- Smart Extract, Extract Here and extract-to-folder shortcuts.
- Column width/order/visibility customization.
- In-archive image/document/audio preview.
- Direct nested-archive browsing.
- Password manager.
- Archive repair.
- Batch compression/extraction and advanced overwrite rules.
- Finder Quick Actions and default archive application setting.
- Main-app sandbox and independent XPC archive service.

Implemented:

- Added `volumeSizeBytes` to compression options and 7-Zip `-v...b` support for direct and filter-stage archive creation.
- Added safe volume installation/renaming and first-volume detection for `.001` inputs.
- Added compression UI presets: none, 10 MB, 50 MB, 100 MB and 500 MB.
- Added automatic/UTF-8/CP437/CP936/CP932 ZIP legacy filename decoding by parsing central-directory names, mapping 7-Zip output paths and renaming extracted files.
- Added ZIP code-page method parameter for creation.
- Added `ExtractionDestinationPolicy` with Smart Extract, Here, archive-named folder and custom folder logic.
- Expanded overwrite policies to keep-both, overwrite, skip, newer-only and ask.
- Added native `TableColumnCustomization` with stable IDs and `AppStorage` JSON persistence.
- Added single-entry preview extraction and a Quick Look inspector. Nested archives are handled by NanZip's own browser rather than a third-party preview extension.
- Added nested archive breadcrumbs, back navigation and temporary cleanup.
- Added Keychain password storage, retrieval, listing and deletion.
- Added ZIP local-header salvage repair for unencrypted Store/Deflate entries, writing only to a new archive copy.
- Added sequential batch queue for extraction/compression with per-item status and current-item cancellation.
- Added Finder Sync smart/here/folder actions.
- Added three `NSServices` Quick Actions and app delegate handlers.
- Added the `NSWorkspace` default-application helper for ZIP.
- Added embedded `NanZipXPCService` product, Codable request/response protocol, operation IDs, cancellation and client-side connection wrapper.
- Routed archive listing/extraction/compression/editing/testing/preview/repair through the XPC bridge when running from the signed app bundle.
- Added main-app App Sandbox entitlements and XPC/helper packaging/signing to `Scripts/build-app.sh`.
- Bumped version to 0.4.0 (build 4).

Verification:

- Split ZIP/7Z/TAR.GZ creation and `.001` extraction passed.
- Encrypted split ZIP round-trip passed.
- CP437 and CP936 legacy ZIP filename extraction/remapping passed.
- ZIP repair copy from destroyed central directory passed.
- Keep-both/skip/overwrite behavior passed.
- Installed app XPC list/extract round-trip passed.
- Keychain save/read/list/delete round-trip passed.
- Two-archive batch extraction through GUI/XPC passed.
- GUI archive preview, nested archive browser and native column hide/show passed.
- Full app, XPC, Finder and Quick Look bundles build, sign and deep-verify.
- Main app entitlement dump confirms App Sandbox and user-selected read/write.

Known follow-up work is recorded in `docs/BANDIZIP_FEATURE_GAP.md`, notably RAR fixtures, CP932 fixture, TAR.BZ2/XZ split fixtures, notarization, and a fully sandboxed XPC file-access bridge for Mac App Store distribution.

## 2026-11-28 — NanZip 0.5 sandboxed XPC and release hardening

User requirements:

- XPC client validation and XPC sandboxing.
- Security-scoped file access.
- Streamed XPC progress.
- Automated test target and first real fixture corpus.
- Developer ID/notarization workflow.

Implemented:

- Added a same-Team-ID XPC code-signing requirement for the main NanZip bundle identifier.
- Sandboxed the XPC service and Quick Look extension.
- Added a private shared staging area at `/Users/Shared/NanZip/XPCStaging`, protected by a narrow absolute-path temporary exception.
- Moved all user-selected input/output operations to the main app security scope:
  - Main app stages user input.
  - XPC receives only staging-root paths.
  - XPC writes outputs to staging.
  - Main app copies results back with conflict handling.
- Signed 7zz with `com.apple.security.inherit` only.
- Added bidirectional XPC progress protocol through a dedicated callback interface.
- Added XPC request validation that rejects paths outside the operation staging root.
- Added staging cleanup and stale-directory cleanup.
- Added 0700 permissions on the shared staging root.
- Added `Tests/NanZipCoreTests` with real ZIP, 7Z, TAR.GZ and GBK fixtures.
- Added `Scripts/test-core.sh`.
- Added `Scripts/notarize.sh` and `docs/RELEASE.md`.
- Bumped version to 0.5.0 (build 5).

Verification:

- `xpc-ping=PASS`.
- `xpc-internal=PASS progress_events=4`.
- Main-app UI opened a real external ZIP through an open panel and listed it through sandboxed XPC.
- Main-app UI extracted the external archive after choosing a security-scoped destination.
- Main-app UI compressed a selected folder after choosing a security-scoped save destination.
- `swift test` with real fixtures: 6 tests passed, 0 skipped.
- Full app, XPC and extensions sign and deep-verify.
- Notarization script was exercised and correctly refused the local Apple Development certificate; an actual Developer ID/notary submission remains blocked on missing Developer ID credentials in the local environment.
- `security find-identity` reports only `Apple Development`; `notarytool history --keychain-profile nanzip-notary` reports no stored profile.

## 2026-12-03 — Bandizip-style preferences and workspace polish

User requirements:

- Continue NanZip and polish the UI against Bandizip.
- Add a real settings page.

Implemented:

- Added `AppPreferences`, a UserDefaults-backed preference store shared by the app model and Settings window.
- Rebuilt the Settings window with a Bandizip-style sidebar: General, File Association, Finder Menu, Extraction, Compression, View/Edit, Advanced, Password Manager and About.
- Preferences now drive real behavior:
  - quit-after-last-window and Esc-to-close.
  - delete-entry confirmation.
  - automatic preview and panel visibility.
  - default extraction destination, overwrite policy and filename encoding.
  - remember-extracted-password and reveal-in-Finder.
  - default compression format, level and split volume.
  - post-compression integrity test and optional source-file trash.
- Added a Settings gear and `SettingsLink` to the workspace header.
- Added toolbar refresh, sidebar and preview toggles.
- Made archive table columns sortable while keeping column customization persistence.
- Added an up-navigation button, search-result count and richer row context menu (open, preview, nested archive, copy paths).
- Added an archive compression ratio to the status bar and an Esc-to-close command.
- Added a column-layout reset action wired through a notification.

Verification:

- `swift build` debug: passing.
- Release products and the signed `build/NanZip.app` bundle: building and signing via `Scripts/build-app.sh`.
- App launched without a crash after the change.
- `swift test` could not run in this environment: command-line tools only, so `XCTest` is unavailable.
- No visual inspection was possible: screen capture permission is not available in this session.

## 2026-12-03 — Native macOS main-window redesign

User requirements:

- The previous pass did not visibly change the main window.
- Improve the main UI following Apple's macOS design guidance.

Implemented:

- Replaced the custom header, glass cards and icon command bar with a native `NavigationSplitView`.
- Sidebar now combines workspace modes with the archive folder tree as a source list.
- Moved open/add, archive actions, refresh, preview-inspector toggle and the primary action into the window toolbar.
- Replaced the inline search field with toolbar `.searchable`.
- Converted the preview pane into a native right-hand `.inspector`.
- Rebuilt the landing screen with `ContentUnavailableView` and standard Open/New buttons.
- Extraction destination stays in a slim bottom bar; password, encoding and conflict rules moved into a popover.
- Compression inputs/settings and the batch queue now use `GroupBox`; primary Start actions live in the toolbar.
- Loading and empty table states use `ContentUnavailableView`; removed ad-hoc card backgrounds.

Verification:

- `swift build`: passing.
- Signed release app bundle rebuilt and launched; no crash reports or runtime error logs.
- Visual inspection remains unavailable because screen capture permission is not granted in this session.

## 2026-12-04 — Extraction diagnosis, tree browsing and drag-out

Reported issues:

- Smart Extract from the Finder menu only opened the window; no extraction output appeared.
- Extracting inside the app produced nothing visible in the archive's `data` folder.

Findings:

- `GNN_REQUIRED_RAW_20261204_145556.zip` stores 155 files under a single root directory, `800nm_0.03/`. Smart Extract therefore writes `data/800nm_0.03/...` into the archive's parent, not a folder named after the ZIP.
- Extraction was running and succeeding. The default keep-both overwrite policy made every repeat extraction add another numbered copy, so the folder had grown to eight copies and looked unchanged.
- The sandbox access probe used `FileManager.isReadableFile`, which can report true while an actual open is denied. Handoffs now probe a real read, so the folder-authorization prompt appears when access is genuinely missing.

Changes:

- In-app extractions respect the "reveal after extraction" preference; background quick extractions never open a Finder window. The status bar names the destination folder.
- The default overwrite policy is now Ask instead of Keep Both, preventing silent duplicate copies on repeated extraction.
- The destination panel starts one level above the proposed folder so the folder itself can be selected, and chosen folders are stored as app-scoped security bookmarks.
- The archive list supports Finder-style disclosure: folder rows have chevrons and indent their expanded descendants, while double-click still enters the folder. Sorting applies within each level.
- Archive files and folders can be dragged out to Finder. A lazy file representation extracts the entry (or the selected folder subtree) to a temporary directory only when the drop requests it, then hands Finder the resulting file URL.
- `swift build` and the signed bundle build pass. Smart extraction was re-verified with a fixture (files appear under the expected parent) and with the reported ZIP (155 files extracted into `data/800nm_0.03`). Drag-out and disclosure rows could not be exercised without screen/accessibility permission.

## 2026-12-04 — Broader format registration

- Registered engine-backed archive types beyond the original list: DMG, WIM, MSI, XAR, PKG, RPM, DEB, LZH, ARJ and Z. They now appear in the Open panel, Finder Sync archive actions, document types, and the app's supported-extension set.
- Quick Look now also advertises BZIP2, XZ and Zstandard archives.
- Finder Sync now offers "测试归档"; it opens the archive in NanZip and runs the existing integrity test through the normal status and alert flow.
- Added a store-only ("仅打包") compression level (`mx=0`) alongside fast, balanced and maximum.



- Added a floating `NSPanel` progress HUD for Finder/Services extractions: archive name, determinate progress bar, percentage, current entry and Cancel. It uses standard AppKit/SwiftUI controls and does not activate the app when shown.
- Finder actions now open `nanzip://` with `activates = false`, so the app is not brought forward. When the app was launched only for the quick action, the main window is ordered out and made fully transparent, the Dock icon is hidden (accessory policy), and the process exits as soon as extraction finishes.
- Background extractions never reveal output in Finder. Failures show a native alert before the process exits, instead of a silently hidden main-window error.
- Verified with 250–350 MB archives: only the 420×166 progress panel is visible (main window alpha 0), output completes, and the process exits. Sampled with CoreGraphics window listing; no visual inspection was possible.



Reported issues:

- Subfolders were not visible or not reachable after opening some archives.
- Extraction could fail with insufficient permission.

Implemented:

- An explicitly chosen destination is now always honored; the Smart/Here policy only decides automatic placement when the user has not picked a folder. Previously the Smart policy silently replaced the chosen folder with the archive's parent directory, which the sandbox may not allow writing to.
- Added a write probe for the resolved destination. If the automatic location is not writable, NanZip now asks for a destination folder so macOS grants temporary write access.
- Retained security-scoped access for archives, destinations and inputs chosen through open/save panels or drag and drop.
- Synthesized missing directory rows for archives that do not store directory entries, so the table shows the same folder tree as the sidebar.
- Enabled Finder-style double-click on archive rows: folders open, files preview and nested archives open in NanZip.
- XPC staging directories are now removed when staging fails instead of being leaked under `/Users/Shared/NanZip/XPCStaging`.

Follow-up root causes found on retry:

- The Finder Sync menu handed files to the app through a `nanzip://` URL containing only paths, so the sandbox never granted access to the selection. Staging then failed with “no permission to access archive”.
- ZIP directory entries decoded from the central directory keep a trailing slash (`sub/`), so entering the folder set a path that no child matched and the table looked empty.
- Using `WindowGroup` allowed LaunchServices state restoration plus a new window per open request, which looked like two running instances.

Additional fixes:

- Root cause of the remaining Finder failure: a sandboxed Finder Sync extension has no read access to items selected in the Finder. LaunchServices refused the open with `permErr` (-54) because the calling extension lacked sandbox access; `com.apple.security.files.user-selected.read-write` only covers items chosen through open/save panels.
- Finder Sync now only sends a `nanzip://<action>?paths=<base64url>` URL; it never reads the selection, so the extension stays sandboxed.
- The main app checks whether it can read the handed-off paths. If not, it presents a folder authorization panel, persists a security-scoped bookmark (`com.apple.security.files.bookmarks.app-scope`), and retries the requested action. Later Finder actions inside that folder need no prompt, and Smart Extract can write next to the archive.
- Removed the `PendingHandoff` marker file and the LaunchServices open-with-app handoff.
- Added `ArchivePathNormalizer` and normalised item paths in the model and listing/mapping layers, so directory rows, parent paths and navigation agree.
- Replaced `WindowGroup` with a single `Window` scene and removed the duplicate `openFiles` handler; SwiftUI's `onOpenURL` now owns file handoff.
- Verified with a simulated Finder handoff: the project fixture ZIP listed successfully, the marker was consumed, exactly one window and one process remained, and a multi-item compress handoff was accepted.

Verification:

- `swift build`: passing.
- `--self-test` extraction passed for the bundled ZIP fixture and for a ZIP created without directory entries.
- Signed app bundle rebuilt; visual verification remains blocked by the missing screen-capture permission.
