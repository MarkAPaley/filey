## What's new in filey 3.5.3

This release also includes everything from 3.5.2, which was published only in the Microsoft Store.

### Documents in your language
- The **Readme** and the **Privacy Policy** are now translated into all 11 of filey's other languages. filey shows them in the language chosen under **Settings > Language**, and switches when you change it.
- The **Privacy Policy is rewritten** in plain language. It now also covers the Browser tab, how filey identifies itself to web sites, and exactly what filey keeps on your computer.

### Menus
- **Settings** (fonts, new file names, language) and **Tools** (formerly Maintenance) now sit beside **File**.
- A duplicate menu item and a hidden one that did nothing are gone.

### Source Code tab
- The source files are now in **alphabetical order**, and a box above them **filters the list as you type**: Enter opens a file, Escape shows the whole list again.

### Wine and Linux
- **Japanese, Korean and Chinese text no longer shows as empty boxes under Wine.** filey links an installed Linux CJK font (such as Noto Sans CJK or WenQuanYi) into Wine by itself; restart filey once when it tells you to.
- Numbered lists in the Readme now line up with their text on Linux.

### Portable use
- A `filey.ini` file beside the program makes filey **portable**: it keeps its settings in that file, and its other data in a `filey-data` folder beside it. **Delete ini file** keeps filey portable.

### Fixes
- Closing filey just after clicking a link in the **Browser** tab could crash it.
- The Readme now names the **Rename Matched Files** button correctly.
- The list of trusted certificate authorities used for secure downloads on Windows is updated.
