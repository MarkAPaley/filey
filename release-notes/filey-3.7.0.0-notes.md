## What's new in filey 3.7.0

### Drop a whole folder
You can now drop a folder onto the list, not only files. filey adds every video in it and its subfolders, together with their `.idx`, `.nfo`, `.srt` and `.sub` files, so one drop can take in every season of a show.

- Other files in the folder, such as `cover.jpg`, are left out. So are hidden files, and subfolders that are only links to somewhere else.
- You can drop several folders at once, or files and folders together.

In earlier versions, a dropped folder only added a row with the folder's own name.

### Subtitles and .nfo files stay with the right video
filey now matches these files to their video by name: `Episode 2.idx` and `Episode 2.en.srt` both go with `Episode 2.mkv`, and so does a file of that name in a `Subs` folder beside it. It used to go by their order in the list, so a file listed ahead of its own video could be given another episode's name.

If no video has a matching name, filey still uses the video listed just before the file, but only if both are in the same folder. Otherwise the file is not renamed.

The changes are in both the Linux and Windows builds.
