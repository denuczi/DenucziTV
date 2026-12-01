# FFmpeg corresponding source for the Windows runtime

This directory contains the corresponding source and build information for the
FFmpeg runtime shipped in the DenucziTV 0.6.6 Windows packages:

- `DenucziTV-Setup-0.6.6-x64.exe`
- `DenucziTV-0.6.6-x64-store.msix`
- `DenucziTV-0.6.6-x64-qa.msix`

It is not a second copy of the DenucziTV source. It is the compliance material
for the third-party FFmpeg runtime only.

## Exact binary

| Property | Value |
| --- | --- |
| FFmpeg version | `n8.1.3-1018-g945159fc5b-20261130` |
| FFmpeg revision | `945159fc5ba05803b630b64bfe62ace6d50b85ad` |
| Branch | `release/8.1` |
| Build provider | [BtbN/FFmpeg-Builds](https://github.com/BtbN/FFmpeg-Builds) |
| Release tag | `autobuild-2026-11-30-12-45` |
| Build-scripts commit | `c749f2e6531ef8ff4b83c5babe7af739d5243aa6` |
| Asset | `ffmpeg-n8.1.3-1018-g945159fc5b-win64-lgpl-shared-8.1.zip` |
| Asset SHA-256 | `ee25bbe9f737686b2184ff119cada3f3db3371e73d9a5839c63feaee84537d4e` |
| License | LGPLv3 (`--enable-version3`, no `--enable-gpl`) |
| Architecture | Windows x64 |

The per-file SHA-256 values of the files actually distributed are in
`../bin/ffmpeg-runtime.sha256` and in `BINARIES.json`. The build configuration
captured from the binary with `ffmpeg.exe -buildconf` is in `buildconf.txt`.

## Contents

```text
upstream/FFmpeg-8.1.3-1018-g945159fc5b.tar.gz
    FFmpeg source at the exact revision above.
upstream/FFmpeg-Builds-c749f2e6531ef8ff4b83c5babe7af739d5243aa6.tar.gz
    Pinned BtbN build scripts, patches, Dockerfiles and dependency revisions.
buildconf.txt
    Full configure line reported by the distributed ffmpeg.exe.
version.txt
    Exact `ffmpeg -version` output.
dash-demuxer.txt
    DASH demuxer options, including cenc_decryption_key and
    cenc_decryption_keys.
BINARIES.json
    Machine-readable identity and SHA-256 of every distributed runtime file.
THIRD-PARTY-LICENSES.md
    Inventory of the enabled external components and their licenses.
LICENSES/FFmpeg/
    FFmpeg LICENSE.md, LGPLv3, LGPLv2.1 and GPLv3 texts from the source.
LICENSES/BtbN/
    License of the BtbN build scripts.
LICENSES/third-party/
    Full license texts for the pinned external components.
SHA256SUMS
    Hashes of every file in this bundle.
```

## Reproduce the build

The authoritative build recipe is the pinned BtbN tree:

```sh
tar xzf upstream/FFmpeg-Builds-c749f2e6531ef8ff4b83c5babe7af739d5243aa6.tar.gz
cd FFmpeg-Builds-c749f2e6531ef8ff4b83c5babe7af739d5243aa6
./makeimage.sh win64 lgpl-shared 8.1
./build.sh win64 lgpl-shared 8.1
```

Docker and Bash are required. BtbN's `8.1` add-in selects the `release/8.1`
branch; the exact FFmpeg revision is `945159fc5ba05803b630b64bfe62ace6d50b85ad`.
The included FFmpeg archive is authoritative if a later rebuild of that branch
has moved past this revision.

The resulting runtime must be verified against `../bin/ffmpeg.exe.sha256`,
`../bin/ffmpeg-runtime.sha256` and `BINARIES.json`. The DASH checks can be
reproduced with:

```sh
ffmpeg.exe -hide_banner -buildconf
ffmpeg.exe -hide_banner -h demuxer=dash
```

## Licensing and distribution

The FFmpeg shared libraries are dynamically linked and are distributed next to
`ffmpeg.exe`. The application does not verify signatures or hashes at runtime,
so a user can replace them with an ABI-compatible build. The Inno Setup
installation directory is per-user and writable; the MSIX package directory is
read-only, so the application also accepts a `DENUCZI_FFMPEG` environment
variable pointing at an alternative `ffmpeg` executable with its own DLLs.

The source bundle is published with the v0.6.6 release and is also kept in the
repository at tag `v0.6.6`. See [SOURCE-OFFER.md](SOURCE-OFFER.md) for the
release procedure. Do not remove this directory from a release tag: the
packaging scripts require its license tree.

This document identifies licenses and source; it is not a legal certification.
Review the applicable license texts before publishing.
