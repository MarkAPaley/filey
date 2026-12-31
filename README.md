# Filey - TV Episode File Manager

![Filey Logo](./filey64.png)

**Transform your messy TV episode files into perfectly organized, consistently named collections.**

## What is Filey?

Filey automatically renames and organizes your TV episode video files with consistent, professional naming conventions. No more manually typing episode titles or guessing season/episode numbers!

[More Information](https://github.com/MarkAPaley/filey/blob/master/README2.md)

### Before Filey:

```
random.file.name.mkv
Some.Show.S01E01.terrible.naming.avi
episode_1_season_2_bad_quality.mp4
```

### After Filey:

```
Game of Thrones S01E01 Winter Is Coming.mkv
Breaking Bad S02E01 Seven Thirty-Seven.mkv
The Office S03E01 Gay Witch Hunt.mp4
```

## Key Features

✅ **Smart Episode Detection** - Automatically identifies season/episode numbers from various naming formats  
✅ **Online Episode Lookup** - Downloads episode titles and information from online databases  
✅ **Daily Shows** - Names soap operas and other daily shows by air date, so they sort in the order they aired, and keeps their episode numbers too  
✅ **Your Own Notes** - Keeps anything you put in {curly braces} in a file name, exactly as you wrote it, after the episode title: `Show S01E02 {Tony gets shot}.mkv`  
✅ **Batch Processing** - Handle many files at once  
✅ **Video Analysis** - Embeds episode information (name and number, codec, resolution, audio channels, subtitle, and release group) directly into mkv title metadata, to display at top of VLC screen  
✅ **Format Support** - Works with all major video formats (MKV, MP4, AVI, etc.)  
✅ **Cross-Platform** - Runs on Windows, Wine, and Linux  
✅ **Safe Operation** - Preview changes before applying them  

## Quick Start

### System Requirements

- **Windows:** Windows 7 or later
- **Linux:** Most modern distributions
- **Dependencies:** Automatically handles ffprobe and mkvpropedit tools

### Installation

1. Download the latest release from the [Releases page](https://github.com/MarkAPaley/filey/releases)
2. Extract the files to your preferred location
3. Run `filey.exe` (Windows) or `filey` (Linux)

### Basic Usage

1. **Add Files**: Drag and drop your TV episode files, or a folder containing them, into Filey
2. **Select Show**: Choose the TV show from the database or add a new one
3. **Review**: Preview the new file names in the list
4. **Rename**: Click "Rename Matched Files" to apply changes

## Advanced Features

### Episode Information Lookup

- Automatically downloads episode titles from online databases
- Supports major TV databases and episode guides
- Caches information for offline use
- Works out the air date of a daily show's episode even when the file has only a season and episode number. `seasons.txt`, in filey's settings folder, has the date each season began; one show is built in, and you can add others, a season a line: `Show,1,2024-09-02`

### Video File Analysis

- Detects video codec (x264, x265, etc.)
- Identifies resolution (720p, 1080p, 4K)
- Analyzes audio channels (stereo, 5.1 surround)
- Finds embedded subtitles

### Batch Operations

- Process entire seasons at once
- Handle mixed formats and naming conventions
- Maintain folder structure while renaming

### Database Management

- Built-in show database for quick access
- Add custom shows and episode information

## File Format Support

### Video Formats

MKV, MP4, AVI, WMV, MOV, MPEG, M2TS, FLV, WEBM, and more

### Subtitle Formats

SRT, SUB, IDX, NFO

## Considered and Rejected

**Merging an .mp4 and its .srt into one .mkv:** filey won't do this. Renaming is instant and can be undone; merging writes a whole new copy of every video, and can't be undone once the originals are deleted. Most players load the subtitles by themselves when the two files have matching names, which filey gives them. To merge them anyway, use [MKVToolNix](https://mkvtoolnix.download/), which is free.

**Custom file name formats:** filey's purpose is one consistent format, so that every file is named the same way. Settings > New file names offers a few fixed choices, such as dots instead of spaces. If you'd like a different format, the source code is yours to change: start with the `ComposeNewName` function in [uNewName.pas](https://github.com/MarkAPaley/filey/blob/master/uNewName.pas).

## Troubleshooting

### Common Issues

**Files not being renamed:**

- Check that files aren't currently being used by other programs
- Verify you have write permissions to the folder

**Episode information not found:**

- Ensure internet connection is working
- Try manually searching for the show name
- Check spelling of show title

**Linux wine requirements:**

- Some features may require Wine for Windows tool compatibility
- Most native Linux tools are supported when available

**Japanese, Korean or Chinese text shows as empty boxes under Wine:**

- Filey sets this up by itself when a CJK font such as Noto Sans CJK, WenQuanYi or Droid Sans Fallback is installed on Linux; restart Filey once and the text appears
- Otherwise, install one (for example `sudo apt install fonts-noto-cjk` on Debian/Ubuntu), or give Wine the Windows CJK fonts with `winetricks cjkfonts`, then restart Filey

## Privacy & Legal

- **Privacy Policy**: See [Privacy_Policy.html](https://github.com/MarkAPaley/filey/blob/master/Privacy_Policy.html)
- **License**: GNU General Public License v2+
- **Episode information**: from [epguides.com](https://www.epguides.com/) and, if you allow it, [TVmaze.com](https://www.tvmaze.com/) ([CC BY-SA](https://creativecommons.org/licenses/by-sa/4.0/))
- **Copyright**: (C) 2026–2027 Mark A Paley

## Technical Details

### Built With

- **Language**: FreePascal/Lazarus
- **Database**: dBASE format files
- **External Tools**: ffprobe, mkvpropedit
- **Architecture**: Cross-platform GUI application

### Building from Source

1. Install [Lazarus](https://www.lazarus-ide.org/) (it includes Free Pascal), with the packages `filey.lpi` uses: HtmlViewer (FrameViewer09), TurboPower Internet Pro, dbflaz and SynEdit.
2. Clone this repository.
3. Download [`filey-src.zip`](https://github.com/MarkAPaley/filey/releases/latest/download/filey-src.zip) from the latest release and save it beside `filey.lpi`. Filey embeds this file, which also carries the Windows builds of ffprobe and mkvtoolnix that Filey bundles; it is too large to keep in the repository itself.
4. Open `filey.lpi` in Lazarus and build it, or run `lazbuild --build-mode="Linux Release" filey.lpi`.

### System Integration

- Supports drag-and-drop file operations
- Integrates with system file associations
- Respects system font and theme settings

---

**Ready to organize your TV collection?** [Download Filey](https://github.com/MarkAPaley/filey/releases) and start managing your episode files like a pro!
