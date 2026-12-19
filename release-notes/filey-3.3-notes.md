version 3.3 - 32-bit Windows build, accent-aware title sorting, AppImage auto-update

- New 32-bit Windows build (win32 zip), alongside 64-bit Windows, MSIX and Linux AppImage.
- Each Windows build now extracts the OpenSSL DLLs for its own CPU, so a 32-bit and a 64-bit copy can share the same settings folder.
- Show titles with accents now sort with their unaccented spellings ("Élite" with "Elite", "À La Carte" with "A La Carte"). Existing show lists are converted automatically.
- The Linux AppImage can now update itself from GitHub Releases (via the .zsync file).

SHA-256 checksums are in filey-3.3.0.0-SHA256SUMS.txt.
