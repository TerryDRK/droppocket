# DropPocket development roadmap

[Product design](DROPPOCKET.md) · [Architecture](ARCHITECTURE.md)

The first milestone is a reliable Finder round trip. P0 establishes the shell, P1 proves the interaction, P2–P5 complete the file and folder MVP, and P6 qualifies a release. Version numbers are targets. A checked task means its described behavior has been verified.

## P0 · Native shell

- [x] P0.1 Create a macOS 14 app target, hosted XCTest target and shared DropPocket scheme. Enable Swift 6 and App Sandbox.
- [x] P0.2 Launch as a menu bar accessory. Wire the status item to a reusable floating panel hosting an empty SwiftUI view.
- [x] P0.3 Exercise opening, hiding, reopening and dismissing the panel through AppKit. Test placement at both edges of a simulated display with a negative origin.
- [x] P0.4 Provide Debug, test, check, clean and local Release image commands. Verify the local build and image.
- [x] P0.5 Record the architecture, development workflow and follow-up tests.

**Exit check.** A clean build passes hosted tests, the status button toggles the same panel, and a locally signed app can be packaged. P0 makes no claims about receiving files.

## P1 · Finder round trip · v0.1.0

- [ ] P1.1 Keep the panel visible while Finder is active. Register a visible AppKit destination for file URLs and request sandbox access for user-selected files.
- [ ] P1.2 Accept one file, show its name and drag a copy to a second Finder folder. Reject move-only destinations. Compare the source and delivered bytes.
- [ ] P1.3 Extend to multiple URLs in pocket order and collect items from three folders. Highlight a repeat and report rejected inputs.
- [ ] P1.4 Add a drag-only edge target and independent, non-key reveal path. Start with right-edge dwell of 250 ms. Abort on exit or display change. Add the left-edge setting and shortcut fallback.
- [ ] P1.5 Run the manual matrix below. Record OS, destination version, display layout, observed focus, offered operation and result. Document any fallback.

| Manual scenario | Pass condition | Status |
| --- | --- | --- |
| Finder → open shelf → Finder | Each delivered file is a copy. Every original remains in place. | Pending |
| Finder → edge → shelf | One held drag opens the panel and drops without re-grabbing or activating DropPocket. | Pending |
| Cross a monitor boundary, move without a payload, arrange windows | No unwanted reveal or blocked clicks. | Pending |
| Second display, full-screen Space, left and right Dock | Panel appears on the pointer's screen, stays accessible and leaves source focus intact. | Pending |
| Mail attachment and browser file field | Record support separately for file URLs and delayed copies. A handoff leaves rows available. | Pending |

**Exit check.** Collect from three places and deliver to Finder without moving windows, modifying sources or restarting a drag. Keep explicit opening available if edge triggering needs more work.

## P2 · Pocket management · v0.2.0

- [ ] P2.1 Introduce stable IDs, ordered rows and selection. Add a file and folder picker, repeat detection, thumbnails and size reporting.
- [ ] P2.2 Implement click, Command-click, Shift-click, Select All, clear selection and Space preview. Preserve extensions when truncating names.
- [ ] P2.3 Separate reorder handles from outgoing drag. Test dragging an unselected row, selected rows, and Drag All.
- [ ] P2.4 Add Remove, Clear and Undo. Test that restoring rows also restores order and selection. Never delete external files.

**Exit check.** Prepare a mixed file and folder delivery, reorder it, undo removal and deliver exactly the expected selection.

## P3 · Recovery · v0.3.0

- [ ] P3.1 Resolve security-scoped bookmarks across restart, rename and disconnection. Balance access and retain inaccessible rows for Locate or Remove.
- [ ] P3.2 Write a versioned atomic manifest. Exercise interrupted commits, malformed state and owned staging cleanup.
- [ ] P3.3 Implement Save a Copy, Recently Removed, seven-day expiry and restore. Protect visible items and active transfers. Use synthetic owned files for tests.

**Exit check.** Restart with a missing source and a removed local copy. Relink one and recover the other with order and originals preserved.

## P4 · Verified ZIP · v0.4.0

- [ ] P4.1 Qualify a streaming ZIP implementation. Measure peak memory and cancellation latency for a large file and many tiny files. Pin the chosen dependency and commit Package.resolved.
- [ ] P4.2 Freeze ZIP All or ZIP Selected at click time. Test name collisions, Unicode, nested folders, overlaps, hidden entries, external links and repacking.
- [ ] P4.3 Add preflight, byte progress, cancellation, reopen and integrity checks. Test no space, changed source, volume loss and corrupt output.
- [ ] P4.4 Implement Keep ZIP Only, Keep Both, dismiss, Undo, rename, preview and Save As. Cover additions during compression and selection changes.

**Exit check.** With A–D visible, archive B and D and add E during writing. Expect A, ZIP, C, E after replacement and A, ZIP, B, C, D, E after keeping both. Verify undo, restart and independent export. No failure can replace the inputs.

## P5 · Everyday use · v0.5.0

- [ ] P5.1 Polish light and dark appearances, focus, contrast, reduced motion, progress and error states. Keep the menu bar free of filenames.
- [ ] P5.2 Add Pin Open, post-drag badge and Settings. Validate repeat drags and full keyboard operation with VoiceOver.
- [ ] P5.3 Record launch time, idle CPU and memory during previews and compression. Retest the P1 matrix.

**Exit check.** Complete the rental application workflow in the product design, cancel another batch and restore after restart.

## P6 · Release qualification · v1.0.0

- [ ] P6.1 Run the [acceptance checklist](DROPPOCKET.md#8-acceptance-checklist) for supported inputs. Track deferred input types separately.
- [ ] P6.2 Check supported OS versions and hardware, app icon, bundle identity, privacy, permissions and release entitlements.
- [ ] P6.3 Configure Developer ID signing and hardened runtime, notarize, staple and verify the distribution image. Test installation on a clean Mac.

**Exit check.** A fresh install passes Gatekeeper and the main workflow with no development tools or credentials.

## Later

Add pasted images, text, links and promised attachments one type at a time. Verify import, delivery and recovery for each, including restoration of the only copy of an image. Then evaluate delivery-only filenames and one ZIP per folder against the original workflow.
