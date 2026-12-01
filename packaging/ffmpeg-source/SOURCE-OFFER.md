# FFmpeg source offer for DenucziTV 0.6.6

This file records how the corresponding source for the bundled FFmpeg runtime
is offered with the DenucziTV 0.6.6 Windows packages. It is not a publication
record; nothing has been uploaded yet.

## Release asset

When v0.6.6 is published, the release must contain this additional asset next
to the Windows installers:

```text
DenucziTV-0.6.6-ffmpeg-source.tar.xz
DenucziTV-0.6.6-ffmpeg-source.tar.xz.sha256
```

Canonical URL:

```text
https://github.com/denuczi/DenucziTV/releases/download/v0.6.6/DenucziTV-0.6.6-ffmpeg-source.tar.xz
```

The asset is an archive of this `packaging/ffmpeg-source` directory. It must be
built from the same v0.6.6 tag as the installers, and must include:

- the exact FFmpeg source archive and revision;
- the pinned BtbN build scripts and dependency revisions;
- the captured `ffmpeg.exe -buildconf` output;
- `BINARIES.json` and the SHA-256 manifest;
- FFmpeg, BtbN and third-party license texts.

Assemble it locally with:

```sh
bash packaging/ffmpeg-source/assemble-release-asset.sh
```

The script writes `dist/DenucziTV-0.6.6-ffmpeg-source.tar.xz` and its sidecar
checksum. It does not upload anything.

## Installer notice

Both Windows installers ship:

- `ffmpeg-LICENSE.txt`
- `ffmpeg-NOTICE.txt`
- `ffmpeg-THIRD-PARTY-NOTICES.txt`
- `ffmpeg-SOURCE.txt`
- `licenses/ffmpeg/` with the complete license texts

`ffmpeg-NOTICE.txt` points to the release asset URL above and to the same
material under `packaging/ffmpeg-source` at tag `v0.6.6`. The notice is part of
the runtime hash manifest, so it cannot be silently omitted from a package.

## Publication checklist

Do this only after the Windows installation tests pass and the release itself is
ready:

1. Confirm the v0.6.6 tag contains `packaging/ffmpeg-source` and the runtime
   hashes in `packaging/bin`.
2. Run `bash packaging/ffmpeg-source/assemble-release-asset.sh`.
3. Verify `sha256sum --check dist/DenucziTV-0.6.6-ffmpeg-source.tar.xz.sha256`.
4. Upload the archive and its `.sha256` to the existing v0.6.6 GitHub Release
   together with the tested installers. Do not use `--clobber` on installers
   that are already published.
5. Check that the URL in `ffmpeg-NOTICE.txt` resolves to the uploaded asset.
6. Keep the source asset available for at least as long as the binaries it
   corresponds to, and for the period required by the applicable licenses.

No workflow publishes this asset automatically. No Release or Store upload is
performed by the current test or MSIX workflows.

## Scope

The source offer covers the FFmpeg binaries distributed by DenucziTV. External
components are pinned by the included BtbN build scripts; their full license
texts are under `LICENSES/third-party/`. The FFmpeg license texts are under
`LICENSES/FFmpeg/`.

This document is an operational and provenance record, not legal advice.
