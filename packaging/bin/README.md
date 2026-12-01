# DRM decoder runtime (FFmpeg)

DenucziTV decrypts ClearKey DASH channels with a local ffmpeg restream.

## Windows

The Windows packages bundle a pinned **FFmpeg n8.1.3-1018-g945159fc5b-20261130**
Windows x64 **LGPLv3 shared build** from
[BtbN/FFmpeg-Builds](https://github.com/BtbN/FFmpeg-Builds), release
`autobuild-2026-11-30-12-45` (build-scripts commit
`c749f2e6531ef8ff4b83c5babe7af739d5243aa6`).

The build is configured with `--enable-version3`, without `--enable-gpl`, and
without the GPL-only x264, x265 and xvid libraries. It provides the DASH
demuxer options `cenc_decryption_key` and `cenc_decryption_keys`.

The shared build was chosen because the static LGPL `ffmpeg.exe` is about
134 MB, above GitHub's 100 MB per-file limit. The shared runtime keeps every
file below that limit and allows replacing the libraries independently.

### Files

| File | Purpose |
| --- | --- |
| `ffmpeg.exe` | decoder executable used for ClearKey DASH restreams |
| `avcodec-62.dll` | FFmpeg codec library |
| `avdevice-62.dll` | FFmpeg device library |
| `avfilter-11.dll` | FFmpeg filter library |
| `avformat-62.dll` | FFmpeg container/demuxer library |
| `avutil-60.dll` | FFmpeg utility library |
| `swresample-6.dll` | FFmpeg audio resampling library |
| `swscale-9.dll` | FFmpeg image scaling library |
| `ffmpeg-LICENSE.txt` | FFmpeg LGPLv3 license text |
| `ffmpeg-SOURCE.txt` | exact binary provenance and upstream links |
| `ffmpeg-NOTICE.txt` | runtime notice, source offer and replacement instructions |
| `ffmpeg-THIRD-PARTY-NOTICES.txt` | enabled third-party components and licenses |
| `ffmpeg.exe.sha256` | required SHA-256 pin for `ffmpeg.exe` |
| `ffmpeg-runtime.sha256` | required SHA-256 manifest for the complete runtime |

All DLLs must stay next to `ffmpeg.exe`. The packaging scripts copy them and the
license files into the bundle. The complete license tree is in
[`../ffmpeg-source/LICENSES`](../ffmpeg-source/LICENSES).

### Pinning and validation

Both `scripts/package-windows.ps1` and `scripts/package-msix.ps1` require:

- `ffmpeg.exe`, `ffmpeg.exe.sha256` and `ffmpeg-runtime.sha256`;
- a valid SHA-256 pin in `ffmpeg.exe.sha256`;
- every runtime file listed in `ffmpeg-runtime.sha256`, with matching contents;
- a Windows x64 PE `ffmpeg.exe`;
- the license tree under `packaging/ffmpeg-source/LICENSES`.

The checks are not optional. A missing, stale or modified runtime fails the
build before an installer or MSIX package is produced. The packaging scripts
copy the files and verify the copied hashes again.

To update the runtime, replace all files together, update both `.sha256` files,
update the source bundle, and regenerate `BINARIES.json` and `SHA256SUMS`.
Never update only `ffmpeg.exe` or only the DLLs.

### Source and licenses

The exact FFmpeg source, BtbN build scripts, captured `ffmpeg.exe -buildconf`
output, binary manifest and license texts are in
[`../ffmpeg-source`](../ffmpeg-source). The same directory is published with the
v0.6.6 release as `DenucziTV-0.6.6-ffmpeg-source.tar.xz` and is kept in the
repository at tag `v0.6.6`.

FFmpeg is LGPLv3 for this build. `ffmpeg-LICENSE.txt` and
`licenses/ffmpeg/` ship inside both installers. The third-party inventory and
full texts are in the source bundle. See
[`../ffmpeg-source/SOURCE-OFFER.md`](../ffmpeg-source/SOURCE-OFFER.md).

### Replacing the runtime

The application performs no signature or checksum check at runtime. It locates
`ffmpeg.exe` next to the application and lets an explicit
`DENUCZI_FFMPEG` environment variable override that path.

- **Inno Setup:** installs per user under
  `%LOCALAPPDATA%\Programs\DenucziTV`, so the installed files are writable.
  Close the application and replace `ffmpeg.exe` and its DLLs together with an
  ABI-compatible build.
- **MSIX:** the WindowsApps package directory is read-only. Set
  `DENUCZI_FFMPEG` to the full path of a compatible `ffmpeg` executable; keep
  its DLLs in the same directory. The configured path takes precedence over the
  packaged runtime. If it is set but missing, the application reports a missing
  decoder instead of silently falling back.

## Linux

Linux does not bundle FFmpeg. The Debian package declares `ffmpeg` as a runtime
dependency so `apt install` provides it. Every supported Debian/Ubuntu release
ships a version with DASH `cenc_decryption_key`. On Linux the runtime always
uses the system `ffmpeg` on `PATH`, which is also the fallback when no bundled
runtime exists.

## Requirements

- LGPL build only: no `--enable-gpl` and no GPL-only libraries.
- DASH demuxer with CENC support: `-h demuxer=dash` must list
  `cenc_decryption_key` or `cenc_decryption_keys`.
- FFmpeg 7.1 or newer is required by the ClearKey restream.
- Windows x64 PE files; the runtime is not usable on Linux.
