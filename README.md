# DropPocket

A lightweight floating shelf for collecting, organizing, and sharing files on macOS.

**P1 · Drag prototype.** The shelf accepts local file and folder references. Pocket contents live in memory and disappear when the app quits. Files on disk stay where they are. Persistence and ZIP are planned.

1. Click the pocket outline in the menu bar and drag one or more files from Finder into the panel. Keep the panel open to collect from multiple folders.
2. Drag a filename for one file or the **Drag All** handle for the whole batch. The app offers copies and keeps the rows available. The × button removes a reference from the pocket.
3. Use **… → Open at Edge** for Right, Left or Off. Hover a file drag on the outer edge for about 250 ms. The optional **⌃⌥⌘P** shortcut toggles the panel near the pointer. Escape hides the focused panel.

Edge reveal and outbound delivery are experimental. [P1 verification notes](design/ROADMAP.md#p1--finder-round-trip--v010) distinguish hosted tests from live Finder results. Use the menu bar to open the panel if the edge does not respond.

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

The shared scheme uses Xcode's synchronized source folders. Add app sources under `DropPocket/` and tests under `DropPocketTests/`. The project has no third-party dependencies at P1.

## Design and development

- [Product design and acceptance criteria](design/DROPPOCKET.md)
- [Native architecture and data lifecycle](design/ARCHITECTURE.md)
- [Milestones and manual test matrix](design/ROADMAP.md)

[MIT license](LICENSE)
