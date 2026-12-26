# AGENTS.md

This file is the working guide for coding agents modifying MyPhotos. Read it before
touching the UI or Synology API layer. `README.md` is the user-facing document; this
file records engineering invariants, commands, and traps.

## What this project is

MyPhotos is a native macOS SwiftUI client for Synology Photos. It browses the
**Shared Space** (`SYNO.FotoTeam.*`) and presents an interface close to Apple Photos.
The app is assembled into `build/MyPhotos.app` by a shell script rather than run
directly as a SwiftPM executable.

- Minimum deployment target: macOS 14.
- Toolchain: Swift 6.x, but targets compile in Swift 5 language mode.
- Two targets:
  - `MyPhotosCore` (`Sources/MyPhotosCore`) — models, Synology API client, demo
    service, thumbnail cache, grouping. Fully testable.
  - `MyPhotos` (`Sources/MyPhotos`) — SwiftUI/AppKit application.
- Tests: `Tests/MyPhotosCoreTests` (62 XCTest cases) and `Tests/MyPhotosAppTests`
  (6 XCTest cases) at the time of writing.
- No third-party dependencies.

## First rules

1. **Browse Shared Space only.** Photo browsing must use `SYNO.FotoTeam.*`. Do not
   reintroduce a personal/shared-space switch. Albums are the one personal-space
   exception: Photos 1.9.1 exposes no shared-space album API, so the album list and
   album write APIs use `SYNO.Foto.Browse.*`.
2. **The viewer is inline.** It is embedded in the main `NavigationSplitView` detail
   area. Never create a separate viewer `Window`, never add a `查看器` command menu.
3. **Do not re-add removed controls.**
   - No fullscreen button in the viewer toolbar; use `⌃⌘F`.
   - No close-viewer button; use `Esc`.
   - No bottom “已选择 X 项” bar.
   - No selection checkmark/badge in the top-left of thumbnails; a blue border is
     the selection indicator.
4. **Never mutate the user's real photos or albums during testing.** Use demo mode
   (`--args --demo`) or the `URLProtocol` HTTP mocks. Do not delete, rename, or add
   to a real NAS album without explicit permission.
5. **Keep the app bundle workflow.** `swift run` does not reproduce the app bundle
   resources/Info.plist. Build with `scripts/build_app.sh` and install with
   `scripts/install.sh` when verifying the installed app.
6. **Do not leave half-applied UI fixes.** macOS titlebar/toolbar and inspector
   behavior is intentionally peculiar here; see the UI invariants below before
   changing backgrounds or layout.
7. **Performance changes need explicit confirmation first.** Treat loading,
   pagination, caching, concurrency, image decoding, rendering/layout and
   data-volume changes as performance-sensitive. Before implementing or
   installing one, state the concrete impact (request count, complexity,
   memory/disk, UI cost) and wait for the user's explicit confirmation. Never
   ship or install first and explain afterwards.

## Quick start

```bash
cd /Volumes/Data/playground/SynoPhotos

# SwiftPM in this environment needs a workspace TMPDIR and sandbox disabled.
export TMPDIR="$PWD/.tmp"
export SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.tmp/modulecache"
export CLANG_MODULE_CACHE_PATH="$PWD/.tmp/clangcache"

swift build --disable-sandbox
swift test --disable-sandbox

# Assemble the .app (debug by default, release explicitly).
./scripts/build_app.sh release
./scripts/package.sh          # dist/MyPhotos-1.0.0.zip
./scripts/install.sh          # builds, replaces /Applications/MyPhotos.app, opens it
```

Useful variants:

```bash
swift test --disable-sandbox --filter SynologyServiceHTTPTests
open -n build/MyPhotos.app --args --demo
open build/MyPhotos.app       # real account
```

The build scripts already set `TMPDIR`/module caches. The exports above are for
direct `swift` invocations.

## Architecture map

