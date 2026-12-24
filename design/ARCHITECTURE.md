# DropPocket architecture

[Product design](DROPPOCKET.md) · [Implementation roadmap](ROADMAP.md)

DropPocket runs as one sandboxed macOS menu bar app. A single panel and a single ordered pocket serve the current task across windows. The project targets macOS 14 with Swift 6. It uses AppKit for native interaction, SwiftUI for presentation and XCTest for tests. The Xcode project, shared scheme and entitlements live in the repository.

## Running system at P2

```text
NSApplication (LSUIElement)
  └─ AppDelegate
       ├─ NSStatusItem → toggleShelf
       ├─ ShelfControls → optional Carbon hot key
       ├─ EdgeController → temporary NSPanel + FileDropView
       └─ ShelfPanel (NSPanel)
            ├─ PocketStore → PocketItem → FileReference + FolderSizer
            ├─ NSOpenPanel and PreviewPanel (QLPreviewView)
            └─ FileDropView → NSHostingView<ShelfView>
                 ├─ ReorderGrip → RowReorder
                 ├─ Thumbnail → QLThumbnailGenerator
                 └─ DragHandle.Source → file URL writers
```

The application retains its delegate for the duration of the event loop. The delegate owns both the status item and the reusable panel. An explicit status click converts the button bounds to global screen coordinates, centers the panel beneath it and clamps the frame to that screen's visible area. This works with displays whose origins are negative. The panel can take keyboard focus while the app remains a menu bar accessory. Escape and Hide Pocket order the panel out. Quit terminates the process.

The sandbox grants read-only access to user-selected files. On a drop, FileDropView reads file URLs, filters out unsupported items and rejects move-only or in-app sources. PocketStore queues batches in arrival order. FileReference checks readability and filesystem identity off the main actor. It holds successful security scopes until the last reference is released. The session keeps no permanent file copies or bookmarks. Repeated device and inode pairs highlight existing rows. Separate files with the same name show parent labels.

Row and batch drag handles supply one NSURL writer per item, advertise copy only outside this app and keep the batch alive for the session. The destination owns any actual copy. Ending a drag leaves the pocket unchanged.

### Selection, sorting and undo

Click selection commits on mouse-up. A drag that passes the movement threshold captures the current delivery batch instead. A selected row uses all selected IDs in pocket order. An unselected row uses only its own ID. The footer handle uses the selection or defaults to all rows. Shift selection uses a stable anchor, with a separate focus for Quick Look and arrow navigation.

The grip starts a local move session containing only a private row type. The shelf verifies the in-process dragging source, projects the pointer into the scrollable list and maps it to a slot between rows. Removing a row shifts slots after that row by one. The store commits once on drop. Cancelling, hovering and dropping back in the same slot leave the undo history unchanged.

The last 50 content mutations keep in-memory snapshots of row references, selection, focus and range anchor. This retains access to recently removed items without copying file contents. Each import batch uses one undo step. Metadata completion and selection changes do not consume steps. Persistent recovery is planned for P3.

### File presentation

The picker and file drops share the import queue. FolderSizer serializes cancellable directory walks off the main actor. Each row reports logical bytes at measurement time, including hidden files and link sizes. The footer sums rows in the current scope, so overlapping folders and selected children can contribute twice. The ZIP inspection in P4 will compute its own deduplicated scope.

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

- A `PocketItem` has a stable ID, display name, source, readiness and optional byte count. P2 holds a live external reference. P3 will persist an external bookmark or an app-owned relative path with a content kind. Treat display names as labels only. Detect repeated references using file identity when available.
- An observable `PocketStore` on the main actor owns ordered rows, selected IDs and a focused ID. Selection is always a subset of visible IDs. Derive delivery order by filtering rows, never by iterating a set. Reordering and removing rows leave originals alone.
- Represent a ZIP request as an immutable snapshot of its job ID, input IDs, order, source handles and original selection. Record source IDs on generated archives to detect repacking. Keep live selection separate from the snapshot.
- Resolve bookmarks, copy, inspect and compress away from the main actor. Pass immutable inputs to workers. Send progress and results back with the job ID. Ignore obsolete callbacks. Serialize manifest writes and keep blocking archive work off that writer.
- Start with one archive job. Allow collection and selection changes during the job. Hold input resources until completion. Defer destructive edits to active inputs or offer cancellation. Undo records refer to stable IDs, previous positions and selection so later arrivals survive.

## File lifetime and recovery

Use Foundation's Application Support URL inside the app container. Locate paths relative to a single owned root.

```text
DropPocket/
  manifest.json       schema version, ordered rows, owned file IDs and removal deadlines
  Items/              finished imports
  Archives/           verified ZIPs
  RecentlyRemoved/    retained local copies
  Staging/            incomplete jobs, one directory per job ID
```

Put disposable thumbnails in Caches. Never resolve a user path as a cleanup target. Acquire security-scoped access for the smallest useful interval and balance each successful start with a stop. On relaunch, refresh stale bookmarks when possible. Preserve inaccessible rows with Locate and Remove. P1 requests user-selected read-only access. Add bookmark entitlements in P3 as needed.

Commit the versioned Codable manifest atomically. Finish writing new content before publishing a reference to it. For moves between owned directories, use stable file IDs so startup can reconcile a move interrupted before the manifest commit. Preserve unrecognized complete files for recovery. On unreadable or newer manifests, surface the issue and avoid replacing saved state with an empty pocket.

Removal drops external references from view and retains owned files for seven days by default. Undo restores the same IDs, order and selection. Never expire visible items or purge active transfers. Keep generated files available after a drag because a browser may read them later. Save As writes an independent copy, outside undo and cleanup.

## Archive transaction

1. Capture scope at click time. Resolve permissions and availability, check space, detect overlaps, handle hidden files and links, and allocate stable root names. Ask before reducing the scope. Never traverse links outside the selected tree.
2. Stream entries into a job-specific staging file. Report processed bytes, check cancellation between chunks and stop if a source changes.
3. Close and reopen the archive. Compare expected paths, sizes and entry integrity before publishing. A failed check leaves all inputs in place.
4. Persist the verified ZIP alongside its inputs before offering the choice. Closing the prompt or restarting at this point preserves both. Insert the ZIP above the first captured input and select it.
5. Keep ZIP Only removes just the captured rows. Undo restores their positions and selection while preserving unrelated arrivals and independent exports.

Evaluate ZIPFoundation behind the archive service with Unicode, duplicate names, many tiny files, bounded memory, cancellation and corrupted output. Record test evidence before pinning a package version.

## Verification

Use hosted XCTest for the status item, panel and store. Test filesystem operations under unique temporary roots with synthetic fixtures. Exercise manifest interruptions at publication boundaries and inject cancellation and failed verification. Real pointer drags, focus changes, Spaces, second displays and browser upload timing need hands-on checks. Track those separately in the [roadmap](ROADMAP.md).
