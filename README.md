# Local Content Scanner

A Windows tool that finds possible 18+ images and videos in a folder so you can review them. Scanning happens entirely on your PC: nothing is uploaded, and your files are never deleted, moved or renamed.

## Two ways to scan

| | Scan | Visual AI Scan |
|---|---|---|
| **Checks** | File and folder names, against a list of keywords | The pictures themselves, using the [NudeNet](https://github.com/notAI-tech/NudeNet) AI model |
| **Speed** | Fast | Slower; can use the graphics card |
| **Needs Python** | No | Yes |
| **Misses** | Files with ordinary names | Anything the AI gets wrong |

Results are suggestions. Both scans can flag harmless files or miss explicit ones, so always review before acting.

## Features

- Scans images and videos. Videos are checked by sampling frames (20 by default, adjustable).
- Uses the graphics card and processor together (NVIDIA, AMD and Intel).
- Shows a confidence score, with an adjustable AI threshold.
- Hides previews by default until you choose to reveal them.
- Skips folders and file types you choose, in both scans.
- Exports password-protected reports, with or without thumbnails.
- Has a dark theme.

## Install

You need Windows 10 or 11.

1. Install [Python 3](https://www.python.org/downloads/windows/) and select **Add Python to PATH** during setup.
2. Download this repository (**Code > Download ZIP**) and extract it.
3. Double-click `Install-LocalContentScanner.bat`. It downloads the AI packages, sets up the graphics card and starts the scanner.

After that, start it with `Run-LocalContentScanner.bat`. Scanning works offline.

If you only want the name-based Scan, skip the setup and run `Run-LocalContentScanner.bat` directly.

## Use

1. Choose a folder.
2. Click **Scan** or **Visual AI Scan**.
3. Review the results. You can preview a file, open it, or show it in Explorer.
4. Export a report if you need one. **Open report** reads it again with the same password.

### Skipping folders and file types

Separate entries with commas.

- **Ignore folders:** a name such as `Work` skips every folder with exactly that name inside the scanned folder. A full path such as `D:\Photos\Work` skips only that folder.
- **Ignore extensions:** for example `.gif, .webp`.

### Supported files for Visual AI Scan

- **Images:** JPG, JPEG, JFIF, PNG, GIF, BMP, WEBP, TIF, TIFF, AVIF
- **Videos:** MP4, MKV, AVI, MOV, WMV, WEBM, M4V

## Graphics card

The installer sets this up for you. To run it again, close the scanner and double-click `Setup-GPU.bat`. If the card can't be used, scans continue on the processor.

To check it, run this in the scanner folder:

```
py -3 visual_scan.py --check
```

## Files

| File | Purpose |
|---|---|
| `AdultContentScanner.ps1` | The scanner window and the name-based scan |
| `visual_scan.py` | The AI scan |
| `Install-LocalContentScanner.bat` | First-time setup |
| `Run-LocalContentScanner.bat` | Starts the scanner |
| `Setup-GPU.bat` | Graphics card setup |
| `Setup-VisualScan.bat` | Installs only the AI scan packages |
