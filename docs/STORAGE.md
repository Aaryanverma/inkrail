# Choose where Inkrail saves your letters

[Back to the user guide](../README.md#your-letters)

Inkrail saves your library locally. **Make it yours → Storage** shows the
current folder, including a custom location.

| Platform | Default library folder | Open the current folder |
| --- | --- | --- |
| macOS | `~/Library/Application Support/Inkrail/` | **Writing → Show Local Files** |
| Windows | `%APPDATA%\Inkrail\Library` | **Make it yours → Storage → Show in File Explorer** |
| Linux | `$XDG_DATA_HOME/Inkrail/Library` (normally `~/.local/share/Inkrail/Library`) | **Make it yours → Storage → Show in file manager** |

Each letter has one main file in the library. Autosave, backup, search, deletion
and restore cover all its pages. Every export includes all pages in one file.

To move one letter between computers, choose **File → Export Markdown…**
on Mac. On Windows or Linux, press **Alt+F** and choose **Export Markdown…**. Import the saved
`.md` file with **⌘O** on Mac or **Ctrl+O** on Windows or Linux. Markdown preserves
page breaks, formatting, Polaroids and their captions, and the wax seal when you
reimport the letter into Inkrail. The Markdown file includes the square photos
and any gold impression, so you can move the original images.
**Export Text…** separates pages with form feeds and includes the inscription or “Sealed” for an image seal.
**Export Letter as PDF…** preserves the finished stationery, photos and
line wrapping, with the seal at the end of the last page.
**Export Text-Only PDF…** and **Export Rich Text (RTF)…**
keep the formatted letter body without the stationery, photos, captions or seal.
Choose RTF to edit the copy in a word processor.

Inkrail saves each distinct square photo once in the library’s **Photos**
folder. Letters and earlier versions share those files. Keep **Photos** with
the rest of your library when backing up, moving or restoring it. Use an
up-to-date version of Inkrail on every computer that opens the library.
Older versions may omit photos when saving a letter.

If a letter arrives before its photos, you can keep writing. Inkrail
reserves their places and captions through autosaves. Wait for **Photos**
to finish syncing, then reopen Inkrail to see the pictures. Check that
each photo is visible before exporting or sharing. Only available photos
can be included. If a photo is still missing, restore it from a backup.

Letters with embedded photos still open. Inkrail switches them to shared
photo files the next time you save. Existing backups and earlier versions
keep their original format until they rotate out.

## Choose a different folder

1. Open **Make it yours → Storage → Change Location…**.
2. Choose an empty folder outside the current library, or create one in the
   chooser. Pick a writable folder that will be available whenever you open Inkrail.
3. Inkrail saves any pending writing, copies the complete library and verifies
   the copied contents before switching locations. If saving or copying fails,
   the current location remains selected and Inkrail shows an error.
4. Check the new path in Storage. Future saves, deletion and restore use that
   folder, including after you quit and reopen the app.

Use one running copy of Inkrail per library. Back up the whole current library
folder, including **Letters**, **Photos**, **Recently Deleted**, **History**, previous saved copies
(`.json.bak`) and any **Recovery** files. Inkrail leaves the old library in
place when it switches folders. Use the new folder for future backups.

If a copy fails, some files may already be in the destination. Retry with a
fresh, empty folder. Appearance and sound settings stay on the computer.
Windows keeps them in `%APPDATA%\Inkrail\preferences.json`.

On Linux the preferences file is beside the default `Library` directory at
`$XDG_DATA_HOME/Inkrail/preferences.json`. Package upgrades and removal affect
the application under `/opt/inkrail` and its system launcher. Before starting a
new Linux profile, you can copy a backup of your existing library into its
empty `Library` folder. Keep `Letters`, `Photos`, `Recently Deleted`, `History` and any
`Recovery` directory together. Use Markdown import to add individual letters to an existing library.

### Upgrade from a Linux preview

Close the preview before opening the new build. PR #7 used the current
`$XDG_DATA_HOME/Inkrail` profile. The Python preview from PRs #8 and #10 used
lowercase `$XDG_DATA_HOME/inkrail`. With the usual XDG settings those folders
are `~/.local/share/Inkrail` and `~/.local/share/inkrail`.

On the first default launch, if the uppercase profile does not exist, Inkrail
copies the lowercase preview's preferences, letters, backups, Recently Deleted
and Recovery into the new profile. An external library you selected stays
selected. Keep its drive connected. The preview's files remain available. If a
copy fails, close the preview, check the reported path and available disk space,
then reopen the new build to retry.

If you used a custom profile, the existing `inkrail --profile /path/to/profile`
command opens that profile in place. Close the preview before using the same
profile with the new executable.

If you already wrote letters in both profiles, back up both folders and any
custom library first. Open the preview, export the letters you want as
Markdown, close it, and import those files in the new desk. Keep the backups
for seals, preferences and previous revisions. The preview installer placed
program files and writing in the same lowercase directory. Reinstalling that
preview or deleting its installation directory can delete the writing there.

Both previews could install a personal launcher. If opening Inkrail from the
menu or terminal still starts the preview after installing a DEB or RPM, run
`/usr/bin/inkrail` directly. Check `command -v inkrail` and the `Exec=` line
in `${XDG_DATA_HOME:-$HOME/.local/share}/applications/inkrail.desktop`.
If they point to a preview, move that desktop entry and its
`~/.local/bin/inkrail` symlink to a backup folder, then reopen the system
launcher. Leave the lowercase profile in place.

### Bring a Mac library to a new Windows installation

Before first launch on Windows, close Inkrail on both computers and back up the
Mac library. Copy its **contents** into a new or empty
`%APPDATA%\Inkrail\Library` folder on the PC. The resulting folders should be
`%APPDATA%\Inkrail\Library\Letters` and `%APPDATA%\Inkrail\Library\Recently Deleted`,
with **Photos**, **History** and **Recovery** alongside them if present. If you already have letters in
your Windows library, use Markdown export and import to bring in individual letters.

### Windows Store upgrades

The updated Store package saves letters in the same default folder as the
portable app. Letters created there survive uninstall. When upgrading an older
Store installation, install the update over the existing app and open it once
before uninstalling. On first launch it can recover files that Windows kept in
the previous package’s private storage. Uninstalling the older package first
can erase those files.

If the old Store and portable profiles contain different versions of the same
file, the upgrade keeps the Store version active and saves the other version
beside it. The recovery notice lists those paths. Include them when backing up
the library.

### iCloud Drive on Mac

You can choose a library folder in iCloud Drive. iCloud handles syncing
outside Inkrail. Keep a separate backup and use one Mac at a time to edit
the library.

## Recover earlier writing

While a letter is open, **Undo** (⌘Z or Ctrl+Z) takes you to the page you edited.
Turning pages keeps Undo and Redo available. Opening another letter or quitting
ends that undo history.

For writing you saved earlier, including before a restart, open the **letter box**
(⇧⌘O or Ctrl+Shift+O). Choose the clock beside the letter for **Earlier versions**.
Pick a version to preview its text and photos, then choose **Open Copy**. Inkrail saves a
new letter with all its pages, formatting, photos, private title and seal. The original
letter keeps your latest edits.

Inkrail checks the previous save (`.json.bak`) and keeps up to 20 older versions
per letter in the library’s **History** folder. Ten slots hold recent edits.
Ten are reserved for checkpoints, including the writing before you clear a
page or cut at least a quarter of the letter. During ordinary editing, Inkrail
keeps a checkpoint about every five minutes. Blank versions and consecutive
duplicates are skipped. Older versions eventually rotate out. Only writing
that reached disk can appear here.

## Recover a changed or damaged letter

If another app, backup or sync service replaces an open letter, Inkrail checks
its saved contents before writing. If Inkrail reports that the saved copy
changed, export your open edits as Markdown, then reopen Inkrail to see the
version on disk. Import your exported file to keep both versions in the letter box.
On Windows, and on Mac disks that support atomic file exchange, Inkrail also
checks for changes made as it replaces the file. If the notice says your edits
were saved, it gives the path to the other version.

If a letter’s main file is missing or damaged, Inkrail looks for its matching
`.json.bak` and shows a notice when it opens that copy. This also applies in
Recently Deleted. Restore brings the readable copy back to Letters.

## Recently Deleted keeps letters for 30 days

Open the letter box with **⇧⌘O** on Mac or **Ctrl+Shift+O** on Windows or Linux.
Choose **Recently deleted**, then **Restore** beside the letter within
30 days of deletion.

Restore also brings back access to the letter’s earlier versions. After 30 days,
Inkrail permanently removes the deleted letter, its backup and its history.
Inkrail checks when opening, hourly while running, and before
showing Recently Deleted or restoring a letter. If the app is closed at expiry,
cleanup waits until the next launch.

Photos can arrive before their letters, too. When Inkrail first finds a
photo unused by any letter, backup, earlier version, deleted letter or
recovery copy, it keeps it for at least 30 days. A later check must confirm
it is still unused before removal. Finding a reference cancels the countdown.
If Inkrail cannot check all copies, it keeps the photos and tries again later.

The countdown for deleted letters starts on the deletion date. Letters
deleted before this feature get 30 days from their first check in the updated
app. Missing or invalid deletion dates also receive a fresh window. Restore
stops the countdown; a later deletion starts it again.

This cleanup applies only to Recently Deleted in the current library. Active
letters, their `.json.bak` files, Recovery files and old library folders kept
after changing location are unaffected. Deletion dates move with the library,
so choosing a custom location does not reset the countdown.

Small `.trashinfo` files beside deleted letters record their deletion dates.
Keep them and any `.transfer` files with the library when backing it up.
Inkrail checks for interrupted moves before applying the deadline and reunites
matching files when it can verify them. If cleanup fails, the app shows a notice
in Recently Deleted and retries later.

## Keep your library available

Use **Change Location…** to move your library. Inkrail remembers the selected
path and reports when the folder is unavailable.

If Inkrail opens without your library, reconnect the drive or use **Make it
yours → Storage → Locate Library…** to select a moved folder or backup. Choose
the folder that contains both `Letters` and `Recently Deleted`. Inkrail checks
the folder before switching. Drafts you wrote during this offline session
will be saved there as new letters. The selected copy becomes your active
library, including its existing deletion deadlines.

If the drive disconnects while Inkrail is already open, reconnect it at the
original path and save again. **Export unsaved writing before closing**.
If a save fails because the disk is full or
unwritable, free space or fix access, then save again. A failed save is never
reported as successful.

Include the current library folder in your regular backups. Previous saved
copies and the old folder left after relocation are useful fallbacks, but they
do not replace a separate backup.

## If you used the earlier symbolic-link workaround

On macOS, you can keep a working symbolic link. The
location chooser can copy the library from the linked location into a new,
empty folder. After a successful change, Inkrail uses the new path directly.
Keep both the old link and its target until you have checked your new library
and backups; neither is removed by Inkrail.

If returning to a previously used folder, keep its old contents as a separate
backup first and select an empty destination. The chooser will not overwrite
the earlier library with newer writing.
