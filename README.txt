LOCAL CONTENT SCANNER

This is a review-only Windows tool. It scans the folder you select and flags image/video files when their filename or parent folder contains common 18+ keywords.

Visual AI mode:
- The original Scan button remains available for fast filename/folder matching.
- Visual AI Scan inspects image pixels locally using NudeNet and reports a confidence score.
- It supports JPG, JPEG, PNG, GIF, BMP, WEBP, plus MP4, MKV, AVI, MOV, WMV, WEBM, and M4V videos.
- Videos are checked by sampling up to 8 frames, so results are a review aid rather than a guarantee.
- Select an image result and use Preview selected. Previews are hidden by default; enable Show unblurred preview only when you want to view the image.
- It does not upload, delete, move, or rename files. AI results are suggestions and can be wrong.

Graphics card + processor:
- Visual AI Scan can use the graphics card and the processor at the same time. Each takes the next picture or video frame as soon as it is free.
- Double-click Setup-GPU.bat once to turn this on (needs internet once). It works with NVIDIA, AMD and Intel graphics on Windows 10/11.
- After a scan, the status line shows how many AI checks each one did.
- If the graphics card cannot be used, the scan continues on the processor.

Privacy:
- Files stay on your PC.
- No network connection is used.
- Nothing is deleted, moved, or renamed.
- The tool does not inspect image pixels, so results are only suggestions and may include false positives or miss renamed files.

How to run:
1. Right-click AdultContentScanner.ps1 and choose "Run with PowerShell".
2. Choose a folder.
3. Click Scan.
4. Review results, or export them to CSV.

To enable Visual AI Scan:
1. Install Python 3 for Windows from https://www.python.org/downloads/windows/ and select "Add Python to PATH" during setup.
2. Double-click Setup-VisualScan.bat once. It installs the local NudeNet model package.
3. Start the scanner with Run-LocalContentScanner.bat.
4. Choose a folder and click Visual AI Scan.

If Windows blocks script execution, open PowerShell in this folder and run:
  powershell -ExecutionPolicy Bypass -File .\AdultContentScanner.ps1
