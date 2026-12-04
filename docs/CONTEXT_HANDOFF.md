# Context Handoff

Updated: 2026-12-04 (Asia/Shanghai)

## Current release

- Version: 0.5.0 (build 5)
- Project location: `$HOME/Projects/NanZip`
- GitHub repository: `https://github.com/<GITHUB_OWNER>/NanZip`
- Minimum OS: macOS 14
- UI: Liquid Glass progressive enhancement on macOS 26/27 with material fallback.

## Architecture now in place

- `NanZip`: sandboxed SwiftUI app.
- `NanZipCore`: archive, compression, editing, preview, repair and XPC protocol code.
- `NanZipXPCService`: embedded sandboxed XPC service used for archive operations.
- `NanZipFinder`: Finder Sync extension.
- `NanZipQuickLook`: archive contents Quick Look extension.
- Bundled open-source 7-Zip 26.06 as `Contents/Resources/Helpers/7zz` in the app and XPC bundle.

## Last known working state

- `NanZipCore`, `NanZip`, `NanZipXPCService`, `NanZipFinder` and `NanZipQuickLook` compile in debug and release.
- Full app bundle signs and verifies, including XPC and extensions.
- Main app and XPC service have App Sandbox; XPC client validation requires `com.gxmlfx.nanzip` and the same Team ID.
- XPC service accepts only paths under the private shared staging root.
- XPC internal test verifies list, compression, extraction and streamed progress (`progress_events=4`).
- SwiftPM core tests pass 6 tests with ZIP/7Z/TAR.GZ/GBK fixtures.
- ZIP/7Z/TAR.GZ split archives round-trip from `.001`.
- Encrypted split ZIP round-trip passes.
- CP437 and CP936 legacy filename extraction/remapping passes.
- ZIP repair creates a valid new archive from destroyed-central-directory input.
- Batch extraction of two archives through GUI and XPC passes.
- GUI shows archive preview, nested browser and persistent table-column customization.
- Settings window now has Bandizip-style sidebar sections and a UserDefaults-backed `AppPreferences` store.
- Preferences drive default extraction/compression settings, delete confirmation, auto-preview, panel visibility, auto-test, source trashing and window behavior.
- Archive table supports click-to-sort columns; toolbar has refresh, sidebar and preview toggles.
- 2026-12-03: main window rebuilt around native macOS patterns: `NavigationSplitView` sidebar, window toolbar, toolbar search, right-side preview inspector, `ContentUnavailableView` landing screen and `GroupBox` settings.
- 2026-12-03: `swift build` and the signed app bundle build pass; the app launches. Live Settings UI was not visually inspected because screen capture permission is unavailable on this machine.
- 2026-12-04: folder navigation, extraction destination permissions, duplicate windows and Finder handoff were fixed. The sandboxed Finder extension sends a `nanzip://` action URL with paths; the main app asks once for folder access and remembers it with an app-scoped security bookmark (`com.apple.security.files.bookmarks.app-scope`).
- 2026-12-04: archive rows support inline folder disclosure, entries can be dragged out to Finder (lazy extraction on drop), quick extractions reveal the output folder, and the default conflict policy is Ask.
- 2026-12-04: Finder/Services extraction now runs in the background with a floating Keka-style progress panel (progress, percentage, current file, Cancel). It does not activate the app, hides the main window, opens no Finder window, and exits on completion; failures show an alert.

## Known caveats

- `swift test` currently needs a full Xcode installation; the active developer directory is Command Line Tools, so `XCTest` is unavailable. Use `NANZIP_SCRATCH` pointing inside the project when `$HOME/Library/Developer` is a dangling symlink.
- Screen capture permission is unavailable in headless sessions, so Settings and toolbar visuals still need a human look.
- Shared staging uses a narrow `/Users/Shared/NanZip/` temporary exception; a Mac App Store build needs an App Group or equivalent managed container.
- RAR/RAR5 extraction has not yet been fixture-tested in this repository.
- ZIP repair is intentionally limited to unencrypted Store/Deflate entries with recoverable local headers.
- CP932 decoder is implemented but needs a committed regression fixture.
- TAR.BZ2/TAR.XZ split extraction shares the TAR.GZ path but needs dedicated fixtures.
- Archive editing is atomic but encrypted-header and multi-volume editing edge cases need broader coverage.
- Symlink/special-file policy still needs a dedicated regression suite.
- Quick Look can compete with other installed archive preview extensions. NanZip's nested-archive view stays internal.
- Quick Look helper staging is implemented, but Quick Look was not fully revalidated through `qlmanage` in this session.
- Actual Developer ID notarization is blocked on missing Developer ID certificate and `nanzip-notary` keychain profile; the release script and runbook are ready.
- Finder extension registration and macOS Services cache may need refresh after reinstall.
- A sandboxed Finder Sync extension cannot read Finder-selected files, so the first Finder action on a folder shows a folder authorization panel in the main app. The grant persists as a bookmark; deleting the app container or its defaults removes it.

## Commands

```sh
cd "$HOME/Projects/NanZip"
NANZIP_SIGN_IDENTITY="<APPLE_DEVELOPMENT_IDENTITY>" ./Scripts/build-app.sh
```

Install to a chosen location:

```sh
NANZIP_SIGN_IDENTITY="<APPLE_DEVELOPMENT_IDENTITY>" \
NANZIP_INSTALL_APP="$HOME/Applications/NanZip.app" \
./Scripts/build-app.sh
```

Refresh Finder/Quick Look registration:

```sh
APP="$NANZIP_INSTALL_APP"
pluginkit -a "$APP/Contents/PlugIns/NanZipFinder.appex"
pluginkit -a "$APP/Contents/PlugIns/NanZipQuickLook.appex"
pluginkit -e use -i com.gxmlfx.nanzip.finder
pluginkit -e use -i com.gxmlfx.nanzip.quicklook
```

## Read next

1. `docs/PROJECT_STATE.md`
2. `docs/DEVELOPMENT_LOG.md`
3. `docs/TESTING.md`
4. `docs/ROADMAP.md`
5. `docs/UPSTREAM_RESEARCH.md`
6. `docs/BANDIZIP_FEATURE_GAP.md`
7. `docs/RELEASE.md`
