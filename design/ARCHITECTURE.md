# DropPocket architecture

[Product design](DROPPOCKET.md) · [Implementation roadmap](ROADMAP.md)

DropPocket runs as one sandboxed macOS menu bar app. A single panel and a single ordered pocket serve the current task across windows. The project targets macOS 14 with Swift 6. It uses AppKit for native interaction, SwiftUI for presentation and XCTest for tests. The Xcode project, shared scheme and entitlements live in the repository.

## Running system at P5

```text
NSApplication (LSUIElement)
  └─ AppDelegate
       ├─ NSStatusItem → MenuStatus + toggleShelf
       ├─ ShelfControls → preferences + optional Carbon hot key
       ├─ EdgeController → temporary NSPanel + FileDropView
       └─ ShelfPanel (NSPanel)
            ├─ PocketStore → PocketItem → FileReference + FolderSizer
            │             ├─ PocketLibrary → PocketManifest + owned files
            │             └─ ZIPController → ZIPPlan → ZIPService
            ├─ NSOpenPanel and PreviewPanel (QLPreviewView)
            └─ FileDropView → NSHostingView<ShelfView>
                 ├─ Count badge and SettingsView
                 ├─ ReorderGrip → RowReorder
                 ├─ Thumbnail → QLThumbnailGenerator
                 └─ DragHandle.Source → file URL writers
```

The application retains its delegate for the duration of the event loop. The delegate owns both the status item and the reusable panel. An explicit status click converts the button bounds to global screen coordinates, centers the panel beneath it and clamps the frame to that screen's visible area. This works with displays whose origins are negative. The panel can take keyboard focus while the app remains a menu bar accessory. Escape and Hide Pocket order the panel out. Quit terminates the process.

The sandbox allows read and write access to user-selected locations for export. DropPocket creates read-only app-scoped bookmarks for Finder inputs. FileDropView reads file URLs, filters out unsupported items and rejects move-only or in-app sources. PocketStore queues batches in arrival order. FileReference inspects inputs off the main actor and balances each successful scope when the last reference is released. Repeated volume and inode pairs highlight existing rows. Separate files with the same name show parent labels.

Row and batch drag handles supply one NSURL writer per item, advertise copy only outside this app and keep the batch alive for the session. The destination owns any actual copy. Ending a drag leaves the pocket unchanged.

### Presentation and preferences

MenuStatus observes the count and ZIP phase. Only the count and progress percentage reach the template icon, tooltip and accessible status label. The first half of the ring tracks writing and the second half tracks verification. Idle status changes are observation-driven.

After a successful external copy the same window can shrink to an 82 × 38 pt count badge. The panel keeps its top edge and horizontal center. The badge stays a drop target. Reopening uses the existing store and clamps the expanded window to the current screen. Pin Open, an active ZIP, an unfinished import or export, a pending decision and a storage error all prevent collapse. A cancelled edge reveal restores the prior badge or expanded window.

ShelfControls persists the pin, edge, global shortcut and ZIP result preference in UserDefaults. The default ZIP choice is Ask Every Time. ZIPController snapshots the choice at the start of a job. It applies automatic choices only after verification and successful publication of the result with the inputs. Undo remains available.

### Selection, sorting and undo

Click selection commits on mouse-up. A drag that passes the movement threshold captures the current delivery batch instead. A selected row uses all selected IDs in pocket order. An unselected row uses only its own ID. The footer handle uses the selection or defaults to all rows. Shift selection uses a stable anchor, with a separate focus for Quick Look and arrow navigation.

Option-arrow keys move a temporary cursor independently of the saved selection. Option-Space toggles that row and Command-arrow keys move it. Explicit Paste Files reads only file URLs. Copy Files writes the same ordered URLs as the drag handle. A separate SwiftUI accessibility representation exposes names, sizes, selection, reorder, Locate and Remove actions independently of recycled drag views. The badge exposes only the count and reopen action. Focus announcements are scoped to the key shelf.

The grip starts a local move session containing only a private row type. The shelf verifies the in-process dragging source, projects the pointer into the scrollable list and maps it to a slot between rows. Removing a row shifts slots after that row by one. The store commits once on drop. Cancelling, hovering and dropping back in the same slot leave the undo history unchanged.

