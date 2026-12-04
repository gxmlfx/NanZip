# NanZip Project State

Last updated: 2026-12-03 Asia/Shanghai

## Purpose

NanZip is a native macOS archive manager built in SwiftUI with a bundled open-source 7-Zip 26.06 engine, designed to cover mainstream Bandizip/Keka/ArcZip utility workflows without copying competitor implementations.

## Current release target

Version: 0.5.0 (build 5)

Minimum deployment target: macOS 14

## Canonical paths

- Project: `$HOME/Projects/NanZip`
- Xcode developer directory: `$DEVELOPER_DIR`
- Xcode user data: `$NANZIP_XCODE_DATA`
- Build cache: `$NANZIP_SCRATCH`
- Installed app: `$NANZIP_INSTALL_APP`
- GitHub: https://github.com/<GITHUB_OWNER>/NanZip

## Architecture

- `NanZipCore`: archive models, 7-Zip process engine, extraction/compression/editing, legacy ZIP filename decoding, single-entry preview extraction, ZIP salvage repair and XPC request/response protocol.
- `NanZip`: sandboxed SwiftUI app, Finder URL handling, Quick Actions, Keychain password manager, batch queue and XPC client.
- `NanZipXPCService`: embedded, independently signed and sandboxed out-of-process archive service. It owns 7-Zip process execution for app operations.
- `NanZipFinder`: Finder Sync extension with compact smart/here/folder extraction actions.
- `NanZipQuickLook`: Quick Look archive listing extension.
- Bundled `7zz`: open-source archive engine under both the app and XPC service resources.

## Implemented features

- Native `NavigationSplitView` main window: workspace modes and archive folder tree in the sidebar, sortable archive table in the detail column, preview inspector on the right.
- Standard window toolbar with open/add, archive actions, refresh, inspector toggle and a prominent primary action.
- Toolbar search, native `ContentUnavailableView` landing screen and `GroupBox`-based compression/batch settings.
- Bandizip-style Settings window with General, File Association, Finder Menu, Extraction, Compression, View/Edit, Advanced, Password Manager and About sections.
- UserDefaults-backed preferences that drive extraction, compression, confirmation, preview and window behavior.
- Up-navigation, richer entry context menu and sortable archive table columns.
- Finder-style disclosure rows for expanding subfolders inline, with indentation and per-level sorting.
- Drag archive entries (files or whole folder subtrees) out to Finder; extraction happens lazily on drop.
- Keka-style floating progress panel for Finder/Services extraction, with cancel, percentage and current entry.
- Background extraction from the Finder menu never activates the app, shows no main window and opens no Finder window; the process exits when the operation finishes.
- Persistent native column width/order/visibility customization.
- Supported archive extensions now include DMG, WIM, MSI, XAR, PKG, RPM, DEB, LZH, ARJ and Z in the Open panel, Finder menu, document types and Quick Look (engine-dependent, read-only for images/packages).
- Add, replace, delete and test archive entries.
- Extract all/selected with Smart Extract, Extract Here, archive-named folder and custom folder rules.
- Ask, overwrite, skip, keep-both and newer-only conflict handling.
- ZIP/7Z/TAR/TAR.GZ/TAR.BZ2/TAR.XZ creation.
- Split-volume creation with 10/50/100/500 MB presets.
- ZIP/7Z encrypted creation and encrypted split ZIP round trips.
- ZIP legacy filename code-page selection and remapping.
- Single-entry preview extraction for images/documents/PDF/audio/video.
- Keychain-backed archive password manager.
- Batch compression/extraction queue with per-item status.
- ZIP local-header salvage to a new archive copy.
- Finder Sync menu, Finder Quick Actions, archive integrity test and ZIP default-app setting.
- Main-app and XPC App Sandbox; XPC client identity validation by identifier and Team ID.
- Private shared staging handoff for user-selected file access.
- XPC streaming progress through a dedicated progress interface.
- Liquid Glass on macOS 26/27; material fallback on macOS 14–25.

## Verification status

