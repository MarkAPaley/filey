## What's new in filey 3.5

### Now in 11 more languages
filey now speaks German, Spanish, French, Italian, Japanese, Korean, Dutch, Polish, Brazilian Portuguese, Russian and Simplified Chinese, as well as English. Choose one under **File > Language**.

### Safer downloads
- The Windows builds now include **OpenSSL 3.5** (long-term support until 2030), replacing OpenSSL 1.0.2, which stopped receiving security fixes in 2019. They're built from OpenSSL's official, signature-checked source.
- Web sites' **security certificates are now checked**, using Mozilla's current list of trusted certificate authorities on Windows and the system's own list on Linux.
- Leftover copies of the old OpenSSL 1.0.2 files are removed automatically.
- Downloads now identify themselves honestly as filey, with its version and your system.

### Better file names
- **Resolution labels now follow the usual convention** used by release names, Plex and Kodi. Widescreen shows are stored with the black bars cropped off, so a full-HD 2:1 episode is 1920×960. It's now named **1080p** instead of 960p.

### Updated video tool
- **ffprobe is updated to FFmpeg 9.1**, built specially for filey: 14 MB instead of 50 MB, and it **still runs on Windows 7**. It reports exactly the same details as before.

### Choosing a show
- When a show can't be matched automatically, the show list now opens **filtered to the likely candidates**, built from the file's title. A file starting "Partners…", for example, opens on the shows called *Partners*.
- The **Select This Show** panel appears only when a choice is needed, and no longer disappears or cancels itself.
- Clearing the filter box shows the whole list again without cancelling your choice.

### Working with the file list
- **Clearing the list while episodes are being looked up now works.** Previously, new files dropped afterwards could be silently ignored.
- Files dropped while filey is still busy now produce a status message instead of nothing.
- The **show-list import can be cancelled** from the Progress tab.

### Linux
- If ffprobe or MKVToolNix is **missing or broken** on your system, filey uses its own Windows copies through Wine, kept in filey's settings folder. It never installs anything into your system.

### Reliability
- "**Don't show this message again**" now works reliably for each message.
- Unexpected internal errors are now **reported** instead of being silently skipped, so problems can be found and fixed.
- Many smaller fixes and improvements.

### For people building filey from source
- See **Building from Source** in the README. `filey-src.zip` is attached to every release, at the fixed link `releases/latest/download/filey-src.zip`.