| Path | Responsibility |
| --- | --- |
| `Sources/MyPhotos/App/MyPhotosApp.swift` | `@main`, single main `Window`, commands (shortcuts/menu). |
| `Sources/MyPhotos/App/RootView.swift` | `MainLibraryView`: split view, toolbar, inline viewer, embedded inspector, toolbar divider, sidebar visibility. |
| `Sources/MyPhotos/State/AppModel.swift` | Session, navigation/scopes, selection, favorites, paging, prefetch, viewer, delete, album mutations, cache usage. |
| `Sources/MyPhotos/Views/SidebarView.swift` | Shared-space sections, albums, recursive folder tree, icon styling, sidebar translucency. |
| `Sources/MyPhotos/Views/LibraryGridView.swift` | Timeline/grid, sections, click handling, context menus, selection. |
| `Sources/MyPhotos/Views/ViewerWindowView.swift` | Inline viewer, zoom/pan, filmstrip, metadata side panel, AppKit video player. |
| `Sources/MyPhotos/Views/InspectorView.swift` | Right-side metadata panel, embedded in the detail `HStack`. |
| `Sources/MyPhotos/Views/AddToAlbumSheet.swift` | Existing-album picker + create-album flow. |
| `Sources/MyPhotos/Components/AppTheme.swift` | Theme colors, dark canvas, sidebar glass tokens, `RemoteThumbnail`, placeholders. |
| `Sources/MyPhotos/Components/SidebarGlassBackground.swift` | Behind-window `.sidebar` vibrancy plus tint/washes for the left column. |
| `Sources/MyPhotos/Components/WindowVibrancyConfigurator.swift` | Makes the window non-opaque/clear with a transparent titlebar for sidebar vibrancy and login/library content under the titlebar. |
| `Sources/MyPhotos/Components/ScrollChromeConfigurator.swift` | Forces overlay scrollers on AppKit-backed SwiftUI scroll views. |
| `Sources/MyPhotosCore/API/SynologyService.swift` | Login, entry probing, shared-space APIs, album mutations, downloads. |
| `Sources/MyPhotosCore/Services/ThumbnailStore.swift` | Two-level image cache, request coalescing, network gate, failure backoff. |
| `Sources/MyPhotosCore/Demo/DemoService.swift` | Offline demo implementation of the service protocol. |
| `Tests/MyPhotosCoreTests/SynologyServiceHTTPTests.swift` | Mocked NAS HTTP contracts; update when request shapes/versions change. |
| `Tests/MyPhotosAppTests/FolderBrowseTests.swift` | AppModel regression: selecting a folder loads only its own photos and immediate children. |
| `Tests/MyPhotosAppTests/MenuBrowseTests.swift` | AppModel regression: menu switches clear old items, and repeated menu clicks reload. |
| `Tests/MyPhotosAppTests/SlideshowTests.swift` | AppModel regression: slideshow skips videos, auto-loads the next page, pauses, and stops on close. |
| `Tests/MyPhotosAppTests/ListLoadingTests.swift` | AppModel regression: delete trims loaded items locally and pauses the automatic next-page trigger until the user scrolls. |
| `docs/API.md` | Complete inventory of app requests: endpoint, version, method, parameters, triggers. |

`PhotoLibraryService` is the seam between the app and either `SynologyService` or
`DemoService`. If you add a service operation, implement it in both conformers and
add an HTTP test (and demo behavior where meaningful).

## Data flow

1. `AppModel.bootstrap()` restores credentials/settings and creates the service,
   thumbnail store, and demo/real session.
2. Selecting a sidebar item changes `currentScope` and calls `loadPage(reset: true)`.
3. Pages come from the service; `prefetchThumbnails()` warms `.medium` thumbnails
   for the first 60 items (40 items / 4 concurrent).
4. The grid appends pages only when its last loaded cell appears; scrolling up
   never requests. A successful delete removes the item from the loaded `items`
   in place and must not refetch the list. It also pauses the bottom-cell
   trigger until the next user scroll, because the shortened list can make its
   last cell appear without a scroll. Folder and album scopes request
   `takentime` ascending, so their date sections must also be ascending
   (`ItemGrouping.sections(..., ascending: true)`); other scopes stay newest
   first. Never re-sort every scope's sections descending.
5. The grid asks `ThumbnailStore` for images. The viewer first uses a `.large`
   thumbnail, then progressively loads an original image.
6. Viewer navigation keeps a `ViewerSession` (items + index). Selection is synchronized
   when the viewer opens or moves. Slideshow uses one sleeping task and advances the
   same viewer every 5 seconds through photos only.

Key state:

