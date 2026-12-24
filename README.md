# DropPocket

A lightweight floating shelf for collecting, organizing, and sharing files on macOS.

**P5 · Everyday use · 0.5.0**

Click the menu bar pocket and drop files or folders from Finder. You can also choose **Add Files…** (⌘O). DropPocket saves read-only references, row order and selection on this Mac. Removing a row leaves the original file intact. Undo history lasts until you quit.

| Action | How |
| --- | --- |
| Select | Click a row, ⌘-click to toggle, Shift-click to extend a range, or press ⌘A. Use ⌥↑ or ⌥↓ to move focus independently and ⌥Space to toggle a row. ⇧⌘A clears the selection. |
| Navigate and preview | Use ↑ and ↓, with Shift to extend. Space, double-click or the eye button opens Quick Look for the focused item. Escape closes the preview first, then hides the shelf. |
| Reorder | Drag a row's left grip to the insertion line. Hold near the top or bottom to scroll. ⌘↑ and ⌘↓ move the focused row. |
| Copy and paste files | Copy files in Finder and press ⌘V in DropPocket. Press ⌘C to copy the current batch for pasting in Finder. DropPocket only reads the general clipboard when you choose Paste Files. |
| Deliver copies | Drag a selected row to deliver the selection in pocket order. Drag an unselected row for just that file. The blue handle delivers the selection or all items when nothing is selected. |
| Save a copy | Press ⌘S and choose a folder. This saves the selection or all items if nothing is selected. Name conflicts get a suffix such as ` (2)`. |
| Keep a local copy | Choose **… → Add Local Copies…** (⇧⌘O) to import independent copies of files or folders. These rows are marked **Temporary**. |
| Remove | Use × for one row, Delete for the selection or **… → Clear Pocket** for everything. |
| Undo | Click the curved arrow or press ⌘Z to undo an import, reorder, removal or clear, including the previous selection. |

### Keep the shelf within reach

Click the pin or press ⌘P to keep the shelf open for repeated drags. Otherwise an accepted copy collapses the shelf into an item count. Click the count or the menu bar icon to reopen the same rows and selection. Cancelled and rejected drags leave the shelf open. A browser may still be reading after a drop, so wait for upload confirmation before clearing.

Open **… → Settings…** (⌘,) for the drag edge, optional ⌃⌥⌘P shortcut, pin, ZIP result preference and keyboard reference. The menu bar shows an outlined pocket when empty, a filled pocket when populated and a progress ring during compression. It never displays filenames.

### Create a ZIP

1. Click **ZIP Selected** or **ZIP All** (⌘J). The arrow beside the button lets you include every row while keeping your selection. You can add more files or change the selection while the captured batch runs.
2. Review any name changes, overlaps or exclusions. Folder imports skip hidden items by default. **ZIP Options…** can include hidden items for this session. Links and Finder metadata inside folders stay out. If a generated ZIP and its sources are selected together, choose which to include.
3. Watch compression and verification progress. **Cancel** or Escape stops a running job. A failed job keeps the inputs and offers Retry.
4. By default, use **Edit** to rename the verified archive. **Keep ZIP Only** (⌘Return) replaces just the archived rows. **Keep Both** (Return) or closing the prompt keeps the inputs too. You can automate either choice in Settings. Press ⌘Z to undo either result.
5. The ZIP is selected for **Drag ZIP**, **Preview Contents** or **Save As…**. Save As writes a separate copy to a chosen folder. Exports survive Undo and Clear.

### Recover files

- **Access needed** keeps an unavailable Finder item in place. Reconnect the drive or choose **Locate…** to grant access or select a replacement. You can still deliver other rows by selecting them.
- **Recently Removed** keeps removed local copies for seven days. Open it from the **…** menu or the empty shelf to check expiry dates, restore a copy or permanently delete it. Visible items never expire. External references can be restored with Undo during the current session.
- **Clear Pocket** offers **Save Copies…** when the pocket contains local copies. The shelf keeps the batch if saving fails or is cancelled. An exported copy is independent of Undo and cleanup.

The manifest and local copies live in the sandbox's Application Support directory. If the manifest is unreadable or from a newer version, DropPocket opens a temporary session and preserves the saved data. P2 kept its rows in memory. Finish any pending P2 transfers before quitting to upgrade.

The bottom size follows the delivery scope. Folder sizes include hidden entries and count symbolic links without traversing them. A folder can be used while its size is being calculated. A failed measurement shows **Unknown**.

Hover a file drag on the chosen outer edge for about 250 ms. The optional **⌃⌥⌘P** shortcut opens the panel near the pointer.

## Run locally

Use a Mac with Xcode 16 or later, Swift 6 and the macOS SDK. Complete Xcode's first launch setup and select it as the active developer directory. The deployment target is macOS 14. Local builds use ad hoc signing and App Sandbox.

Open `DropPocket.xcodeproj`, select **DropPocket** and run **My Mac**, or use the repository root in Terminal.

```sh
make run
```

| Command | Result |
| --- | --- |
| `make build` | Build the Debug app under `build/DerivedData/Build/Products/Debug/`. |
| `make run` | Build and open the Debug app in the menu bar. |
| `make test` | Run hosted XCTest in a logged-in macOS desktop session. |
| `make test-relaunch` | Exercise recovery in two successive sandboxed test processes with a shared temporary fixture. |
| `make test-zip-profile` | Measure ZIP time, peak resident memory and cancellation on a 256 MiB file and 2,000 small files. |
| `make test-everyday-profile` | Measure menu readiness, idle CPU and peak memory during preview and compression in an isolated Debug test host. |
| `make check` | Lint project and entitlements, run tests with Swift warnings treated as errors and verify the test host signature. |
| `make clean` | Clean Xcode build products. Previously packaged images remain in `build/`. |
| `make release` | Build and verify the locally signed Release app. |
| `make dmg` | Package and verify `build/DropPocket.dmg` for local use. Distribution signing and notarization are pending. |

The shared scheme uses Xcode's synchronized source folders. Add app sources under `DropPocket/` and tests under `DropPocketTests/`. Swift Package Manager resolves ZIPFoundation 0.9.21 from the shared `Package.resolved` on first build.

## Design and development

- [Product design and acceptance criteria](design/DROPPOCKET.md)
- [Native architecture and data lifecycle](design/ARCHITECTURE.md)
- [Milestones and manual test matrix](design/ROADMAP.md)

[MIT license](LICENSE)
