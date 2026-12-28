## What's new in filey 3.9.1

### Fixed: files skipped during a long lookup
Scrolling the list of files, or resizing filey's window, while episode names were being looked up could make filey skip files, leaving their "To" column empty. It could also, in rare cases, have put one file's new name on another file. filey now stays on the file it is looking up.

- You can still scroll during a lookup, but the list goes back to the file being looked up.
- Renaming and undoing are protected in the same way.
- Files dropped on filey during a lookup are no longer added. Drop them again once it has finished.

### Fixed: subtitle names
- A subtitle file's language is now kept in its new name: `Episode.en.srt` and `Episode-nl.srt` keep their "en" and "nl" (written `.en` and `.nl`, which Plex and Jellyfin understand). It used to be dropped, so only one of two languages could be renamed.
- Lookup Episode Names now also names the subtitle and .nfo files that go with the videos it finds. That used to happen only when files were added.

If an earlier version left files without a new name, click Lookup Episode Names to fill them in.

The changes are in both the Linux and Windows builds.
