> [!IMPORTANT]
> **Y900 / 8E (SM8750) project features** — maintained by [KIDult2226](https://github.com/KIDult2226) · part of the [Y900 / TB522FU Linux porting hub](https://github.com/KIDult2226/y900-porting).
>
> **通用 / Universal**
> - Floating, movable Dux clipboard sidebar built on DMS's existing clipboard: text, HTML, files and images; pin/delete/search, copy/paste, real MIME drag-out and drop-in, aspect-fitted image cards, edge handle/peek, bar/dock popout, Dux theme tokens, settings and IPC; no new clipboard daemon, database or history format.
> - Touch drag arbitration with Dux Files ghost preview; works on any layer-shell compositor (no niri-specific trusted-input capability required).
>
> **Y900 / 8E (SM8750) 专用 / specific**
> - Integrated with the Y900 niri + Dux Shell 3x touch workflow; right-edge transfer-shelf peek/drop is used by Y900 Dux Files.
>
> **Branch**: `main` (`dc5c344`) · **Distribution**: copy/symlink into `~/.config/dms/plugins/transferShelf` and enable in Settings → Plugins; no standalone package release.

---

# Transfer Shelf (`transferShelf`)

A light Dux composite plugin: a floating, movable clipboard sidebar backed by the **built-in DMS clipboard**. It lists text, HTML, files (`text/uri-list`) and images; pins/deletes/searches history; copies and optionally sends the paste keystroke; drags entries out with real MIME payloads; and accepts dropped text, HTML, files/URIs and images (normal or pinned drop zone).

No new clipboard daemon, database, or history format is introduced. No `cliphist` / `whist` / `wl-copy` legacy paths are used.

## Files

| File | Purpose |
| --- | --- |
| `plugin.json` | Composite manifest: daemon + widget + settings, id `transferShelf`, requires DMS ≥ 2.0.0, permissions `settings_read`, `settings_write`, `process` |
| `TransferShelfDaemon.qml` | Per-screen `PanelWindow` instances (full-output transparent layer-shell overlay), IPC (`transferShelf`), shared open/active-screen/collapsed state via `PluginService` global vars |
| `TransferShelfPanel.qml` | Sidebar UI, input mask/blur region, position persist/clamp, clipboard data layer, drag-out, drop-in, image thumbnail queue |
| `TransferShelfEntry.qml` | Entry row: text/file row or full-aspect image card (true ratio, height cap, filename + metadata below), copy/pin/delete buttons, click copy(+paste), 250 ms long-press drag-out with a visible ghost once armed |
| `TransferShelfDragPrep.qml` | Shared drag payload prefetch: starts image export + entry read during the long press, caches the result for the panel/popup, and discards it on cancel |
| `TransferShelfIconButton.qml` | Small Dux-token icon button |
| `TransferShelfWidget.qml` | Bar/dock clipboard pill: opens the Transfer Shelf as an anchored DPopout (down from a top bar, up from a bottom dock/icon bar) using the standard popout animation |
| `TransferShelfPopup.qml` | Transfer Shelf popup content: search, Pinned/Recents tabs, aspect-fitted image cards, copy/paste, pin/delete, drag-out and drop-in shown inside the widget's `PluginPopout` |
| `TransferShelfSettings.qml` | Plugin settings UI |
| `transfer-logic.js` | Pure logic (entry normalization, MIME drag/drop planning, limits, base64/UTF-8, position math) used by QML and Node tests |
| `tests/` | Node unit tests, QML JS loader, `qmllint` check script |

## Install / enable

This repository is the plugin directory. Copy/symlink it into the DMS plugins directory and enable it in **Settings → Plugins**:

```bash
# copy (example)
cp -r /home/kidult226/projects/dux-transfer-shelf ~/.config/dms/plugins/transferShelf
# or symlink while developing
ln -s /home/kidult226/projects/dux-transfer-shelf ~/.config/dms/plugins/transferShelf
```

Then enable **Transfer Shelf** in **Settings → Plugins** (composite plugins are not auto-loaded). Add the bar pill from the DankBar widget picker if desired. The daemon loads the panels; no restart of DMS is required when using the plugin manager, but a shell relogin is the safe fallback after first install.

The plugin reads DMS's existing clipboard settings (you already configured `maxHistory=100`, `maxEntrySize=52428800` = 50 MiB). `maxPinned` remains whatever the DMS clipboard config says (default 25); the backend error is parsed and shown localized (English/Chinese) as the pinned-entry limit `N`.

By default a **screen-edge swipe handle** is shown while the shelf is closed or collapsed, so the shelf can be summoned without adding the bar pill. Its **side** (Follow shelf side / Left / Right), **vertical position** (0% top, 50% center, 100% bottom), edge offset (default 0 = flush with the physical edge, configurable up to 64 px), thickness/width (12–64 px), length/height (48–320 px), color and opacity are configurable in plugin settings; changing settings opens the real shelf card and handle live with a size/margin badge, plus a scaled preview in the settings page. The handle sits at the configured side and vertical position and relies on the Overlay layer taking priority over touchscreen edge gestures (niri must route edge touches through top/overlay layer input regions). Click or swipe inward to open; during a swipe the handle and shelf preview follow the furthest inward distance reached (with a short eased motion) so finger tremor or the coordinate jump on lift cannot retract and re-expand the preview, snap back when released below threshold or interrupted by a canceled pointer, and open when released past threshold. Opening from a pinned Left/Right handle aligns the shelf card to that side. The bar pill uses the standard DMS plugin pill content, so it stays aligned with neighboring bar widgets.

During an external drag announced via `dms ipc call transferShelf dragBegin` (Dux Files does this automatically), the shelf peeks from the screen edge as a half-hidden strip with a “Drop here” hint. Dragging into the strip expands the full shelf; leaving collapses back to the peek, and dropping keeps the shelf open with the stored entry. `dragEnd` clears the peek if the drag is canceled.

## niri layer rule (blur)

The panel uses the stable layer namespace `dms-transferShelf-panel` on the overlay layer with `exclusionMode: Ignore`. The input mask covers only the expanded sidebar card (or the collapsed edge handle) and `BackgroundEffect.blurRegion` covers only the sidebar card rectangle. To let niri blur this layer:

```kdl
layer-rule {
    match namespace="^dms-transferShelf-panel$"
    background-effect {
        blur true
    }
}
```

The screen-edge handle is drawn on the same layer surface (`dms-transferShelf-panel`, overlay layer, `ExclusionMode.Ignore`, `keyboardFocus: None` in normal use); it does not create a separate layer/namespace, so any niri edge-hot-zone exception or blur rule matches this namespace and its input region (only the handle/card rectangles are masked).

If your niri config uses the older `layer-rule` syntax or a compositor without `ext-background-effect-v1`, blur simply stays off; the sidebar remains usable.

## IPC

Target `transferShelf` (via `dms ipc call`):

```bash
dms ipc call transferShelf open       # open on the focused screen
dms ipc call transferShelf close      # close
dms ipc call transferShelf toggle     # toggle
dms ipc call transferShelf collapse   # collapse to edge handle
dms ipc call transferShelf expand     # expand from collapsed handle
dms ipc call transferShelf dragBegin  # show half-hidden edge peek during an external drag
dms ipc call transferShelf dragEnd    # clear external drag peek / close auto-opened shelf
dms ipc call transferShelf state      # JSON: open, activeScreen, collapsed, preview, externalDrag, screens
```

The widget pill opens the **Transfer Shelf popup** from any bar or dock host: clicking anchors its `PluginPopout` to the widget's real position and uses the standard DPopout animation (a top-bar widget drops down below the bar; a bottom dock or icon bar opens upward; side bars open sideways). The popup shows the same Transfer Shelf identity and tools as the sidebar — heading “Transfer Shelf / 中转站”, search, Pinned/Recents tabs, image cards with filenames/metadata, copy/paste on entry click, pin/unpin/delete actions, drag-out, and drop-in — rather than the separate built-in DMS Clipboard History popup. Clicking the widget again or clicking outside closes it; the sidebar `open` state stays unchanged. Its positioning call clears the host's `widgetExpansion` flag so DMS's bar-oriented natural anchor cannot re-target a dock popup to the primary bar. The side overlay shelf is still opened via IPC, the screen-edge handle, or its shortcut. `open` remains active on the screen where it was opened; switching active screen while closed is done by the next `open` or edge-handle interaction.

Image entries (raw clipboard images and image file URIs) render as full-width cards with their true natural aspect ratio, never cropped or enlarged; the filename is shown below the image with size/MIME/dimensions. Raw clipboard images have no original filename in DMS, so they use a stable fallback such as `image-258x129.png`; file images keep their actual name (`photo test.png`). Tall images scale down to the **Image max height** setting (default 180 logical px, 60–400) while keeping their ratio; wide images are also bounded by the card width.

## Keyboard / mouse / touch usage

- **Open/close**: the side overlay uses IPC, edge handle (click or swipe inward), or the header collapse button; the bar/dock widget opens the separate Transfer Shelf popup anchored to the clicked icon. The shelf card slides/scales/fades on open and close; the edge handle fades into the shelf while pulled and snaps back if interrupted.
- **Finger hide (mirrors reveal)**: with the shelf open, swipe the whole card outward toward its screen edge — right swipe for a right-side/right-half shelf, left swipe for a left-side/left-half shelf. The card follows the finger one-to-one up to 132 px (or 42% of card width), fading and scaling down along the same curve as the edge-handle reveal. Releasing past the hide threshold (or with an outward flick) finishes the finger hide and collapses to the edge handle; pulling back cancels and snaps open. Vertical list scrolls, taps, header repositioning, entry long-press drags and the search field are not hijacked.
- **Move**: drag the header (title/drag-indicator area) with mouse or touch. Position is clamped to the screen and persisted per screen as normalized coordinates (`position.<screenName>` via `PluginService.savePluginData`), so it survives resolution changes. On login-session output geometry/scale/orientation changes and when plugin settings finish loading, the card re-derives its coordinates from the saved normalized position instead of clamping stale coordinates from the previous screen geometry.
- **Long-press feedback**: holding an entry with mouse or touch shows a progress bar and lift/glow feedback; at the threshold the entry's drag ghost (image thumbnail, text pill, or file pill) appears above the finger and follows small finger movement so it is clear dragging is armed. Following Dux Files' touch arbitration, an unarmed gesture stays with the list Flickable for normal scrolling; once the TapHandler long press arms the entry, a DragHandler with a 3 logical-px threshold takes over below the Flickable's ~10-px threshold, so slow 2–3 px finger steps do not cancel the ghost. Moving the finger then hands off to the native drag; releasing without moving cancels and hides the ghost. The long-press duration is configurable.
- **Search**: click the search icon; the search session temporarily switches the layer to `WlrKeyboardFocus.Exclusive` so niri focuses the mapped surface immediately (a mapped layer switching None -> OnDemand does not get focus until another press). While searching, the layer mask becomes full-output and an outside click closes the search, restoring app focus. Escape closes/clears search; Enter refreshes. Normal mode is `WlrKeyboardFocus.None`, so clicking/copying entries does not steal the focused application's keyboard. Focus is released before sending the paste keystroke, and pasting is skipped when copy-only is enabled or when the backend reports paste support unavailable.
- **Click entry**: `clipboard.copyEntry` then `ClipboardService.sendPasteKeystroke()` (Ctrl+V, terminal uses Ctrl+Shift+V via DMS) unless **Copy only** is on. Action buttons on each row: pin/unpin, copy-only, delete. Pin limit errors from the DMS backend are shown clearly.
- **Drag out**: hold an entry for 250 ms (configurable) with mouse or touch, then drag. A thumb/text ghost follows the pointer; only `Qt.CopyAction` is offered. Payloads:
  - text/HTML: `text/plain`, `text/plain;charset=utf-8`, and `text/html` when present (HTML may be primary or `altData` from the DMS entry);
  - files: `text/uri-list`, `x-special/gnome-copied-files` (`copy` only), and `application/vnd.portal.filetransfer` from `clipboard.exportEntryFile`;
  - images: the exported temp file URI payload plus raw `image/<mime>` bytes (ArrayBuffer decoded from `getEntry` base64) while the entry size is ≤ **Raw image drag limit** (default 16 MiB). Larger images drag as files only and report why.
- **Drop in**: drop onto the sidebar to store; drop onto the **Pinned** tab zone (or while the Pinned tab is active) to store and pin. Hovering an external text/file/image drag over the sidebar shows an animated drop overlay and badge; dragging onto the closed/collapsed edge handle highlights it, spring-opens the shelf, and dropping directly on the handle stores immediately. Accepted: text/plain (+utf8), text/html, text/uri-list/URLs, image/png and other `image/*` via `getDataAsString` / `getDataAsArrayBuffer`.
  - pinned drops (text, HTML, URI-list/local files, raw images) all use the single `clipboard.storePinned` request with `{data: <RFC 4648 standard base64>, mimeType: <original MIME>}`. The backend stores the pinned entry without changing the current system clipboard, returns `{id: positive integer, pinned: true}` (validated before reporting success), returns the same ID for an identical MIME+bytes repeat even when full, and keeps different MIME types distinct. Capacity errors (`maximum pinned entries reached (N)`) and unsupported-backend errors are shown localized; there is no pin-newest fallback.
  - non-pinned text/HTML/URI-list without local files → `clipboard.store`;
  - non-pinned local file URIs → `clipboard.copyFile` with `cut:false` (copy only); a dropped local file path is kept as a `text/uri-list` URI (including CRLF separators), not converted into raw image bytes;
  - non-pinned raw image (no file URI) → `dms cl copy -t <mime>` with the original bytes on stdin (base64-decoded by the pipe, so zero/non-ASCII bytes are preserved);
  - 50 MiB guard matches DMS `maxEntrySize` (raw bytes; base64 at the limit is larger than 64 MiB; the DMS server's IPC `MaxLineSize` is 96 MiB and `sendRequest` gets a 120 s timeout for the reply); over-limit payloads show an error and are not stored. `Qt.btoa(ArrayBuffer)` is used for base64 when available (its Qt result is an ASCII `ArrayBuffer` of base64 bytes, converted in chunks), with a Node-compatible pure-JS fallback.

## Keyboard focus choice / Niri trusted input

`virtualKeyboard` uses `NiriTrustedInput.qml` because it must keep the *application's* text focus while injecting keys. Transfer Shelf does not type into the application: in normal mode it uses `WlrKeyboardFocus.None` (so app focus is untouched), and only during the explicit search session switches to `WlrKeyboardFocus.Exclusive` (full-output mask + outside click to close). Therefore no trusted-input-layer IPC is needed and the plugin works on any layer-shell compositor; no extra niri fork capability is required.

## Settings

Stored in plugin settings (`PluginService` / `settings.json`):

- **Sidebar width** (default 360 px, 260–640)
- **Sidebar height** (default 600 px, 320–1000)
- **Screen margin** (default 16 px, 0–64)
- **Copy only** (default off) — never send paste keystroke
- **Drag long-press threshold** (default 250 ms, 150–700)
- **Raw image drag limit** (default 16 MiB, 1–50 MiB)
- **Image max height** (default 180 px, 60–400 px) — caps image card preview height while preserving the true aspect ratio; filename and metadata sit below the image
- **Edge handle color** (default: follow live theme/matugen `Theme.primary`; turn off **Follow theme color** to use a fixed color)
- **Edge handle opacity** (default 85%)
- **Transparent handle in fullscreen** (default on) — while a fullscreen window is active on the screen, the edge handle smoothly fades to 100% transparency (0 opacity) so it does not obstruct content, briefly previews during the confirmation window, restores full opacity on drop hover, and eases back to the **Edge handle opacity** setting when fullscreen ends (instant when reduce-motion is on)
- **Require double swipe in fullscreen** (default on) — while a fullscreen window is active, opening the shelf from the edge handle requires two inward swipes within 2 seconds (matching niri's fullscreen double-swipe overview gesture); the first swipe displays a gesture OSD notification (`Swipe right again to open Transfer Shelf` / `Swipe left again to open Transfer Shelf`, falling back to toast if unavailable), and single taps on the invisible handle are disabled

## Data layer / API used

Built-in DMS clipboard requests only (`DMSService.sendRequest`):

- `clipboard.search` (`pinned`, `query`, `limit`, `offset`, `type`) — recents + pinned lists
- `clipboard.getState` + `clipboard` subscription — counts refresh; subscription added via `DMSService.addSubscription("clipboard")`
- `clipboard.getEntry` — on-demand full entry (text/HTML drag, raw image bytes within limit)
- `clipboard.exportEntryFile` — lazy image thumbnails/drag files/portal key
- `clipboard.copyEntry`, `clipboard.pinEntry`, `clipboard.unpinEntry`, `clipboard.deleteEntry`
- `clipboard.store`, `clipboard.storePinned`, `clipboard.copyFile`
- `clipboard.pasteSupported` and `ClipboardService.sendPasteKeystroke()` (`clipboard.sendPaste`)

Images are never bulk-decoded from base64 JSON: thumbnails use `exportEntryFile` temp-file URLs with at most 2 concurrent requests; base64 is decoded only on demand for one dragged image within the raw-size threshold.

## Tests / validation

```bash
cd /home/kidult226/projects/dux-transfer-shelf
node --test tests/transfer-logic.test.mjs
bash tests/lint-qml.sh
```

The lint script uses the same Quickshell VFS/import paths that DMS uses (`.qmlls.ini` of the local Dux checkout). If the VFS is absent, it warns and falls back to the installed `/usr/share/dux-qt-base/qml` and Qt QML paths. `qmllint` reports one baseline warning for `PanelWindow` ("Type PanelWindow is not creatable") because Quickshell's qmltypes marks the C++ wrapper non-creatable for static tooling; the same pattern is used by in-tree Dux panels and `virtualKeyboard`.

Tests cover manifest/component wiring, absence of legacy clipboard backends, entry normalization, 50 MiB limits, base64/UTF-8 round trips (including Qt.btoa binary semantics and Node parity), drag MIME planning (text/html/files/images + raw threshold), URI list/path parsing, drop priority/limits, unified `storePinned` request building and strict response validation (duplicate IDs, missing pinned/id, pinned-limit and unsupported-backend errors), and position clamping/normalization.

## Known limits / risks

- **X11 drag targets** require the `xwayland-satellite` XDND bridge (Wayland data-device drags do not reach X11 windows otherwise).
- **Android / remote drag** is not implemented; this is a host-side Dux plugin using DMS clipboard history.
- **Clipboard backend is DMS built-in only** (no cliphist/whist fallback). If the DMS clipboard capability is absent or tracking is disabled, the shelf shows an unavailable/error message.
- **HTML storage depends on the DMS backend**: the built-in clipboard stores one primary MIME per entry (plus an alternate text MIME for images). `text/html` is shown/dragged when the entry's `mimeType` is `text/html` or its `altMimeType` is `text/html`; when an app offers both `text/plain` and `text/html`, DMS may keep only the preferred plain text.
- **50 MiB `maxEntrySize`**: DMS enforces this on store/import; the plugin also guards before sending. Text/base64 payloads near the limit are large JSON socket messages and may pause briefly while serializing.
- **Raw image drag bytes** are decoded synchronously in QML JS on the UI thread for a single image up to the configured limit (default 16 MiB). Raise the limit with care.
- **Pinned drops** rely on the DMS `clipboard.storePinned` method; older backends without it return an error that is shown to the user (no fallback to pinning the newest unpinned entry).
- **`dms cl copy -t <mime>`** is used only for non-pinned raw image drops via `Process` with stdin; if the `dms` CLI is unavailable in the shell's `PATH`, those drops fail with the process exit error (text/files/pinned drops use the socket).
- **Per-screen active window**: only one screen hosts the open shelf at a time (the focused screen when opened); each screen has its own saved normalized position.
- Not yet validated on a live device/session from this workspace (no DMS restart, no running-session config changes, no device connection were performed here); validation performed: Node tests + `qmllint`.
