# DropPocket

A lightweight floating shelf for collecting, organizing, and sharing files on macOS.

**P2 · Pocket management · 0.2.0**

Click the menu bar pocket and drop files or folders from Finder. You can also choose **Add Files…** (⌘O). The shelf keeps read-only references in memory. Quit ends the session, including its undo history. Removing a row leaves the original file intact.

| Action | How |
| --- | --- |
| Select | Click a row, ⌘-click to toggle, Shift-click to extend a range, or press ⌘A. Click empty space or the selection count to clear. |
| Navigate and preview | Use ↑ and ↓, with Shift to extend. Space, double-click or the eye button opens Quick Look for the focused item. Escape closes the preview first, then hides the shelf. |
| Reorder | Drag a row's left grip to the insertion line. Hold near the top or bottom to scroll. |
| Deliver copies | Drag a selected row to deliver the selection in pocket order. Drag an unselected row for just that file. The blue handle delivers the selection or all items when nothing is selected. |
| Remove | Use × for one row, Delete for the selection or **… → Clear Pocket** for everything. |
| Undo | Click the curved arrow or press ⌘Z to undo an import, reorder, removal or clear, including the previous selection. |

The bottom size follows the delivery scope. Folder sizes include hidden entries and count symbolic links without traversing them. A folder can be used while its size is being calculated. A failed measurement shows **Unknown**.

Use **… → Open at Edge** for Right, Left or Off. Hover a file drag on the outer edge for about 250 ms. The optional **⌃⌥⌘P** shortcut toggles the panel near the pointer.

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
| `make check` | Lint project and entitlements, run tests with Swift warnings treated as errors and verify the test host signature. |
| `make clean` | Clean Xcode build products. Previously packaged images remain in `build/`. |
| `make release` | Build and verify the locally signed Release app. |
| `make dmg` | Package and verify `build/DropPocket.dmg` for local use. Distribution signing and notarization are pending. |

The shared scheme uses Xcode's synchronized source folders. Add app sources under `DropPocket/` and tests under `DropPocketTests/`. The project has no third-party dependencies at P2.

## Design and development

- [Product design and acceptance criteria](design/DROPPOCKET.md)
- [Native architecture and data lifecycle](design/ARCHITECTURE.md)
- [Milestones and manual test matrix](design/ROADMAP.md)

[MIT license](LICENSE)