- SwiftPM debug/release build: passing.
- Full app and nested code signatures: passing.
- Finder/Quick Look/XPC bundle signing: passing.
- XPC list and extraction from the installed app: passing.
- XPC client ping and code-signing requirement: passing.
- App/XPC shared staging list, extraction and compression: passing.
- XPC progress events: passing (`progress_events=4` in internal test).
- SwiftPM real fixture tests: passing (6 tests, 0 skipped when run with bundled 7zz).
- Split ZIP/7Z/TAR.GZ creation and first-volume extraction: passing.
- Encrypted split ZIP creation and extraction: passing.
- CP437 and CP936 legacy ZIP listing, extraction and filename remapping: passing.
- ZIP repair copy from a deliberately destroyed central directory: passing.
- Keep-both, skip and overwrite extraction behavior: passing.
- Batch extraction of two archives through the GUI/XPC path: passing.
- GUI visual checks for archive table, persistent column hiding, document preview, nested ZIP browsing, batch workspace and compression settings: passing.
- 2026-12-03 UI polish: debug and release builds pass; signed app bundle builds and launches. Settings window and toolbar changes were not visually inspected because screen capture permission was unavailable in that session.
- 2026-12-04: extraction destination handling was fixed to honor the user-selected folder and to request a writable folder when the sandbox denies an automatic location; missing directory rows and double-click navigation were added. Core self-tests pass for ZIP fixtures with and without stored directory entries.
- 2026-12-04 follow-up: archive paths are normalised so folders navigate correctly, and the app uses a single `Window` scene to avoid duplicate windows. The sandboxed Finder extension hands off only paths through `nanzip://`; when the app lacks read access it asks once for the containing folder, stores an app-scoped security bookmark, and then runs the requested action. This is required because a sandboxed Finder Sync extension cannot read Finder-selected files (LaunchServices returns `permErr` -54).
- 2026-12-04 extraction verification: the reported ZIP contains 155 files under `800nm_0.03/`; Smart Extract writes that folder into `data/`, and a full extraction was confirmed. Quick extractions now reveal the destination and name it in the status bar. The default conflict policy is Ask, avoiding silent duplicates from repeated extractions.
- `swift test` was not run on 2026-12-03 because the machine currently has command-line tools only and lacks `XCTest`.
- RAR fixture test: pending.
- CP932 fixture test: pending.
- Developer ID signing/notarization runbook and script: complete; actual submission pending because this Mac has only an Apple Development identity and no `nanzip-notary` profile.
- GitHub remote: `https://github.com/<GITHUB_OWNER>/NanZip`

## Security note

The main app, XPC service, Finder Sync extension, Quick Look extension and archive helper all run under App Sandbox. The main app holds the user-selected security scope, copies inputs into a private `/Users/Shared/NanZip/XPCStaging` staging area, and XPC only accepts paths under that staging root. The Finder extension never reads selection files; it passes paths to the app, which requests folder access once through an open panel and persists an app-scoped bookmark for later Finder actions. XPC validates the connecting client with an identifier and same-Team-ID code-signing requirement. The 7zz child is signed with `com.apple.security.inherit` only.

The shared staging path is protected by a narrow temporary filesystem exception and is suitable for Developer ID distribution, not a Mac App Store submission. See `docs/RELEASE.md`.

## Build

```sh
cd "$HOME/Projects/NanZip"
NANZIP_SIGN_IDENTITY="<APPLE_DEVELOPMENT_IDENTITY>" ./Scripts/build-app.sh
```

Optional install:

```sh
NANZIP_SIGN_IDENTITY="<APPLE_DEVELOPMENT_IDENTITY>" \
NANZIP_INSTALL_APP="$HOME/Applications/NanZip.app" \
./Scripts/build-app.sh
```

## Resume instructions

1. Read `AGENTS.md`, `docs/CONTEXT_HANDOFF.md`, this file and the end of `docs/DEVELOPMENT_LOG.md`.
2. Inspect `git status` and remotes.
3. Build and run the smoke tests in `docs/TESTING.md`.
4. Continue with unchecked items in `docs/ROADMAP.md`.