The last 50 content mutations keep in-memory snapshots of row references, selection, focus, range anchor and removal records. Each import batch uses one undo step. Metadata completion and selection changes do not consume steps. Only the current state survives quit. Purging a copy also removes its ID from all undo snapshots.

### File presentation

The picker and file drops share the import queue. FolderSizer serializes cancellable directory walks off the main actor. Each row reports logical bytes at measurement time, including hidden files and link sizes. The footer sums rows in the current scope, so overlapping folders and selected children can contribute twice. ZIPPlan computes the deduplicated input size for compression.

Quick Look generates thumbnails for visible rows with a system icon fallback. The preview panel presents the focused URL in a QLPreviewView. Shelf keyboard shortcuts are local to the panel. Only the opt-in global shortcut registers with the system.

The app uses local ad hoc signing and has no external dependencies. The remaining sections cover both current boundaries and planned capabilities. See the [roadmap](ROADMAP.md) for the distinction.

## Boundaries and ownership

| Area | Owns | Calls |
| --- | --- | --- |
| App | App lifetime, menu bar, preferences, composition of services | Native, Shelf, Pocket, Files |
| Native | Panel, screen coordinates, drag sessions, edge dwell, pasteboard negotiation | Pocket commands and file delivery services |
| Shelf | Rows, selection controls, progress, prompts, preview and recovery views | Pocket commands and native presentation hooks |
| Pocket | Ordered items, current selection, focus, undo records, active job and keep decisions | File services through narrow operations |
| Files | Bookmarks, staged files, manifest, previews, archive inspection and verification | Foundation, Quick Look and the chosen ZIP implementation |

Keep these as folders within one app target. Introduce Swift Package Manager dependencies only after a prototype qualifies them. Keep application logic independent of archive library types.

## Interaction state

Treat presentation, collection and archive work separately. A building archive must allow new drops.

| Concern | States and transitions |
| --- | --- |
| Panel | Hidden → visible on click or shortcut. During a supported drag, edge dwell → receiving. Exit before drop restores the prior presentation. Delivery may collapse an unpinned panel to a badge. |
| Import | Offered → materializing → ready or needs attention. A confirmed duplicate focuses the existing row. A partial copy cannot be delivered. |
| Delivery | Press → snapshot ready items in pocket order → copy offered → handoff or cancellation. Neither outcome removes rows or confirms an upload. |
| Archive | Idle → preflight → writing → verifying → awaiting choice → committed. Cancellation and errors retain inputs and discard only the job's incomplete output. |

**Focus policy.** The explicit menu action may make the panel key. Edge entry during an existing drag needs a separate show path that never activates the app or makes the panel key. Prove Finder → panel → Finder with a visible target before adding edge detection. Keep internal reordering on a dedicated handle with its own local pasteboard type. Advertise only copy for file delivery.

**Edge detection.** When enabled, EdgeController checks the dedicated drag pasteboard's change count every 100 ms. It checks for an offered file URL only on change. It never reads the general clipboard or imports from that poll. A new file drag arms a 16 pt strip on the pointer display's configured outer edge. Only AppKit drag entry starts the 250 ms dwell. Leaving the strip cancels the timer. A drop commits the reveal, while cancellation restores the previous shelf position or hides it. Turning the edge off cancels the watcher. The menu bar and an opt-in Control–Option–Command–P hot key are independent paths.

The desktop test driver produced pasteboard changes without global mouse events. Non-mouse drags get a one-second entry window. Actual dwell and handoff timing on other input devices still need testing.

## Model and isolation

- A `PocketItem` has a stable ID, display name, source, readiness and optional byte count. A saved row records an external bookmark or an owned UUID with a validated filename and directory flag. Detect repeated references using file identity when available.
- An observable `PocketStore` on the main actor owns ordered rows, selected IDs and a focused ID. Selection is always a subset of visible IDs. Derive delivery order by filtering rows, never by iterating a set. Reordering and removing rows leave originals alone.
- Represent a ZIP request as an immutable snapshot of its job ID, input IDs, order, source handles and original selection. Record source IDs on generated archives to detect repacking. Keep live selection separate from the snapshot.
- Resolve bookmarks, copy, inspect and compress away from the main actor. Pass immutable inputs to workers. Send progress and results back with the job ID. Ignore obsolete callbacks. Serialize manifest writes and keep blocking archive work off that writer.
- Start with one archive job. Allow collection and selection changes during the job. Hold input resources until completion. Defer destructive edits to active inputs or offer cancellation. Undo records refer to stable IDs, previous positions and selection so later arrivals survive.

