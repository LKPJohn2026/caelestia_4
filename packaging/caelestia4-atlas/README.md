# Atlas 1.3.1 package notes

This package keeps the pinned C++ release. Standard transfers and the built-in rsync engine preserve an occupied destination and number the incoming item, starting with `name (2)`. A file that appears after name selection can make the operation fail safely.

**Custom commands can overwrite existing files.** A custom copy receives the selected files together. Moves first try a normal rename and pass the remaining files together. The command runs in the real destination directory, which is also the value of `%d`. Its overwrite, deletion, failure and cancellation behavior depends on the command. A successful custom move authorizes Atlas to remove the sources. Use the standard engine if you need Atlas to enforce collision handling.

On filesystems without atomic no-replace rename, Atlas tries an exclusive hard link followed by unlink for files. This can fail when hard links are unavailable. For folders, Atlas refuses copy or move into or within such a filesystem, single or bulk rename, extraction that places a folder there, and restoration of a folder from Trash to that filesystem.

Plain copies report skipped sockets, pipes and other special entries in Operations. Cross-filesystem moves and transfers to Trash refuse special entries when a copy is required. Cross-filesystem moves are slower because Atlas waits for the staged copy and published destination to sync before removing the source.

Undo sends a populated new folder or a changed new file to Trash. Redo restores the saved item. If the item was removed or Trash was emptied, Atlas reports the missing item and drops that history entry. Press Undo or Redo again to continue. If a case-only rename is interrupted, look beside the original for a visible recovery name such as `name.atlas-rename-0`.

## Deferred review items

- **M2** — Killing Atlas mid-copy can leave a hidden `.atlas-XXXXXX` staging directory. Inspect leftovers before deleting anything.
- **M3** — Standard cross-filesystem moves can lose modification times, extended attributes, directory modes, hard-link relationships and sparse allocation.
- **M4** — A copy can silently omit names that are not valid UTF-8 and still report completion.
- **M5** — Numbering a name longer than about 250 bytes can exceed the filesystem’s component limit and fail.
- **M6** — Two simultaneous pastes of the same name can cause the second paste to fail.
- **M7** — Source cleanup can fail partway through a move, leaving a partially deleted source beside the complete copy. Check both locations before retrying. After a partial trash operation, check Trash before emptying it.
- **M9** — A numbered name can acquire another suffix, as in `x (2) (2).txt`.
- **M10** — Media tools pick a free output name, then run `ffmpeg -y`. A file created under that name between the check and the write can be overwritten.

## Checks

Run `makepkg --cleanbuild --check` as an ordinary user. The offscreen CTest links the real file operations with test-only failure injection and disables mounted-volume discovery for Empty Trash. It covers destination clashes, unsupported rename flags, case aliases, interrupted rename recovery, failed sync, undo and redo including missing items, special files, rsync batching, custom command failure and the path returned to Move to New Folder. The drop handler is checked in source. Real case-folding, network mounts and interactive drag-and-drop need separate guest tests.
