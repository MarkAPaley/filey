## What's new in filey 3.9.2

### Faster lookups when videos have subtitle files
filey now looks up only the videos. Subtitle and .nfo files are still named after their video, in one step at the end, but no longer get a lookup of their own. In a folder where every video has a subtitle file, looking up the names takes about half the time.

- The progress count ("Processing 3 of 15 episodes...") now counts only the videos being looked up.
- A subtitle file without a video no longer makes filey search for its show, or ask you to select one.

The changes are in both the Linux and Windows builds.