## File lifetime and recovery

Use Foundation's Application Support URL inside the app container. Locate paths relative to a single owned root.

```text
DropPocket/
  manifest.json       schema version, ordered rows, owned file IDs and removal deadlines
  Items/<UUID>/       one completed file or folder per ID, including retained copies
  Staging/            incomplete imports and ZIP jobs in <UUID>.partial directories
  .lock               serializes writes and startup cleanup across processes
```

Resolve bookmarks without prompting or mounting a volume. Verify filesystem identity before accepting a resolved URL. Refresh stale bookmarks when possible. Preserve inaccessible rows for Locate or Remove, and retry on shelf opening and volume changes. A missing bookmark never authorizes reopening by filename. Quick Look thumbnails are disposable.

PocketStore coalesces changes and sends snapshots in order to the PocketLibrary actor. PocketLibrary checks for concurrent changes before atomically replacing the versioned Codable manifest. Normal quit drains queued imports, exports and writes. An unreadable or newer manifest puts the shelf in a temporary session and blocks writes to the library.

Add Local Copies finishes a staged copy before moving its directory into Items. Startup discards only recognized partial imports. A completed UUID directory with a single valid entry can be recovered if publication was interrupted. Unrecognized data stays untouched.

Recently Removed records the original position and a seven-day deadline in the manifest. The underlying file keeps its path so a browser can keep reading after a drag. Expiry runs on startup, shelf opening and hourly. Visible items and active transfers are protected. Early deletion requires confirmation. Deletion IDs are committed before files are removed, allowing interrupted cleanup to resume. Cleanup uses only app-owned UUIDs. Save a Copy stages an independent export in the chosen folder, preserving existing names and keeping exports outside Undo and cleanup.

## Archive transaction

1. Capture scope at click time. Resolve permissions and availability, check space, detect overlaps, handle hidden files and links, and allocate stable root names. Ask before reducing the scope. Never traverse links outside the selected tree.
2. Stream entries into a job-specific staging file. Report processed bytes, check cancellation between chunks and stop if a source changes.
3. Close and reopen the archive. Compare expected paths, sizes and entry integrity before publishing. A failed check leaves all inputs in place.
4. Persist the verified ZIP alongside its inputs before offering the choice. Closing the prompt or restarting at this point preserves both. Insert the ZIP above the first captured input and select it.
5. Keep ZIP Only removes just the captured rows. Undo restores their positions and selection while preserving unrelated arrivals and independent exports.

ZIPController manages one job on the main actor. It retains the request's input references while detached tasks inspect and stream. Collection and selection remain available. An incoming batch completes outside the frozen job. While a keep decision is pending, arrivals extend the undo snapshot so that undoing the ZIP keeps the new rows. Optional ZIP metadata on owned records stores input IDs for repacking and tracks whether an independent copy was saved. P3 records decode without these fields.

ZIPPlan traverses folders in stable order, omits links and Finder metadata and checks read access and cloud availability. Review lists hidden entries, excluded paths, renamed roots and overlaps. Filesystem stamps include device, inode, type, size, modification and change times. Each file opens with `O_NOFOLLOW` and the descriptor must match its inspected stamp. Free-space preflight budgets input bytes, a 1% margin and per-entry header space.

ZIPService isolates ZIPFoundation 0.9.21. It reads 128 KiB chunks with `pread`, reports progress by bytes and verifies the closed output with a new reader. Verification checks entry order, names, types, sizes, streamed lengths and CRCs. It never extracts files to disk. Metadata scales with entry count. Each in-progress ZIP holds a directory lock, allowing independent manifest updates and protecting it from startup cleanup. Cancellation or failure releases the staging directory. PocketLibrary moves a verified result into Items and persists both the result and inputs before the keep prompt.

## Verification

Use hosted XCTest for the status item, panel and store. Test filesystem operations under unique temporary roots with synthetic fixtures. Exercise manifest interruptions at publication boundaries and inject cancellation and failed verification. Real pointer drags, focus changes, Spaces, second displays and browser upload timing need hands-on checks. Track those separately in the [roadmap](ROADMAP.md).
