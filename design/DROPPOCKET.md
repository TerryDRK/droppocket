# DropPocket

**A temporary shelf for the things you’re about to use.**

macOS product design proposal · Draft 02 · December 24, 2026

**Technology** · Swift + SwiftUI + AppKit · [Native macOS architecture](#10-native-macos-architecture)

Drop files from several places into one small floating pocket. Switch to the destination, then drag everything out together. If the recipient needs a single attachment, make a ZIP in one click.

The design should feel like holding a few things in your hand while you open a door.

## 1. The first minute

Imagine sending a rental application. A PDF is in Downloads, two photos are on the desktop, and a reference letter is in an email.

1. Drag the PDF to the edge of the screen. A small pocket appears under the pointer. Drop it there.
2. Add both photos. Save the email attachment into the pocket if the source app supports dragging a copy.
3. Open the application website. The pocket stays within reach while the windows change.
4. The site accepts one file. Click **ZIP All (4)**.
5. Choose **Keep ZIP Only**. The pocket now holds one archive. All four original items remain recoverable.
6. Drag the ZIP onto the upload field. Keep it available until the site confirms the upload, then clear the pocket.

The same gesture works for design assets, expense receipts, holiday photos, a bug report, or a handful of documents for a meeting.

### Product boundaries

- One pocket, one current task, no setup. No account, library, tags, or background indexing.
- Everything starts with a deliberate drop, paste, or file selection. No passive clipboard collection.
- Original files stay where they are. Organizing the pocket changes the pocket.
- Local processing by default. The user chooses the destination.
- Common actions live next to the items they affect. Advanced options stay out of the main path.

## 2. The interface

### Where it lives

A small outline of a pocket sits in the menu bar. Clicking it toggles the shelf. An optional global shortcut opens it near the pointer. During a drag, a thin edge target appears on the display containing the pointer. Briefly hovering over the target opens the shelf without taking focus from the source app.

Start with the right edge, an adjustable left-edge alternative, and a short dwell of about 250 ms. Test this value with real drags. Crossing between monitors or moving the pointer without a payload should never open the shelf. Provide a shortcut-only mode for people who use screen edges for window management.

### Filled pocket

A proposed 356 pt work area, sized to show several items without covering the destination. Two items are selected in this example.

```text
╭──────────────────────────────────────────╮
│  DropPocket                4 items   ⋯   │
│                                          │
│  ✓  Receipt.pdf                 218 KB   │
│  ✓  Hotel.jpg                   1.8 MB   │
│  ○  Train.pdf                   104 KB   │
│  ○  Notes.txt                     2 KB   │
│                                          │
│  2 selected                     2.0 MB   │
│                                          │
│  [ Drag 2 ]     [ ZIP Selected (2) ] [⌄] │
╰──────────────────────────────────────────╯
```

| State | What appears | What the user can do |
| --- | --- | --- |
| Empty | A small drop target and “Drop files here” | Drop, paste, or choose files |
| Receiving | A thumbnail and a count such as “Add 3 items” | Release to add or move away to cancel |
| Ready | Ordered rows, count, size, and two primary actions | Drag, preview, select, or compress |
| Building ZIP | A compact progress row with Cancel | Continue collecting items while the current batch runs |
| ZIP ready | Archive name, final size, and two keep options | Choose what stays in the pocket |
| Needs attention | A message beside the affected item | Locate, retry, or remove it |

### Visual direction

Use native light and dark appearances, a quiet translucent surface, recognizable file thumbnails, and one accent color for selection and drop feedback. Keep filenames readable by truncating the middle while preserving the extension. Show a short parent folder name only when two visible names match.

The menu bar icon stays still. A filled silhouette indicates a nonempty pocket. A small progress ring appears during compression. Never display filenames in the menu bar. Respect reduced motion, increased contrast, and keyboard focus.

## 3. Collect, arrange, deliver

### What can go in

| Input | What the pocket keeps | What comes out |
| --- | --- | --- |
| Finder file or folder | A reference to the original | A file or folder for a copy operation |
| Screenshot, pasted image, or promised attachment | A local copy after the source finishes providing it | A file with a visible name and format |
| Selected text | A local text item | Plain text in an editor or a UTF-8 text file in a file destination |
| Web link | The original URL and an optional user-supplied title | A URL in a compatible destination or a link file |
| ZIP created by DropPocket | A completed, verified local archive | A normal ZIP file |

File and folder references are the first release priority. Add the remaining input types as their delivery and recovery behavior is verified. A drop that cannot be imported must explain why. Never display an incomplete copy as ready.

### Selection and shortcuts

| Gesture | Result |
| --- | --- |
| Click a row | Select one item |
| Command-click or Shift-click | Toggle individual items or select a range |
| Command-A | Select everything in the pocket |
| Space | Preview the focused item |
| Drag a selected row | Deliver the selection in pocket order |
| Drag an unselected row | Deliver only that item |
| Drag a reorder handle | Change pocket order without moving a source file |
| Command-V | Import the current clipboard contents once |
| Delete | Remove selected items from the pocket |
| Command-Z | Undo the last pocket change |
| Escape | Dismiss the current popover, then hide the shelf |

With no selection, **Drag All** and **ZIP All** act on the entire pocket. A selection changes both labels and counts. Clicking empty space clears the selection.

### A successful drop

For Finder destinations, offer copy semantics. If a destination requires a move, decline the operation and offer **Save a Copy…**. A web upload may continue reading a file after the user releases the mouse. Keep generated files available and leave the pocket intact after a drag. The destination decides when the upload succeeds.

**Pin Open** keeps the shelf visible while the user works across windows. Otherwise it can collapse to a small count badge after delivery. Clicking the badge restores the same order and selection.

## 4. One-click ZIP

Compression is a primary action. The user should never have to gather files into a new Finder folder first.

### Choose the scope

| Current selection | Main button | Adjacent menu |
| --- | --- | --- |
| Nothing selected | ZIP All (6) | ZIP Options… |
| Two of six selected | ZIP Selected (2) | ZIP All (6), ZIP Options… |
| All six selected | ZIP All (6) | ZIP Options… |
| A single folder selected | ZIP Selected (1) | ZIP All (6), ZIP Options… |

The primary click starts immediately with sensible defaults. The adjacent menu keeps **ZIP All** accessible without losing a selection. The archive contains exactly the batch named on the button at click time. Adding an item during compression does not silently add it to the batch.

### After compression

```text
╭──────────────────────────────────────────╮
│  ZIP ready                               │
│                                          │
│  Receipts.zip                      Edit  │
│  2 items · 2.0 MB → 1.7 MB               │
│                                          │
│  What stays in DropPocket?               │
│                                          │
│  [ Keep ZIP Only ]  [ Keep Both ]        │
│                                          │
│  Original files stay in Finder.          │
│  The other 2 items stay in the pocket.   │
╰──────────────────────────────────────────╯
```

| Choice | Result in the pocket | Result on disk |
| --- | --- | --- |
| **Keep ZIP Only** | Replace the compressed rows with the ZIP at the first selected position. Leave unrelated rows in order. | Original Finder files remain untouched. Retain pocket-created inputs for Undo. |
| **Keep Both** | Insert the ZIP above the first compressed row and retain all inputs. | Original Finder files remain untouched. |
| Close the prompt | Leave the finished ZIP and its inputs available. | Same as Keep Both. |

Select the finished ZIP so the next drag takes just that file. Show **Undo** immediately. Undo restores the previous rows, order, and selection. A ZIP already exported to Finder remains there.

**Example.** A pocket holds A, B, C, D. Select B and D, then click **ZIP Selected (2)**. If E arrives while the ZIP is building, **Keep ZIP Only** produces A, ZIP, C, E. **Keep Both** produces A, ZIP, B, C, D, E.

The initial preference is **Ask Every Time**. Later, Settings can offer **Always Keep Both** or **Always Keep ZIP Only**. These preferences affect pocket membership only. The first release has no command that trashes original files.

### Naming and export

- One input uses its name, such as `Receipts.zip`. Multiple inputs from one folder use the parent folder’s name. Otherwise use `Archive 2026-12-24 1430.zip`.
- Editing the name changes the archive name only. Keep a single `.zip` extension.
- Offer **Drag ZIP**, **Save As…**, and **Preview Contents** on the completed row. Show a clear **Temporary** label until a permanent copy is saved through the app.
- Save As suggests an available name such as `Receipts (2).zip` if the destination already contains that name. Never silently overwrite a file.
- Report the actual output size, even when compression makes the result larger. Photos and video may shrink very little.

### What goes inside

1. Put selected files and directories at the archive root. Preserve the hierarchy inside each selected folder. Never include the full local path.
2. If different inputs share a filename, use stable suffixes such as `Report.pdf` and `Report (2).pdf`. Show a summary of adjusted names before delivery.
3. Detect repeated references and parent–child overlap. Include each file once and show what was already covered by a selected folder.
4. Omit Finder housekeeping entries such as `.DS_Store` by default. Flag hidden items and links during folder inspection. Let the user review exclusions. Never follow links outside the selected tree.
5. For text and links, show the generated filenames and formats before the first mixed-content ZIP. A link does not trigger a download.
6. Repacking a ZIP with its own source rows can duplicate an entire batch. When detected, show **Archive Only**, **Original Items Only**, or **Include Both** before starting.

### Failure is recoverable

Inspect availability, access, archive paths, and free space before writing. Create a temporary output, finish writing, reopen it, and verify the expected entries and their integrity before offering either keep option. Keep the input rows available throughout.

| Situation | Response |
| --- | --- |
| A source is missing, unreadable, or still downloading | Identify the item. Offer Locate or Retry. Explicitly confirm a reduced batch before proceeding. |
| A file changes while being read | Stop and offer Retry with the latest version. |
| An item arrives during compression | Add it outside the current batch. Keep the active batch stable. |
| The user cancels or storage runs out | Discard the partial output, retain all inputs, and restore the selection. |
| Verification fails | Withhold the archive and offer Retry. Never replace inputs with an unverified ZIP. |
| The app closes unexpectedly | Recover the last committed pocket state. Clean up only incomplete outputs owned by DropPocket. |

## 5. What “temporary” means

The shelf is temporary. A pasted image or a dragged attachment may be the only copy the user has.

| Action | Finder references | Pocket-created files, including ZIPs |
| --- | --- | --- |
| Hide the shelf | Keep | Keep |
| Quit and reopen | Restore if accessible | Restore completed items |
| Remove, Clear, or Keep ZIP Only | Remove the relevant references from view | Move the affected local copies to Recently Removed |
| Undo | Restore the rows | Restore the rows and local copies |
| Save a Copy | Copy to a user-chosen location | Write an independent file outside the pocket |

- **Clear Pocket** clears the visible collection. If unsaved local items are present, say “3 temporary files will be recoverable for 7 days” and offer **Save Copies…**. Keep Recently Removed accessible from the empty state.
- **Recently Removed** retains app-owned items for seven days by default. Display the expiry date. Users can restore an item or explicitly delete a local copy early. Never purge files involved in an active transfer.
- **No automatic expiration for visible items in the first release.** If storage is running low, show which local copies use space and let the user decide. Avoid automatic eviction.
- **Stale references** keep their row and show Locate or Remove. Never substitute a different file solely because its name matches.
- **Privacy** keeps previews, paths, and saved references on the Mac. Use generic notification text. An optional presentation mode hides thumbnails, names, and paths until the user deliberately reveals them.
- **Access** is limited to items the user provides. Verify access after a restart. If the app needs access again, ask for the specific item.

## 6. Ideas worth prototyping

Each idea should shorten the trip from collecting items to delivering them. Keep one pocket and avoid adding a permanent workspace.

### A. Drag out as ZIP

Offer two drag handles when several files are ready, **Files** and **ZIP**. The ZIP handle lets a user deliver a single attachment straight to a destination. Test delayed file delivery with Finder, mail clients, and browser upload fields. Where a destination needs an existing file, prepare the ZIP first, then offer a normal drag.

### B. Pack for a size limit

Choose a target such as 10 MB. Check the finished archive against the limit and say exactly how much it exceeds the target. Offer to remove the largest item from the batch or create several independently usable ZIPs. Ask before transforming any media. If one file is larger than the target, explain that splitting the batch cannot solve it.

### C. One ZIP per folder

Drop five project folders and choose **ZIP Each Folder**. Receive five named archives for five recipients. Show individual progress and allow retrying one failure. Only successful folders are eligible for replacement in the pocket.

### D. Delivery names

Rename items for this delivery only. Turn `IMG_4021.jpg`, `IMG_4022.jpg`, and `IMG_4023.jpg` into `Kitchen 01.jpg`, `Kitchen 02.jpg`, and `Kitchen 03.jpg`. Preview every resulting name, then use those names in the ZIP or exported copies. Keep the originals unchanged.

### E. Hand out one item at a time

A small **Next** handle exposes the first item in pocket order. Useful for forms with separate upload fields for an ID, a receipt, and a supporting document. Allow Back and Skip. A completed drag can advance the cursor while keeping every file available for another attempt.

### F. A final check before sharing

A compact manifest shows exactly what the recipient will receive. Highlight hidden files, duplicate names, unusually large files, and likely private configuration files. Let the user exclude individual entries from this delivery. Explicitly show that a filename check cannot guarantee the absence of sensitive content.

### G. Pull a few files out of an archive

Preview a ZIP without unpacking the entire folder into Downloads. Let the user drag selected entries into the pocket. Validate paths, enforce extraction limits, and reject unsafe links. Start with standard ZIP files and provide a clear fallback for unsupported formats.

### H. Return a receipt for the delivery

After exporting, keep a short-lived local record of the exported filenames, sizes, and time. Offer **Pack Again** using the same selection if the sources are still available. Label a drag as a handoff. Only the destination can establish successful delivery.

Start with **Delivery names** and **One ZIP per folder**. Both reuse the compression workflow and add little complexity to the everyday interface.

## 7. Delivery plan

| Stage | Scope | Exit condition |
| --- | --- | --- |
| Interaction prototype | Menu bar, edge trigger, file references, drag out, multiple displays | A user gathers files from three locations and delivers them without rearranging windows or modifying the sources. |
| First usable build | One pocket, a folder picker, previews, selection, reordering, ZIP Selected and ZIP All, both keep choices, Save As, Undo, recovery | A user completes a real attachment task, safely cancels a second one, and restores the pocket after a restart. |
| Broader input support | Pasted images, text, links, and attachments supplied on demand | Each supported type has predictable import, preview, export, and recovery behavior. |
| Focused extensions | Trial one idea from Section 6 at a time | Keep it only if repeated use saves steps without adding friction to simple drags. |

### Technical questions to settle early

- Can the shelf receive a continuous drag from another app without changing the active window? Test multiple Spaces, full-screen apps, a second monitor, and both Dock positions.
- Which destinations accept file references, delayed copies, or only fully materialized files? Test Finder, a mail attachment, and a browser upload field before promising identical behavior.
- Can a file reference survive a rename, restart, disconnected volume, or cloud placeholder? Make lost access understandable and recoverable.
- Can compression stream large files with bounded memory, responsive cancellation, and progress based on bytes processed? Start with a small representative set and a large folder with many tiny files.

## 8. Acceptance checklist

- [ ] Drag three files from separate folders. A repeated drop of the same file highlights the existing row.
- [ ] Drag a selection to Finder. Confirm only the selected items arrive and the originals remain in place.
- [ ] With no selection, ZIP All creates one archive. With a partial selection, ZIP Selected includes exactly that batch.
- [ ] Choose ZIP All from the adjacent menu while two items are selected. Confirm every eligible row is represented.
- [ ] Add a file during compression. It remains outside the ZIP and survives both keep choices.
- [ ] Choose Keep ZIP Only. Confirm unrelated rows stay in order, then undo and check selection and order.
- [ ] Choose Keep Both or dismiss the prompt. Drag just the resulting ZIP without accidentally delivering the inputs.
- [ ] Test identical names, Unicode, nested folders, hidden files, a selected folder and its child, and a link outside the selection.
- [ ] Cancel a large archive, disconnect a source volume, and simulate a failed verification. No input is lost and no partial ZIP is offered.
- [ ] Save a ZIP to Finder, clear the pocket, and reopen the app. The exported archive remains usable independently.
- [ ] Restore a removed image that existed only in the pocket. Confirm the recovery deadline was visible before removal.
- [ ] Complete the main workflow with the keyboard. Confirm controls announce scope and item count to VoiceOver.
- [ ] Hide the shelf, switch displays, and reopen it. Its items and ordering remain intact.

## 9. Decisions for the first hands-on test

| Question | Starting choice | What to watch |
| --- | --- | --- |
| Does edge activation get in the way? | Right edge with a short dwell | Accidental openings while crossing displays or arranging windows |
| Is the ZIP choice clear? | Ask every time and mention Finder explicitly | Whether users expect Keep ZIP Only to delete originals |
| Should the pocket collapse after a drag? | Collapse to a badge unless pinned | Whether users need a second drag immediately |
| How long should recovery last? | Seven days for removed local copies | Whether users can find recovery and understand its storage cost |

A successful first test ends with the user saying, “I put things here until I need them over there.”

## 10. Native macOS architecture

**Decision — Swift + SwiftUI + AppKit.** Build DropPocket as a native macOS app in Xcode. The most important interaction starts in another app, crosses a screen edge, and ends in a third app. AppKit owns that drag and window behavior. SwiftUI renders the pocket and its controls. Swift also handles file operations and recovery.

### Responsibilities

| Component | Responsibility |
| --- | --- |
| AppKit | Manage the menu bar item, screen selection, and floating [NSPanel](https://developer.apple.com/documentation/appkit/nspanel). Host SwiftUI content with [NSHostingView](https://developer.apple.com/documentation/swiftui/nshostingview). |
| SwiftUI | Render item rows, selection, progress, the two ZIP choices, Recently Removed, and Settings. |
| Drag coordinator | Handle incoming items via [NSDraggingDestination](https://developer.apple.com/documentation/appkit/nsdraggingdestination) and outgoing copies via [NSDraggingSource](https://developer.apple.com/documentation/appkit/nsdraggingsource). Keep row reordering separate from file delivery. |
| Pocket store | Keep one ordered collection with stable item IDs. Apply selection, Undo, and ZIP replacement on the main actor. |
| File services | Use Foundation for file access and persistence, Quick Look for previews, and Quick Look Thumbnailing for thumbnails. Run expensive file work off the main actor. |

### Prove the drag first

Start with a panel that accepts one file from Finder and lets the user drag a copy back to another folder. Then add edge activation. The drop target must open during the original drag without making the user release the mouse or stealing focus. Allow keyboard focus when the user deliberately opens the panel for selection or renaming.

Test on a second display and in a full-screen Space. If edge activation proves unreliable, keep the menu bar and shortcut paths usable. Record which destinations accept a real file URL before adding promised attachments.

### File access and ZIP recovery

- Prototype with App Sandbox enabled. For user-selected files, test [security-scoped bookmarks](https://developer.apple.com/documentation/security/accessing-files-from-the-macos-app-sandbox) across relaunches. Balance access to each resource and offer **Locate** when access can no longer be restored.
- Start with a versioned Codable JSON manifest in Application Support. Store local copies, completed archives, and recoverable removals separately from disposable previews. Use atomic manifest writes.
- At ZIP start, capture the item IDs, order, and source references. Write to a staging file. Verify its entries before publishing it. Apply **Keep ZIP Only** to those captured IDs, even if the current selection has changed.
- Evaluate [ZIPFoundation](https://github.com/weichsel/ZIPFoundation) through Swift Package Manager. Keep it behind a small archive service until cancellation, bounded memory, Unicode paths, and verification pass the tests in Section 8.

### Repository setup

Start with one macOS app target and one test target. Keep the first project small.

```text
DropPocket.xcodeproj/
DropPocket/
  App/            App entry point, menu bar, and settings
  Shelf/          SwiftUI views and selection
  Native/         Panel, drag coordinator, and screen edges
  Pocket/         Item model, store, and undo
  Files/          File access, archives, and recovery
DropPocketTests/
  Fixtures/       Small synthetic files and ZIP samples
design/
  DROPPOCKET.md
```

Choose **Swift** in GitHub’s .gitignore picker. Start from the [Swift template](https://github.com/github/gitignore/blob/main/Swift.gitignore) and add any missing local exclusions.

```gitignore
.DS_Store
DerivedData/
.build/
xcuserdata/
*.xcuserstate
*.xcarchive
*.dmg
*.p12
*.p8
.env
```

Commit the Xcode project, shared schemes, entitlements, and the app’s Package.resolved once dependencies are added. Keep ZIP fixtures tracked. Put generated test archives in a temporary directory.
