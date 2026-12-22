# Try Loaf alongside Atlas

This optional package is outside the default installation. Build from this directory as a regular user with the listed dependencies installed.

```bash
makepkg --cleanbuild --check
```

After installing the resulting archive, open **Loaf** from the launcher or run `loaf`. Super+E, the folder association and the configured explorer stay with Atlas. Wormhole remains the file chooser with GTK fallback. The package omits Loaf’s MIME registration, portal descriptor and D-Bus activation service. Running Loaf also leaves the Show in Folder service (FileManager1) alone.

The pinned build defaults automatic updates and SMB discovery to off. Existing preferences still apply. Both sharing features retain upstream behavior and start off. Enabling link sharing can expose files over the network.

A normal name collision keeps Loaf’s conflict dialog. **Keep Both** selects a numbered name. **Replace** puts the previous item in Trash. Loaf refuses Replace when it cannot trash the previous item. A failed trash operation leaves permanent deletion as a separate action.

Plain copies skip sockets, pipes and other special entries and report the skipped count. A move requiring a copy refuses a tree containing those entries. On mounts without atomic no-replace rename, ordinary moves use an exclusive copy and flush before deleting the source. Rename and Replace can still be refused there. Moving many small files across filesystems can be slower because Loaf flushes each file before deleting its source.

For a copy-based move, including **Replace**, Loaf remembers the source entries before reading them. After the destination is published and flushed, it checks each entry again and removes unchanged files and empty directories only. For files changed within about two seconds of the snapshot, hard links whose change time moved and filesystems without a reliable change time, Loaf compares the source bytes with the published copy before deleting. If the bytes differ or the comparison fails, Loaf keeps the source. On FAT and exFAT, a new inode number alone does not mean the file changed.

Copy-based moves from NTFS, FAT, exFAT and network drives always compare files before removal. Reading both the source and the completed copy can make large moves take longer. Operations shows which copy Loaf is checking and how much it has checked. If you cancel during this check, Loaf keeps the current source file and the completed copy. Files already moved stay at the destination.

The completion message counts changed and added entries kept at the source. A folder kept as a whole counts as one item. Undo of an ordinary move restores the copied version beside retained edits under a numbered name. Replace keeps the previous destination in Trash as before.

Loaf preserves the original modification time where the filesystem supports it. A memory-mapped write during a move can leave timestamps unchanged and be lost. A writer can also change a file between the final check and unlink. Programs that keep a source file open can still write to its old inode after the move. Those writes will not reach the destination. Pause active writers if you need an exact snapshot.

Items trashed on tmpfs do not appear in Loaf’s Trash view.

The package runs upstream and regression tests against a disposable home before packaging.
