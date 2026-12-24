# DropPocket

A lightweight floating shelf for collecting, organizing, and sharing files on macOS.

**P0 · Menu bar prototype.** Click the pocket outline in the menu bar to show or hide the empty shelf. Escape dismisses the focused panel. The ellipsis menu contains Hide Pocket and Quit DropPocket. The app runs without a Dock icon. File drops, persistence and ZIP are planned.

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

The shared scheme uses Xcode's synchronized source folders. Add app sources under `DropPocket/` and tests under `DropPocketTests/`. The project has no third-party dependencies at P0.

## Design and development

- [Product design and acceptance criteria](design/DROPPOCKET.md)
- [Native architecture and data lifecycle](design/ARCHITECTURE.md)
- [Milestones and manual test matrix](design/ROADMAP.md)

[MIT license](LICENSE)
