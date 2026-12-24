## What's new in filey 3.6.0

### filey reads your videos itself
filey now reads the resolution, codecs, audio channels and subtitles of **MKV, WebM, MP4, M4V and MOV** files directly. It used to run a separate program, ffprobe, for every file. ffprobe is now needed only for other kinds of video, and for the odd file filey isn't sure about.

This also corrects some names: a video whose subtitles or sound are stored ahead of its picture no longer gets a name with `SUBRIP` or `EAC3` as its video codec and `N/A` as its height.

### filey updates your MKVs itself
After renaming an MKV, filey gives it its new title, turns on its first English subtitle track and records its release group, now without needing mkvpropedit.

- The picture and sound are not touched. Each change is read back and checked, and undone if anything is wrong.
- A file with an unusual layout, or an incomplete download, is left to mkvpropedit as before.
- Other tags describing the file, such as comments, are now **kept**. They used to be lost.

### Fixes
- After you emptied a table, such as the Log, filey kept it locked, so a second copy of filey couldn't make changes to it. It is now unlocked straight away.
- If something went wrong while emptying a table or opening the tables at startup, the mouse pointer could stay an hourglass. It now goes back to normal.
- A grid could occasionally stop updating after an error. This has been fixed in several places.

Much of filey's internal code has also been tidied, so that it cleans up after itself reliably when something goes wrong.

The changes are in both the Linux and Windows builds.
