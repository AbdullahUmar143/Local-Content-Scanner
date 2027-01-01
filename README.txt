LOCAL CONTENT SCANNER

This is a review-only Windows tool. It scans the folder you select and flags possible 18+ images and videos in two ways: Scan checks file and folder names for common keywords, and Visual AI Scan looks at the pictures themselves.

Visual AI mode:
- The original Scan button remains available for fast filename/folder matching.
- Visual AI Scan inspects image pixels locally using NudeNet and reports a confidence score.
- It supports JPG, JPEG, JFIF, PNG, GIF, BMP, WEBP, TIF, TIFF, AVIF, plus MP4, MKV, AVI, MOV, WMV, WEBM, and M4V videos.
- Videos are checked by sampling frames (20 by default; change it with Video frames), so results are a review aid rather than a guarantee.
- Select an image result and use Preview selected. Previews are hidden by default; enable Show unblurred preview only when you want to view the image.
- Preview frames from videos are kept in the Windows temp folder while the scanner is open and removed when you close it.
- It does not upload, delete, move, or rename files. AI results are suggestions and can be wrong.

Skipping folders and file types:
- Ignore folders and Ignore extensions work for both Scan and Visual AI Scan. Separate entries with commas.
- A folder name such as Work skips every folder with exactly that name inside the scanned folder. A full path such as D:\Photos\Work skips only that folder.

Graphics card + processor:
- Visual AI Scan can use the graphics card and the processor at the same time. Each takes the next picture or video frame as soon as it is free.
- Double-click Setup-GPU.bat once to turn this on (needs internet once). It works with NVIDIA, AMD and Intel graphics on Windows 10/11.
- After a scan, the status line shows how many AI checks each one did.
- If the graphics card cannot be used, the scan continues on the processor.

Privacy:
- Files stay on your PC.
- Scanning does not use the internet. Only the setup files do, to download the AI packages.
- Nothing is deleted, moved, or renamed.
- Results are only suggestions. Scan reads names only, so it misses renamed files. Visual AI Scan can flag harmless pictures or miss explicit ones.

How to run:
1. Right-click AdultContentScanner.ps1 and choose "Run with PowerShell".
2. Choose a folder.
3. Click Scan.
4. Review results, or export them to a password-protected report. Use Open report to read it again.

To enable Visual AI Scan:
1. Install Python 3 for Windows from https://www.python.org/downloads/windows/ and select "Add Python to PATH" during setup.
2. Double-click Setup-VisualScan.bat once. It installs the local NudeNet model package.
3. Start the scanner with Run-LocalContentScanner.bat.
4. Choose a folder and click Visual AI Scan.

If Windows blocks script execution, open PowerShell in this folder and run:
  powershell -ExecutionPolicy Bypass -File .\AdultContentScanner.ps1
