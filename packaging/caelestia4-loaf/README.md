# Try Loaf alongside Atlas

This optional package is outside the default installation. Build from this directory as a regular user with the listed dependencies installed.

```bash
makepkg --cleanbuild --check
```

After installing the resulting archive, open **Loaf** from the launcher or run `loaf`. Super+E, the folder association and the configured explorer stay with Atlas. Wormhole remains the file chooser with GTK fallback. The package omits Loaf’s MIME registration, portal descriptor and D-Bus activation service. Running Loaf also leaves the Show in Folder service (FileManager1) alone.

The pinned build defaults automatic updates and SMB discovery to off. Existing preferences still apply. Both sharing features retain upstream behavior and start off. Enabling link sharing can expose files over the network.

A normal name collision keeps Loaf’s conflict dialog. **Keep Both** selects a numbered name. **Replace** puts the previous item in Trash. Loaf refuses Replace when it cannot trash the previous item. A failed trash operation leaves permanent deletion as a separate action.

Plain copies skip sockets, pipes and other special entries and report the skipped count. A move requiring a copy refuses a tree containing those entries. On mounts without atomic no-replace rename, ordinary moves use an exclusive copy and flush before deleting the source. Rename and Replace can still be refused there. Moving many small files across filesystems can be slower because Loaf flushes each file before deleting its source.

Items trashed on tmpfs do not appear in Loaf’s Trash view.

The package runs upstream and regression tests against a disposable home before packaging.
