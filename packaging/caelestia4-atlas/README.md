# Atlas 1.3.1 package notes

This package keeps the pinned C++ release. Standard transfers and the built-in rsync engine preserve an occupied destination and number the incoming item, starting with `name (2)`. A file that appears after name selection can make the operation fail safely.

**Send To → Bluetooth** opens the device picker in the running caelestia4 shell. Confirm the selection there to start sending. If the shell is unavailable or busy, Atlas opens Operations with a message. It never falls back to another sender. Atlas passes the absolute paths in one JSON object (`{"paths":["/tmp/a","/tmp/b"]}`) to prevent `qs` from splitting the list into separate arguments. Local process inspection can briefly show filenames. Atlas refuses names containing the Unicode replacement character because it cannot distinguish them from incorrectly decoded filenames.

**Custom commands can overwrite existing files.** A custom copy receives the selected files together. Moves first try a normal rename and pass the remaining files together. The command runs in the real destination directory, which is also the value of `%d`. Its overwrite, deletion, failure and cancellation behavior depends on the command. A successful custom move authorizes Atlas to remove the sources. Use the standard engine if you need Atlas to enforce collision handling.

On filesystems without atomic no-replace rename, Atlas tries an exclusive hard link followed by unlink for files. This can fail when hard links are unavailable. For folders, Atlas reserves the destination name by creating an empty directory, then renames the incoming folder over that reservation. A competing entry at reservation time or a writer adding contents before the rename stops the operation. Atlas never merges those contents. A failure or interruption can leave an empty reservation behind. The fallback requires the filesystem to support renaming a directory over an empty directory. Another program can swap in an empty directory between the identity check and the rename. In that narrow window, the rename can replace the other empty directory.

Plain copies report skipped sockets, pipes and other special entries in Operations. Cross-filesystem moves and transfers to Trash refuse special entries when a copy is required. Cross-filesystem moves keep the per-item sync checks. Flushing the staged copy and the published destination before removing the source can make large selections slower.

For built-in cross-filesystem moves, including rsync and Trash, Atlas records the source entries before copying. The standard engine takes file metadata from the open file so a save by rename during open can succeed. After publishing and flushing the destination Atlas checks identity, size and nanosecond timestamps again.

Atlas also compares file contents before removal when a file changed within about two seconds of the snapshot, a hard link’s change time moved or the filesystem lacks a trusted change time. Only ext4, btrfs, XFS and tmpfs count as trusted, so moving files off any other filesystem (NTFS, FAT, network mounts) reads them a second time and takes longer. On FAT and exFAT a new inode number alone does not indicate an edit. A difference or a failed comparison keeps the source. It removes matching files individually and removes folders only when empty. Operations reports how many items stayed in the source because they changed or could not be copied and lists up to three names. A folder kept as a whole counts as one item. Undo restores the staged version beside a retained item using a numbered name.

While comparing files, Operations shows “Checking the copy of” with the filename and progress for that file. Cancel stops the check between reads. The copy is complete. Everything not yet moved stays in the source. Files already moved stay at their destinations. If you cancel during a restore check, the Trash entry remains available.

A memory-mapped write during the move can leave timestamps unchanged and be lost. Checking a name and unlinking it are separate system calls, so pause writers when you need an exact snapshot. As with a cross-filesystem `mv`, programs that keep a file open can still write to the old file after the move. Those writes are lost when the last handle closes if no other hard link remains.

Undo sends a populated new folder or a changed new file to Trash. Redo restores the saved item. If the item was removed or Trash was emptied, Atlas reports the missing item and drops that history entry. Press Undo or Redo again to continue. If a case-only rename is interrupted, look beside the original for a visible recovery name such as `name.atlas-rename-0`.

## Deferred review items

- **M2** — Killing Atlas mid-copy can leave a hidden `.atlas-XXXXXX` staging directory. Inspect leftovers before deleting anything.
- **M3** — Standard copies and cross-filesystem moves preserve modification time when the destination allows it, to the precision it supports. They can still lose extended attributes, directory modes, hard-link relationships and sparse allocation.
- **M4** — A copy can silently omit names that are not valid UTF-8 and still report completion.
- **M5** — Numbering a name longer than about 250 bytes can exceed the filesystem’s component limit and fail.
- **M6** — Two simultaneous pastes of the same name can cause the second paste to fail.
- **M7** — Source cleanup can fail partway through a move, leaving a partially deleted source beside the complete copy. Check both locations before retrying. After a partial trash operation, check Trash before emptying it.
- **M9** — A numbered name can acquire another suffix, as in `x (2) (2).txt`.
- **M10** — Media tools pick a free output name, then run `ffmpeg -y`. A file created under that name between the check and the write can be overwritten.

## Checks

Run `makepkg --cleanbuild --check` as an ordinary user. The offscreen CTest links the real file operations with test-only failure injection and disables mounted-volume discovery for Empty Trash. It covers destination clashes, unsupported rename flags, folder reservation and cleanup races, case aliases, interrupted rename recovery, failed sync, edits during staging, added and removed files, replaced links, subsecond timestamps, save by rename, simulated FAT and exFAT metadata, hard-link edits, refused timestamp updates, undo and redo including missing items, special files, rsync batching, custom command failure and the path returned to Move to New Folder. The drop handler is checked in source. Real case-folding, network mounts and interactive drag-and-drop need separate guest tests.
