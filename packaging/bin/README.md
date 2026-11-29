# DRM decoder runtime (ffmpeg)

DenucziTV decrypts ClearKey DASH channels with a local ffmpeg restream.
The exact binary used differs per platform:

- **Windows**: a pinned LGPL build is bundled with the installer. Place it
  here before packaging (`packaging/bin/ffmpeg.exe`).
- **Linux**: the distribution's `ffmpeg` package is declared in `Depends`.
  It is not bundled, to avoid pinning `libc6` to the build machine's glibc
  (a prebuilt master build requires glibc 2.41, blocking Debian 12 and
  Ubuntu 22.04/24.04 LTS). Every supported Debian/Ubuntu release ships an
  `ffmpeg` with the DASH `cenc_decryption_key` option.

## Files

| File | Used by | Installed location |
| --- | --- | --- |
| `ffmpeg.exe` | Windows (Inno Setup + MSIX) | next to `denuczi_tv.exe` |
| `ffmpeg.exe.sha256` | Windows build script | pin verification (optional but recommended) |

On Linux the runtime always uses the `ffmpeg` binary on the system `PATH`
because `ffmpeg` is a package dependency, not a bundled asset.

## Requirements

- **LGPL build only** — verify with `ffmpeg -buildconf`: no `--enable-gpl`,
  no GPL libraries (`libx264`, `libx265`, `libxvid`, …). The license text
  (`lgpl-2.1.txt`) must ship with the installer.
- Static linking preferred so no extra DLLs are required at runtime on
  Windows.
- DASH demuxer with CENC support is required (`-h demuxer=dash` must list
  `cenc_decryption_key`). FFmpeg 7.1 or newer is recommended.

## Pinning

Record the exact build you packaged for Windows:
