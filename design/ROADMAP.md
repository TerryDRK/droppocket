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

- [x] P1.1 Keep the panel visible while Finder is active. Register a visible AppKit destination for file URLs and request sandbox access for user-selected files.
- [x] P1.2 Accept a file, show its name and drag a copy to another Finder folder. Reject move-only destinations. Owner acceptance and hosted byte comparisons are recorded below.
- [x] P1.3 Cover multiple URLs in pocket order, three source directories, duplicate highlighting and rejected inputs with private pasteboards and temporary files.
- [x] P1.4 Implement the edge target, 250 ms dwell, cancellation, non-key reveal, edge setting and optional ⌃⌥⌘P shortcut. Test the AppKit destination callbacks separately from physical gestures.
- [ ] P1.5 Run the manual matrix below. Record OS, destination version, display layout, observed focus, offered operation and result. Document any fallback.

**Verification run · 2026-12-24.** macOS 27.2.1, Finder 27.2, one 2560 × 1440 pt display with the Dock at the bottom. A hosted AppKit test feeds the destination a private pasteboard and verifies cancellation, non-key reveal and continuation into the shelf. Another test checks copy-only negotiation, ordered URLs and byte-for-byte equality using a filesystem copy as the receiving side. AppKit logged sandbox extension warnings while decoding URLs from the private pasteboards. The temporary files remained readable. These tests do not establish permission transfer to a second app.

**Repeat the Finder check.** Launch with `make run`. Use three uniquely named local files in separate folders and an empty destination on the same volume. First drop onto the open shelf. Then hide it and repeat at the outer edge, holding for at least 250 ms before moving inside. Drag one row, then Drag All into a separate empty folder. Compare each source and copy with `cmp`, verify that sources remain in place and record any unexpected focus changes. Repeat with the shortcut enabled and the edge disabled.

| Manual scenario | Pass condition | Status |
| --- | --- | --- |
| Finder → open shelf → Finder | Each delivered file is a copy. Every original remains in place. | Partial. A real file entered the visible panel. An outbound session started but ended with no operation and no destination copy. Originals remained intact. |
| Finder → edge → shelf | One held drag opens the panel and drops without re-grabbing or activating DropPocket. | Unconfirmed. The desktop driver triggered strip creation, but no edge entry was observed. Open the panel explicitly for now. |
| Cross a monitor boundary, move without a payload, arrange windows | No unwanted reveal or blocked clicks. | Shared boundaries tested with simulated coordinates. Physical crossing pending. |
| Second display, full-screen Space, left and right Dock | Panel appears on the pointer's screen, stays accessible and leaves source focus intact. | A visible shelf received a file from full-screen Finder. Physical second display, focus continuity and side Dock checks pending. |
| Mail attachment and browser file field | Record support separately for file URLs and delayed copies. A handoff leaves rows available. | Pending |

**P1 accepted by the project owner.** The matrix above preserves the earlier automated desktop observations. The owner confirmed acceptance before P2. Individual hardware and destination combinations remain unverified where noted.

## P2 · Pocket management · v0.2.0

- [x] P2.1 Introduce stable IDs, ordered rows and selection. Add a file and folder picker, repeat detection, thumbnails and size reporting.
- [x] P2.2 Implement click, Command-click, Shift-click, Select All, clear selection and Space preview. Preserve extensions when truncating names.
- [x] P2.3 Separate reorder handles from outgoing drag. Test dragging an unselected row, selected rows, and Drag All.
- [x] P2.4 Add Remove, Clear and Undo. Test that restoring rows also restores order and selection. Never delete external files.

**Hosted verification.** PocketTests covers mixed inputs, folder sizes with nested files and links, modifier clicks, selection scope, keyboard navigation, picker cancellation, Quick Look presentation, local insertion and autoscroll. The mixed workflow reorders a folder, removes and restores the selection, then compares the exact URL writers offered to a destination.

**Hands-on check.** Use Add Files to collect two files and a folder. Select the folder and one file, move the folder above the file using its grip, then press Delete and ⌘Z. Check that the same rows are highlighted and Space previews the focused item. Drag the blue handle into an empty Finder directory. Verify only the two selected items arrive and their originals remain untouched. Repeat with a single unselected row and with the selection cleared.

## P3 · Recovery · v0.3.0

- [x] P3.1 Resolve security-scoped bookmarks across restart, rename and disconnection. Balance access and retain inaccessible rows for Locate or Remove.
- [x] P3.2 Write a versioned atomic manifest. Exercise interrupted commits, malformed state and owned staging cleanup.
- [x] P3.3 Implement Save a Copy, Recently Removed, seven-day expiry and restore. Protect visible items and active transfers. Use synthetic owned files for tests.

**Hosted verification · 2026-12-24.** RecoveryTests exercises same-name replacement, selection, failed reads, conflicting writes, interrupted publication and deletion, expiry with a simulated clock, transfer protection, folder export, collisions and early deletion. The hosted panel renders a missing source, a temporary row and a removal with its deadline. `make test-relaunch` uses two sandboxed processes to reopen a renamed file, relink a missing reference and restore a removed copy after deleting its source.

**Volume check.** On macOS 27.2.1 a separate sandbox test imported a file from a temporary read-only APFS disk image. After eject, a fresh host kept the unavailable row and bookmark. After remount, another host reopened the row and read the original bytes. The mount point was inside the test container. A Finder-granted file on a physical external drive remains a hands-on check.

**Exit check.** Restart with a missing source and a removed local copy. Relink one and recover the other with order and originals preserved.

## P4 · Verified ZIP · v0.4.0

- [x] P4.1 Qualify a streaming ZIP implementation. Measure peak memory and cancellation latency for a large file and many tiny files. Pin the chosen dependency and include Package.resolved in the project.
- [x] P4.2 Freeze ZIP All or ZIP Selected at click time. Test name collisions, Unicode, nested folders, overlaps, hidden entries, external links and repacking.
- [x] P4.3 Add preflight, byte progress, cancellation, reopen and integrity checks. Test no space, changed source, volume loss and corrupt output.
- [x] P4.4 Implement Keep ZIP Only, Keep Both, dismiss, Undo, rename, preview and Save As. Cover additions during compression and selection changes.

**Qualification · 2026-12-24.** ZIPFoundation 0.9.21 is pinned through Swift Package Manager. Run `make test-zip-profile` on a logged-in Mac to repeat the measurements. Each Debug test runs in its own process. These macOS 27.2.1 samples use highly compressible synthetic data. RSS includes the host and XCTest. The cancellation sample measures time from cancelling inside a progress callback at one-third of input bytes to receiving the cancellation error.

| Fixture | Inspect, compress and verify | Baseline → peak RSS | Cancel |
| --- | --- | --- | --- |
| 1 × 256 MiB | 0.773 s | 85.5 → 86.7 MiB | 0.84 ms |
| 2,000 × 512 bytes | 0.522 s | 89.9 → 117.6 MiB | 0.55 ms |

The first large-file prototype peaked at 279 MiB with Foundation reads. Switching the provider to positional reads removed that growth. ZIPFoundation rewrites the central directory when appending each entry. Larger entry counts need separate profiling.

**Verification.** ZIPServiceTests covers Unicode, overlaps, hidden entries, links, collisions, simulated insufficient capacity, source replacement and corrupt ZIPs. ZIPWorkflowTests exercises both keep choices, pending decisions across reopening, arrivals while writing and choosing, cancellation, all repacking choices, rename, content preview, recovery and independent export. A separate test ejected a read-only APFS image between inspection and writing. The source row and selection survived, with no output or partial left. On a separate archive with Chinese names and 2 MiB of random data, macOS `ditto` and Python `zipfile` both recovered the exact names and bytes.

**Exit check.** With A–D visible, archive B and D and add E during writing. Expect A, ZIP, C, E after replacement and A, ZIP, B, C, D, E after keeping both. Verify undo, restart and independent export. No failure can replace the inputs.

## P5 · Everyday use · v0.5.0

- [x] P5.1 Polish light and dark appearances, focus, contrast, reduced motion, progress and error states. Keep the menu bar free of filenames.
- [ ] P5.2 Add Pin Open, post-drag badge and Settings. Validate repeat drags and full keyboard operation with VoiceOver.
- [ ] P5.3 Record launch time, idle CPU and memory during previews and compression. Retest the P1 matrix.

**Exit check.** Complete the rental application workflow in the product design, cancel another batch and restore after restart.

**Hosted verification · 2026-12-24.** EverydayTests runs the four-item rental example with synthetic file URLs and a local copy. It checks the ZIP contents, two ordered handoffs through a private pasteboard, collapse, reopen, pin, cancellation, recovery from disk and continued access after clearing. It exercises both automatic ZIP choices and Undo, as well as cancelling an edge reveal and dropping directly on a badge. The browser's upload result remains outside this test.

The test suite captures Aqua, Dark Aqua and high-contrast window appearances, Settings and the badge. Selection has a checkmark and a distinct focus ring. A reduced-motion layout suppresses animated transitions and replaces indeterminate activity with static feedback. The hosted accessibility test enables the SwiftUI accessibility tree locally. It checks filenames, remove actions, selection scope, count, pin and the privacy of the collapsed badge. A spoken VoiceOver run and interaction under system-wide accessibility settings remain open.

**Performance sample.** `make test-everyday-profile` ran in a separate sandboxed Debug host on macOS 27.2.1 with one 3440 × 1440 pt screen and a bottom Dock. The status button was ready 0.585 s after process launch. Idle CPU over five seconds averaged 0.53% of one core. Peak RSS was 88.5 MiB at idle and 106.2 MiB after Quick Look and again after compressing and verifying a synthetic 256 MiB file. These are cumulative process peaks including XCTest, excluding separate Quick Look services. A distribution build may differ.

**P1 retest.** The hosted drag, edge, shortcut, screen placement and copy checks passed. The desktop driver returned `noWindowsAvailable` during both direct and edge drags from a full-screen Finder test window. The isolated shelf received no rows. Real Finder delivery, edge dwell, Mail and browser handoff, additional displays and side Dock placements still need hands-on verification. No system settings were changed.

## P6 · Release qualification · v1.0.0

- [ ] P6.1 Run the [acceptance checklist](DROPPOCKET.md#8-acceptance-checklist) for supported inputs. Track deferred input types separately.
- [ ] P6.2 Check supported OS versions and hardware, app icon, bundle identity, privacy, permissions and release entitlements.
- [ ] P6.3 Configure Developer ID signing and hardened runtime, notarize, staple and verify the distribution image. Test installation on a clean Mac.

**Exit check.** A fresh install passes Gatekeeper and the main workflow with no development tools or credentials.

## Later

Add pasted images, text, links and promised attachments one type at a time. Verify import, delivery and recovery for each, including restoration of the only copy of an image. Then evaluate delivery-only filenames and one ZIP per folder against the original workflow.
