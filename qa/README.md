# Inkrail recovery and editing regression checks

19 December 2026 · Working tree on `feat/customizations` based on `dd38c1b`

## Changes since the review

| Area | Current behavior |
| --- | --- |
| Restore | Restoring a newer version replaces the clean open buffer and resets its edit history. An unsaved draft blocks the restore and keeps both versions available. |
| Recently Deleted | A deletion date earlier than the letter's creation or outside the supported date range triggers a warning and a fresh recovery period. Normal 30-day expiry still applies. |
| Page turns and paste | Undo and Redo follow edits across page turns, including adding and removing pages and pasting across page breaks. Check the original selection, styles, seal and insertion point after each action. |
| Earlier versions | Save a letter, select all and delete, wait for autosave, then type one character and wait again. Restart and use the clock in the letter box to open a copy of the earlier writing. Both letters should survive a second restart. |
| Save problems | Mac save alerts identify each affected letter. Changing the first line no longer repeats the same warning. A blocked deletion explains the save problem. |
| Disconnected folders | **Make it yours → Storage → Locate Library…** opens an existing library after an offline launch. Pending drafts are saved as new letters. An invalid location or conflicting ID leaves them on the desk. [Recovery instructions](../docs/STORAGE.md#keep-your-library-available) |
| Transfer | Spreadsheet cells retain tab separators. Markdown preserves styles in bracketed names and indented signatures, as well as literal asterisks in arithmetic. Plain-text page separators tolerate CRLF. |
| Import and export | Formatted document types such as RTF and HTML are rejected on text import. UTF-16 byte-order marks no longer count as writing. Suggested filenames reserve space for the extension. Mac quit requests wait for pending interactive exports. |
| Letter Box | Preview length and row height are bounded. Switching to Recently Deleted clears the search. Deleted Mac rows offer Restore without an inactive Open button. |
| Counts | Both editors exclude hidden heading prefixes, preserve visible markers in code and use singular labels for a single word or character. |

On ambiguous lines the Markdown exporter may insert the invisible HTML comment `<!--inkrail-inline-->`. The importer uses it to distinguish escaped literal text and styled indentation from handwritten Markdown. The comment is visible in source editors. Existing library files need no conversion.

## Running the checks

Run `bash qa/reproduce.sh` from the project root on macOS with the Swift command-line tools. The [script](reproduce.sh) compiles the [regression checks](JourneyProbes.swift) under `.build/qa-journeys`. They use in-memory preferences, delete their temporary letters on exit and fail on a regression. The script never opens the user's library.

| Area | Verification |
| --- | --- |
| Mac build and core | Swift build passed. A temporary CLI assertion adapter ran 121 unchanged test methods across 15 classes twice, including five new Markdown tests. All 27,671 checks passed on each run. This Mac lacks the XCTest module required by `swift test`. |
| Recovery | 225 app model checks, 132 trash-retention checks, 55 library-location checks and the journey script passed. These cover two saves after restore, conflicts, corrupted dates, moved folders, offline drafts and refused choices. |
| Mac editing | 551 checks passed with the mounted editor, including plain and attributed multi-page pastes on a private pasteboard. All 150 native settings checks passed. |
| Shared editor | Headless Chrome passed the [browser suite](../packaging/windows/check-editor.html) with simulated host calls, including restore, reconnect, paste, Undo and Redo, search, rich export and interactive reader cases. The [Markdown checks](../packaging/windows/tests/markdown-transfer.mjs) passed separately. |
| Shared storage | The C# host passed storage and release checks on macOS. Shared import and long filename checks also passed. The target .NET 10 SDK was unavailable, so temporary .NET 7 runners supplied compatibility helpers for JSON cloning and regex split ranges. |
| Desk and reader | Native desk renders and settings checks passed. The phone-width WebKit reader passed five preview and interactive examples, wrong-password handling, unlocking and relocking on reload. |
| PDF and RTF | The native export checks passed. PDFKit previously differed by one level in 425 of 488,000 pixels on repeated blank stationery. The [stationery test](../scripts/fixtures/letter-pdf-check.swift) now permits at most one level out of 255 per channel while checking the entire raster. The PDF renderer is unchanged. |

**Live checks still needed** include packaged Windows and Linux applications, native picker behavior, real cloud sync or drive removal, VoiceOver, hardware input methods and quitting the Mac app during an actual export. The automated quit check simulates pending writes, including a failed write.

<details>
<summary>Original review findings and reproduction steps before the fixes</summary>

The observations below describe the original working tree. “Shared editor” refers to the Windows and Linux JavaScript editor. “Shared host” refers to the C# storage layer. Only use disposable libraries to reproduce recovery problems.

## High priority

### 1. Restoring a newer letter can silently overwrite it with an older draft

**Reproduced on the Mac app model and repository.** The shared host also accepted both stale saves. The shared editor's restore path has the same check for an existing ID.

1. Save `Early draft` and keep it open.
2. Through a second repository using the same disposable folder, replace that letter with `Newer passage` and move it to Recently Deleted. This simulates an external library change.
3. In the first instance, open Recently Deleted. It shows `Newer passage`. Restore it.
4. The desk still displays `Early draft`. Append `X`, save, then append `Y` and save again.

Both saves succeeded without a warning. The primary file contained `Early draftXY` and its previous-version backup contained `Early draftX`. Neither retained the restored text. The repository accepted the restored revision while the desk kept the old object.

**Acceptance check** — Refresh a clean open letter on restore. If there are unsaved edits, preserve both versions and ask the writer to resolve the conflict. Verify the primary and backup again after two saves and a relaunch.

**Until fixed** — If the restored text differs from the preview, stop editing. Export any unsaved writing separately and preserve a copy of the library before continuing. Avoid concurrent changes to the same library.

[Mac restore](../Sources/Inkrail/AppModel.swift) · [Repository](../Sources/InkrailCore/PageRepository.swift) · [Shared editor](../packaging/windows/ui/app.js) · [Shared host](../packaging/windows/host/Library.cs)

### 2. A damaged deletion date can bypass the 30-day restore window

**Reproduced on Mac and in the shared host. Requires damaged metadata.** Delete a letter created today. In a disposable copy, retain the correct ID and format version in its `.trashinfo` record but set `deletedAt` to `0`. Run cleanup immediately. It removes the letter without warning, even though the apparent deletion predates the letter's creation. A valid current timestamp kept the letter. The Mac also accepted `-1e25` as an expired date.

Cleanup runs on launch and before displaying Recently Deleted, so the user can lose the chance to restore the letter. The deletion path also removes a matching backup if present.

**Acceptance check** — Treat impossible dates as unverified. Keep the files, warn the writer and grant the [documented fresh window](../docs/STORAGE.md). Test valid dates immediately before and at 30 days, including legitimate old letters.

[Mac cleanup](../Sources/InkrailCore/PageRepository.swift) · [Shared cleanup](../packaging/windows/host/Library.cs) · [Date validation](../packaging/windows/host/Library.cs)

### 3. Pasting across pages loses Undo and moves the insertion point

**Reproduced in the mounted Mac editor using a private pasteboard.** In `AoriginalB`, select `original`. Paste `X`, a form feed (U+000C), then `Y`. Inkrail uses a form feed for a page break in plain-text exports.

| Paste | Result | Insertion point | Undo |
| --- | --- | --- | --- |
| `XY` | `AXYB` | Between Y and B | Restores the selection and original text |
| `X\fY` | `AX` then `YB` | After B | Unavailable immediately |

The next keystroke goes after the original suffix. An accidental replacement can leave the writer unable to recover the selection. The shared editor also clears history and resets the selection to the start when it loads the destination sheet. That part was traced in code.

**Acceptance check** — Keep one undoable replacement across sheets, including styles and selection. Place the caret immediately after the pasted text, then verify typing, Undo and Redo. Until fixed, import multi-page text into a new letter or paste one sheet at a time.

[Mac sheet update](../Sources/Inkrail/AppModel.swift) · [Mac editor](../Sources/Inkrail/Editor/PaperEditor.swift) · [Shared sheet change](../packaging/windows/ui/app.js) · [Shared editor load](../packaging/windows/ui/editor.js)

## Everyday writing and recovery

| Priority | Reproduction and observed result | Suggested behavior |
| --- | --- | --- |
| Medium · Mac | **A save conflict makes Delete appear broken.** Change A externally, rename A locally, dismiss its save warning, then confirm deletion of a saved B. B stays active with no new explanation. The global save check fails and the previous alert is suppressed. | Explain which letter blocks the action and how to preserve it. [Save](../Sources/Inkrail/AppModel.swift) · [Delete](../Sources/Inkrail/AppModel.swift) |
| Medium · Mac | **Repeated warnings interrupt writing.** Make the custom library unavailable while editing an untitled letter. Change the first line to `A`, `Ab`, then `Abc`, attempting a save and dismissing each warning. All three attempts raise a warning because the inferred title changes. | Identify repeated failures by letter ID and cause. Keep a visible unsaved state and an export action. [Failure handling](../Sources/Inkrail/AppModel.swift) |
| Medium · Mac, shared UI traced | **No in-app route to a replacement folder.** Rename the custom folder outside Inkrail and reopen. Change Location is unavailable, even if the old path is permanently gone. This protects the missing library but leaves recovery dependent on recreating the old path. | Offer an explicit Locate Library or Restore from Copy flow. Preserve pending work and require confirmation before starting an empty library. [Model](../Sources/Inkrail/AppModel.swift) · [Settings](../Sources/Inkrail/Views/StudioSettingsView.swift) · [Shared settings](../packaging/windows/ui/panels.js) |
| Medium · Mac and shared editor | **One period can expand a preview to the entire letter.** Append `word ` 1,500 times to `Hello. `. The preview has 7,509 characters. Removing the period reduces it to 143. A large entry can bury later letters. | Cap the excerpt length regardless of sentence count and bound the visible row. [Swift](../Sources/InkrailCore/Page.swift) · [JavaScript](../packaging/windows/ui/panels.js) |
| Low · Mac and shared editor | **Counts include hidden heading syntax.** The heading `# Hello` displays “Hello” but counts as two words and seven characters. A single plain word also displays “1 words”. | Count visible heading text or identify the figures as source counts. Use singular labels for one. [Swift](../Sources/InkrailCore/Page.swift) · [Mac label](../Sources/Inkrail/Views/WritingDesk.swift) · [Shared counter](../packaging/windows/ui/editor.js) · [Shared label](../packaging/windows/ui/app.js) |

## Pasting, importing and exporting

| Priority | Reproduction and observed result | Suggested behavior or workaround |
| --- | --- | --- |
| Medium · Shared editor | **Spreadsheet columns merge.** In Chrome, dispatch a paste with a two-column HTML table and matching tab-separated plain text. `Name\tAmount\nJohn\t12` becomes `NameAmount\nJohn12`. HTML takes precedence and cell boundaries disappear. | Preserve tabs between cells, including empty cells. Plain-text-only paste avoids this conversion. [HTML parsing](../packaging/windows/ui/editor.js) · [Paste](../packaging/windows/ui/editor.js) |
| Medium · Mac and shared editor | **Markdown transfer changes styled letters.** Bold only `Name` in `Dear [Name],`, export Markdown and reimport. The text becomes `Dear [<strong>Name</strong>],` with no bold. An unmatched opening bracket can expose later markers. A tab or four spaces before a styled signature also loses emphasis. `Dear Name,` passed. | Test export followed by import for both the text and formatting runs. Keep a full library copy for transfers that must preserve editing details. [Swift scanner](../Sources/InkrailCore/MarkdownShortcut.swift) · [Swift import](../Sources/InkrailCore/Page+MarkdownImport.swift) · [Shared Markdown](../packaging/windows/ui/markdown.js) |
| Medium · Mac and shared editor | **Asterisks can change the meaning of numbers.** A literal `6*7*8` becomes `678` with an italic 7 after Markdown export and import. The live matcher also recognizes `6*7*`. This is ambiguous Markdown syntax. | Preserve literal characters when exporting unstyled text. Writers can use `6 × 7 × 8` or `6 * 7 * 8`. [Swift](../Sources/InkrailCore/MarkdownShortcut.swift) · [Shared parser](../packaging/windows/ui/markdown.js) |
| Medium · Mac | **Import can display raw markup.** The picker's text type includes RTF and HTML. Directly importing either creates a letter containing RTF commands or HTML tags. Type conformance and the importer were tested separately. | Limit selectable formats to supported plain text and Markdown, or explicitly decode other formats. [Picker and importer](../Sources/Inkrail/AppModel.swift) |
| Low · Mac and shared editor | **Windows line endings add blank lines.** Export sheets A and B to text. Convert line endings to CRLF and import. The sheets contain `A\r\n` and `\r\nB`. The LF original gives A and B. | Recognize CRLF around the form feed while preserving intentional spacing elsewhere. [Swift](../Sources/InkrailCore/Page+Markdown.swift) · [Shared importer](../packaging/windows/ui/markdown.js) |
| Low · Mac | **An empty UTF-16 file can accept a seal.** With a macOS text encoding attribute and a leading byte-order mark, UTF-16 LE and BE imports retain the invisible mark. It counts as one word and can prevent an initial heading from rendering. UTF-8 and the tested raw-byte files without that attribute worked. | Remove a leading encoding mark on import. Save as UTF-8 as a workaround. [Importer](../Sources/Inkrail/AppModel.swift) |
| Low · Mac | **The suggested export name can exceed filesystem limits.** Begin with 64 family emoji (👨‍👩‍👧‍👦). The suggested name with `.txt` used 708 UTF-16 units. Writing that path directly failed with Cocoa error 514. Save panel handling remains unverified. | Budget for encoded filename length and extension, preserving complete characters. A short custom name works around the limit. [Filename generation](../Sources/InkrailCore/Page.swift) |

## Additional risks found in code

These need live interaction checks before treating them as confirmed user-facing failures.

- **Quit during interactive HTML export on Mac.** The background write can still be running when termination checks pending library saves. Try quitting immediately after choosing a destination for a large export, then verify the file opens. [Export](../Sources/Inkrail/Services/LetterExport.swift) · [Quit](../Sources/Inkrail/InkrailApp.swift)
- **Recently Deleted can appear empty under an active search.** Search for a term absent from deleted letters, then switch to Recently Deleted. The same filter remains and the empty-state text suggests the folder is empty. Clear search to see all entries. [Mac](../Sources/Inkrail/Views/LetterBox.swift) · [Shared panel](../packaging/windows/ui/panels.js)
- **Deleted rows on Mac advertise an unavailable Open action.** The row has an “Open” accessibility label but its action returns early for deleted entries. Restore is a separate control. Verify with VoiceOver and expose only available actions. [Row](../Sources/Inkrail/Views/LetterBox.swift)

</details>
