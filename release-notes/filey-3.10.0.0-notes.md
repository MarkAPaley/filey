## What's new in filey 3.10

### Your own notes are kept
Anything you put in {curly braces} in a file's name is kept in the new name, exactly as you wrote it, after the episode title:

`Show S01E02 {Tony gets shot}.mkv`

filey doesn't read notes as part of the show, episode, date or release group.

### A warning when an MKV's title can't be updated
After renaming an MKV, filey also updates the title, subtitle flags and release group inside it. If that fails, filey now tells you how many files were affected, and why. Before, it said nothing.

- On Linux, this always happens in a network folder opened through the file manager: files there can be renamed, but not partly changed. The message suggests mounting the share as a folder instead.
- Every file that couldn't be updated is listed in `error.log`, in filey's settings folder.

### Buttons say how many files
- When filey asks before renaming, the All button shows how many files are left, such as "All 47".
- The Undo button shows how many files it will undo, such as "Undo Renaming of 12 Files".

### Also
- Undo no longer includes ticked files that you had already deleted from the log.
- Lookup Episode Names is no longer left enabled when every file, subtitles included, already has its new name.
- On Windows, About > Info says when filey is the Microsoft Store package.

The changes are in both the Linux and Windows builds.
