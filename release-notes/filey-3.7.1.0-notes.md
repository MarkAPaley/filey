## What's new in filey 3.7.1

### Episode numbers come from the file's own name
filey could take a number in a folder's name for the episode number, even when the file's name had one of its own. On a drive mounted as `/mnt/5E2DD3F5241A3DF1`, `Even.Stevens.101.Swap.Com.avi` was read as S52E41 instead of S01E01, and so was every other file like it.

- The file's name is now read first. A folder's name is used only when the file's name has no episode number.
- Digits alone in a folder's name, such as a drive's ID or a year, are never taken for an episode number. A folder named like `Show.S02E03` still works.

The change is in both the Linux and Windows builds.