- `model.items`, `model.totalCount`, `model.hasMore`, `model.currentScope`.
- `model.selection` is a set of `PhotoItem.stableKey`; `lastSelectedKey` supports
  shift-range selection.
- `model.viewer`, `viewerItem`, `viewerInfoVisible`, `viewerFilmstripVisible`.
- `model.inspectorVisible` is now rendered inside the detail pane, not as a system
  `.inspector`.
- `model.pendingDeleteItems`, `model.albumItemsToAdd`, `model.imageRetryToken`.

## Synology API contract

Authentication:

- `SYNO.API.Auth` with `session=webui`, `format=cookie`,
  `enable_syno_token=yes`.
- Requests use `Cookie: id=<sid>` (plus `_sid` where applicable) and
  `X-Syno-Token`.
- Session errors 106/107/119 trigger one fresh login/retry. After a NAS reboot a
  stale Shared Space folder request can also answer 803; treat it as a
  re-auth candidate, retry once, and only then report folder permission denied.
- Entry points are probed at `/webapi/entry.cgi` and `/photo/webapi/entry.cgi`.

Browsing:

- Items: `SYNO.FotoTeam.Browse.Item` v7.
- Folders: `SYNO.FotoTeam.Browse.Folder` v2.
- People: `SYNO.FotoTeam.Browse.Person` v1. Load only when the 人物 menu is
  clicked: `count` first (`show_more=true`, `show_hidden=false`), then `list`
  (`additional=["thumbnail"]`, `offset`/`limit=100`, `show_more=false`,
  `show_hidden=false`). The count supplies the total shown in the toolbar.
  `PeopleGalleryView` automatically requests the next list page (same params,
  `offset` increased by 100, no second `count`) when the last card appears, until
  the total is reached or a page is short/empty. `PhotoPerson.thumbnailCacheKey` comes from
  `data.list[].additional.thumbnail.cache_key`. Codes 102/103/105 are treated
  as an empty people list.
- Recently added: `SYNO.FotoTeam.Browse.RecentlyAdded` only (no timeline fallback).
- Favorites: `SYNO.FotoTeam.Browse.Item` v7 `set_favorite` / `favorite_only`
  and `additional:["favorite"]`; Photos 1.9.1 has no `SYNO.FotoTeam.Favorite` listing.
- Media filters use item list parameters; do not add unsupported `sort_by`.
- Team timeline `Browse.Item` responses have no `total`/`count`; keep paging based
  on page fullness and hide the toolbar count instead of showing the loaded count.
- Folder items request `sort_by=takentime` and `sort_direction=asc` (oldest first).

Images and video:

- Thumbnails/download/streaming use `additional.thumbnail.unit_id`, **not** the list
  item `id`, and API v2.
- Thumbnail GETs use the Photos web client route
  `/synofoto/api/v2/{t|p}/Thumbnail/get` with `id=<unitID>`, JSON-quoted `type`,
  `size`, and `cache_key`, and `SynoToken`; no `album_id`, `mode`, or `_sid`.
  `t` = team, `p` = personal. `owner_user_id == 0` means team for album items.
  Keep the old `entry.cgi` `SYNO.*.Thumbnail` request only as a remembered
  fallback for NAS versions without the web route.
- Person avatars use the same web route with `id=<personID>`,
  `type="person"`, the person's `additional.thumbnail.cache_key`, and **no
  `size`**; they always use the shared-space `t` route and do not use the legacy
  fallback. They go through `ThumbnailStore.image(for:space:)` so they share
  the cache, network gate and failure backoff.
- Sizes: `sm`, `m`, `xl`; prefetch and grid use `.medium`.
- Downloaded originals can be ZIP; `ZipExtractor` unwraps them.
- Video duration from the API is milliseconds; convert to seconds.
- Video playback prefers `SYNO.FotoTeam.Streaming`; fallback downloads the original
  to a temporary file and plays with AppKit `AVPlayerView`. Do not reintroduce
  SwiftUI `VideoPlayer`; it crashed with `_AVKit_SwiftUI` metadata failures.

Albums (personal/account-visible only):

- List: `SYNO.Foto.Browse.Album` v5.
- Create/add/remove items: `SYNO.Foto.Browse.NormalAlbum` v1 `create`,
  `add_item`, `delete_item`.
