# Bundled ffmpeg binaries

Havok ships its own `ffmpeg` and `ffprobe` so audio import works without a
system install. Drop the four binaries below into this directory before
building. The code transparently falls back to PATH lookup if a file is
missing, so a partial setup will still work on machines that have system
ffmpeg installed.

## Required files

| Filename         | Platform | Source (static build)                          |
|------------------|----------|------------------------------------------------|
| `ffmpeg-linux`   | Linux    | https://johnvansickle.com/ffmpeg/              |
| `ffprobe-linux`  | Linux    | https://johnvansickle.com/ffmpeg/              |
| `ffmpeg.exe`     | Windows  | https://www.gyan.dev/ffmpeg/builds/ (essentials) |
| `ffprobe.exe`    | Windows  | https://www.gyan.dev/ffmpeg/builds/ (essentials) |

Use the *essentials* build on Windows and the *static* build on Linux —
they include only what's needed and stay under ~80MB each.

## Notes

- The Linux binaries should have execute permission preserved in git (the
  resolver also runs `chmod +x` on first extract, so this is belt-and-braces).
- On first run the binary is extracted from the Flutter asset bundle into
  `<applicationSupport>/bin/` and reused on subsequent runs.
- Total bundle impact: ~160MB across both platforms.