- Rename: `SYNO.Foto.Browse.Album` v1 `set_name` (try unquoted, then JSON-quoted).
- Delete: `SYNO.Foto.Browse.Album` v5 `delete` with an ID array.
- Add/remove item payloads have multiple accepted shapes across NAS versions. The
  service intentionally tries object entries (`{id,type}` with raw/photo/video type),
  then plain ID arrays, then an `ids` array. Preserve these fallbacks unless a real
  NAS proves a shape wrong.
- Album item add can fail when shared-space item IDs are not accepted by the
  personal album API. Surface the server error instead of hiding it.
- Album items come from one request: `SYNO.Foto.Browse.Item` v7 `list` with
  `album_id`, `sort_by="takentime"` and `sort_direction="asc"` (the string
  values are JSON-quoted in the web client's form body). Do not probe
  `SYNO.FotoTeam.Browse.Item` or `id` aliases, and do not validate the reply
  against a cached `item_count` before accepting it.
- Deleting an album deletes only the album, never the photos.
- Removing an item from an album only breaks the album association.

Deletion:

- Item delete: `SYNO.FotoTeam.Browse.Item` v7 `delete`, chunks of 500 IDs.
- There is no app-level “Recently Deleted.” DSM recycle bin behavior is determined
  by the share configuration; otherwise deletion is permanent. The confirmation
  dialog must say this.
- Never delete during automated tests; mock the API.

Error handling:

- `DSMServerError` includes `api` and `code`. 103 = unsupported/unavailable;
  120 = invalid parameter; 106/107/119 = auth. 803 is normally folder permission
  denied, but Photos can use it for a session invalidated by a NAS reboot, so
  `canRetryAfterReauthentication` triggers one fresh login/retry; a persistent
  803 is surfaced with a permission-specific message.
- `Host is down` / `NSURLErrorDomain -1004` in logs means the Mac cannot reach the
  NAS (sleep/Wi‑Fi/DSM down), not a stuck image loader.
- Authenticated requests treat DSM 106/107/119, folder 803, and HTTP 401/403 as
  session-expiry candidates: share one fresh login, then replay the request once.
  A web-thumbnail 403 first gets its normal route fallbacks; if every route fails
  it still reaches the outer re-login. Fallback loops must not start extra logins.
- Page load failures show `errorMessage`; viewer image failures show a retry state.
  Do not silently leave an infinite `ProgressView`.
- Image GETs (thumbnail/download) retry once on session errors 106/107/119 and 803 via
  `refreshSessionOrNotify()`. If the automatic re-login needs the user (bad
  password, OTP, disabled account), the service posts `.synologyLoginRequired`
  and `AppModel.handleLoginRequired` returns to the login screen with the error.
  Pure network failures must not sign the user out.
- `AppModel.recoverImagesAfterActivation()` clears the thumbnail failure backoff
  and bumps `imageRetryToken` when the app becomes active; keep it wired in
  `RootView` so grid and viewer images recover after an outage.

## Image cache and network behavior

`ThumbnailStore`:

- Memory: thumbnails 600 items / ~320 MB; originals 30 / ~384 MB.
- Disk: thumbnails 1.5 GB / 30 days; originals 4 GB / 14 days.
- LRU cleanup on init and every 50 writes.
- Cache key includes server namespace, space, item ID, capture time, Synology
  `cache_key`, and size. The capture time keeps same-filename/different-photo items
  from sharing a thumbnail cache entry.
- Person avatar keys include the namespace, space, person ID and the person
  list's thumbnail `cache_key`; they share the same memory/disk limits and gate.
- Global network gate: 6 concurrent image requests.
- Prefetch: up to 40 visible items, 4 concurrent, `.medium`.
- Failure backoff: 5s initial, exponential, capped at 60s. **A success clears all
  failures**, so the app recovers promptly after an outage.
- `clearFailures()` also runs on manual refresh.
- `AppModel.retryImages()` increments `imageRetryToken` and is used by the viewer's
  retry button and app-activation recovery. `RemoteThumbnail` keys its task on this
  token, so cells refetch after an outage.
- When adding a new image surface, make it participate in the retry token instead
  of caching a permanently blank state.

## UI invariants (important)

### Window chrome

- `MainLibraryView` is a `NavigationSplitView` with the app's sidebar.
- The window uses DeepSeek Harness-style vibrancy chrome: the sidebar is translucent
  glass over desktop vibrancy, while the detail canvas is opaque and dark. The dark
  detail canvas is `#151517` (`AppTheme.contentBackground` / `darkCanvas`).
- `WindowVibrancyConfigurator` makes the `NSWindow` non-opaque with a clear
  background and transparent titlebar; the SwiftUI toolbar background is hidden
  (`.toolbarBackground(.hidden, for: .windowToolbar)`). This lets the sidebar glass
  show behind the titlebar/traffic lights on the left, while the detail background
  extends under the titlebar on the right via `.ignoresSafeArea(.container, edges: .top)`.
  Do not re-add a visible toolbar background, an opaque root background, or an
  opaque window background: any of them blocks the behind-window vibrancy.
- The detail scroll views extend under the transparent toolbar (the safe area top
  is the toolbar height), so the detail `HStack` is `.clipped()` **before** the
  background modifier. This keeps scrolling photos/grid content from bleeding into
  the titlebar while the background still paints behind it. Do not remove that
  clip; retest scrolling after any toolbar/titlebar change.
- `LoginView` also applies `WindowVibrancyConfigurator`, hides the toolbar
  background and declares an empty `.toolbar { }` so the hero/form content extends
  under the titlebar and no lighter system titlebar material remains. Keep that
  combination when changing the login layout.
- The sidebar background is `SidebarGlassBackground` (`.sidebar` NSVisualEffectView
  with `.behindWindow`, a translucent tint, and subtle top/bottom washes). The
  footer uses the same background. Do not replace it with an opaque fill or plain
  `.thinMaterial`.
- The inspector is **inside the detail `HStack`** (fixed 322 pt), not SwiftUI
  `.inspector`. The system inspector column caused a vertical divider through the
  toolbar and a mismatched material. Do not reintroduce `.inspector`.
- A 1 px black divider (`Color.black.opacity(0.78)` dark / `0.12` light) spans the
  window below the toolbar. It is an overlay on `MainLibraryView`.
- Scrollbars are forced to overlay style by `ScrollChromeConfigurator`; preserve
  the Photos-like floating rounded thumb.
- Double-clicking a non-interactive toolbar/titlebar background calls
  `NSWindow.performZoom` (maximize, then restore). The `AppDelegate` local event
  monitor does this because the unified SwiftUI toolbar does not reliably honor
  the system titlebar double-click action. Hit-testing must exclude toolbar
  controls (`NSControl`, buttons, slider, window widgets); the
  monitor also consumes the handled mouse down/up so the system does not run a
  second titlebar action.

### Toolbar

- Back/forward are `.navigation` toolbar items.
- The title + zoom + info/export/filmstrip/more controls are one
  `.principal` `HStack`, centered in the **window**, not the detail pane.
- `SidebarWidthPreferenceKey` reports the actual sidebar width; the cluster is
  offset by `-sidebarWidth/2` when the sidebar is visible. If you change the toolbar
  layout, keep this compensation or the row drifts right again.
- Info/export/favorite/filmstrip/more actions live here; do not add a separate
  `查看器` menu or a viewer-local top bar.
- Fullscreen is `⌃⌘F`; close viewer is `Esc`.

### Viewer

- Inline in the detail area; no separate window.
- Full-screen automatically hides the sidebar and restores it on exit.
- Selecting any sidebar row exits the viewer so the corresponding list is shown.
  `AppModel.select` closes the viewer (also covers history/person navigation);
  rows additionally use `dismissViewerOnTap` because `List` does not write the
  selection binding when the already-selected row is clicked.
- Viewer background is `AppTheme.darkCanvas`; the viewer forces dark color
  scheme locally so the rest of the window/sidebar does not change.
- Viewer photos render through `HDRPhotoView` (an `NSImageView` with
  `preferredImageDynamicRange = .high`), not `Image(nsImage:)`. SwiftUI
  `.allowedDynamicRange(.high)` still tone-mapped NSImage-backed HDR originals to
  SDR. Also decode originals/large thumbnails through Core Image with
  `.expandToHDR: true` + `NSCIImageRep`; plain `NSImage(data:)` reads only the SDR
  base of an Apple HDR gain-map JPEG. Keep the image view's `hitTest` returning
  nil so zoom/pan/double-click gestures reach SwiftUI.
- Photo name/date/location live only in the info panel, not the viewer toolbar.
- Filmstrip is optional; viewer arrows and keyboard navigation use `ViewerSession`.
- Slideshow is photos-only and advances the normal viewer every 5 seconds via one
  sleeping task, not a polling timer. It starts from the current photo via the
  toolbar button or `P`, skips videos, and pauses/resumes with `P`. At the end of
  loaded items it calls `loadMore()` and continues; after the final page it stops
  and shows “幻灯片播放结束”. Closing the viewer cancels the task. It uses the
  normal viewer image path (`.large` thumbnail, then original), with no extra
  prefetch or dedicated cache.
- Viewer image loading:
  - Show a large `.large` thumbnail first.
  - Then load original.
  - On total failure show “照片加载失败” + “重试”; never an infinite spinner.
  - Retry calls `model.retryImages()`.
  - App activation retries a failed viewer image.

### Grid/sidebar

- Single click selects immediately. Do not use SwiftUI single/double tap
  disambiguation; `PhotoClickCatcher` is deliberate.
- The grid stays mounted underneath the inline viewer (`opacity`/hit-testing
  gated, not removed from the hierarchy). Removing `LibraryGridView` destroys the
  AppKit `NSScrollView` and resets the list to the top when Esc closes the viewer.
- Arrow keys move the single selection (←/→ one item, ↑/↓ one grid row) and scroll
  the selected item into view. Page Up/Down scroll the grid by 90% of the viewport
  without changing selection. `LibraryGridView` installs a `KeyDownMonitor` behind
  the grid and skips when a text field, control, or sidebar table is first responder.
  `ClickView` becomes first responder on mouse down so keys work right after clicking
  a photo. `GridScrollViewReader` captures the AppKit scroll view for page scrolling.
- Forward Delete (keyCode 117; the Del key or Fn-Delete on compact keyboards)
  opens the same delete confirmation as `⌘⌫` in both the grid and the inline
  viewer. Keep this in `KeyDownMonitor`, not as a bare menu shortcut, so Delete
  still edits text while a text field or another text control has focus.
- Discrete mouse-wheel scrolling in the grid is damped by `GridScrollViewReader`'s
  local scroll monitor (exponential ease-out, no overshoot). Precise trackpad events
  and their momentum must fall through to AppKit untouched; do not consume them.
  Only events whose hit-test lands inside the grid's scroll view may be consumed,
  so sidebar, inspector, viewer, and filmstrip scrolling keep native behavior.
- Pinned year/month section bars use `AppTheme.sectionHeaderTint`; dark mode is a
  step above the `#151517` canvas rather than the old lighter material tint.
- Selected cells use only a blue border. No top-left checkmark.
- No bottom selection bar; export/delete/album actions are in the toolbar or context
  menu.
- Sidebar icons are all `.secondary` gray through `SidebarIconLabelStyle`.
- Folder chevrons use `.buttonStyle(.plain)` + `.secondary`; `.borderless` inherits
  accent blue. Do not reintroduce the blue/gray mismatch.
- Folder rows rely on the List selection/tag for native highlight and sidebar
  keyboard navigation. The already-selected row gets an extra `onTapGesture`
  calling `AppModel.reselectCurrentFolder()`: `List` never writes the selection
  binding for a repeated click, so without this the click is silently ignored.
  Do not use `.selectionDisabled` or a manual selection background; that breaks
  the native highlight and keyboard navigation.
- Top-level menu rows use `MenuSidebarRow` for the same repeated-click reason:
  when already selected they call `AppModel.reselectCurrentMenu()`. Switching
  `configureScope` must clear `items` and set `isLoading` before the async
  request so the old scope's list never looks like the new scope's content.
- Folders are first-level by default with expandable nested children. Folder
  browsing is **non-recursive**: selecting a folder loads only its immediate
  child folders and its own photos; opening a child folder repeats that for the
  child. Show the immediate children as tiles above the photos in the main view.
  Do not reintroduce descendant traversal or eager fetching of nested folders.
- Albums appear above folders. The 人物 page is loaded on menu click with the
  count → list sequence, and cards use the `type="person"` thumbnail endpoint.
- The sidebar scroll bar overlay and translucency are intentional.
- The inspector reuses its thumbnail view across selections, so `RemoteThumbnail`
  must clear `image` when `itemKey` changes; otherwise the previous photo's
  thumbnail is left behind. Inspector action buttons (`InspectorAction`) use a
  background-fill hover highlight.

## Tests and verification

Run at minimum:

```bash
export TMPDIR="$PWD/.tmp"
export SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.tmp/modulecache"
export CLANG_MODULE_CACHE_PATH="$PWD/.tmp/clangcache"
swift test --disable-sandbox
```

For UI-visible changes:

1. `./scripts/build_app.sh release`
2. Open `build/MyPhotos.app --args --demo` for layout checks.
3. Check both windowed and full-screen; open/close the inspector; resize the sidebar.
4. For network/loading changes, test a failing request and the retry path.
5. If the user will run it, `./scripts/install.sh` and verify `/Applications`.
6. Update `README.md` and, if applicable, this file.

HTTP tests use `MockURLProtocol` and assert request API/version/params. When touching
the Synology layer:

- Add/adjust a test in `SynologyServiceHTTPTests`.
- Verify shared-space APIs use `SYNO.FotoTeam.*`.
- Verify thumbnail/download/streaming use `unit_id` + v2.
- Verify album add/remove/rename/delete request shapes.
- Do not make tests depend on a live NAS or mutate real data.

Current test count is 68 (62 core + 6 app). If you add tests, update the count
in `README.md` and the test section here.

## Packaging and release

- `scripts/build_app.sh` builds the SwiftPM product and assembles
  `build/MyPhotos.app` with `Resources/Info.plist`, icon, and SwiftPM resource
  bundles.
- `scripts/package.sh` writes `dist/MyPhotos-1.0.0.zip`.
- `scripts/install.sh` replaces `/Applications/MyPhotos.app`; this is required for
  Dock/Launchpad verification because old copies could otherwise run.
- Ad-hoc signing only; no notarization. First launch may need Gatekeeper approval.
- `build/`, `.build/`, `dist/`, and `.tmp/` are ignored.
- Keep version references (currently 1.0.0) consistent in scripts/README if bumped.

## Code style and constraints

- SwiftUI + Observation (`@Observable`); keep state mutations on the main actor.
- Use async/await; avoid detached work unless it is genuinely background.
- Avoid force unwraps and fatal errors in user paths.
- UI strings are Simplified Chinese; preserve user-visible wording unless asked.
- Dynamic colors should work in light/dark; viewer is intentionally dark.
- AppKit is acceptable and required for `NSSavePanel`, `NSAlert`, `AVPlayerView`, and
  scroll/titlebar introspection. Avoid replacing working AppKit solutions with
  SwiftUI equivalents that have known macOS bugs.
- Keep the dependency surface at zero unless there is a strong reason.
- When adding service operations, implement both `SynologyService` and `DemoService`
  (or throw an explicit `.unsupported` for demo) and update callers/tests.
- Do not commit generated build artifacts, secrets, or logged credentials.

## Known limitations / current scope

- No personal-space browsing; Shared Space only.
- Albums are personal/account-visible APIs; no shared-space album API in Photos 1.9.1.
- No upload, album cover editing, smart albums, share links, or shared-album
  passphrases.
- No multi-account simultaneous sessions.
- Album add of shared-space items can be rejected by DSM permissions; show the
  error rather than silently retrying forever.
- Deletion has no in-app trash; recovery depends on DSM recycle bin.
- API is unofficial; DSM/Photos updates may change methods, versions, or payloads.
- NAS sleep/network loss produces `Host is down`; the app now exposes retry/error
  states, but it cannot load while the host is unreachable.
- Release zip is arm64 by default; Intel builds must be produced from source.

## Definition of done

- [ ] `swift test --disable-sandbox` passes.
- [ ] `./scripts/build_app.sh release` succeeds.
- [ ] UI change verified in demo mode, including relevant full-screen/sidebar/inspector
      state.
- [ ] No real NAS data was mutated during testing.
- [ ] README/AGENTS updated for behavior, API, commands, or counts.
- [ ] If installed, `/Applications/MyPhotos.app` was replaced via `install.sh`.
- [ ] Final diff reviewed; no accidental `.build`, `dist`, `.tmp`, or secrets.
