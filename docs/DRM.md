# DRM playback (ClearKey DASH)

DenucziTV can play live DASH channels encrypted with ClearKey that are
declared in M3U playlists with Kodi `#KODIPROP:` directives.

## How it works

```
M3U entry (url|Referer=…|User-Agent=…)
   │
   ▼
#KODIPROP parser ──► M3uDrm { clearKey, kid:key pairs | license server }
   │
   ▼
ClearKeyRestream ── spawns ffmpeg ─►  -headers "<UA/Origin/Referer>"
   │                                  -cenc_decryption_key <hex>
   │                                  -i <mpd> -c copy -f mpegts pipe:1
   ▼
RestreamRelayServer (127.0.0.1:<port>/<token>/stream.ts)
   │
   ▼
media_kit (libmpv) plays the continuous MPEG-TS with the regular controls
```

- **ffmpeg decrypts**: CENC samples are decrypted in C (AES-NI accelerated)
  and remuxed to a continuous MPEG-TS. The TS muxer regenerates continuous
  timestamps, which removes the PTS resets and A/V drift that libmpv suffers
  when demuxing live DASH itself.
- **Headers reach everything**: ffmpeg sends the entry's `User-Agent`,
  `Referer`, and `Origin` to the manifest and to every segment request.
- **The player stays simple**: `media_kit` receives a plain local stream, so
  the existing controls, retry logic, and live channel switching work
  unchanged. Entry queues that contain protected channels open as single
  items and navigation re-opens through the restream path.
- **Keys never reach disk**: like pipe headers, DRM metadata lives only in
  memory and is excluded from SQLite persistence.

## Security

The relay binds to `127.0.0.1` on an ephemeral port and requires a random
128-bit token in the URL path (`/…/<token>/stream.ts`). Other local
processes cannot consume the decrypted stream without the token, and the
token changes on every playback attempt.

## License servers

Besides inline `kid:key` pairs (hex or base64url), `license_key` may point
to a ClearKey license server in the Kodi form
`https://server|Header=Value|…|R{SSM}`. The server response must be a W3C
ClearKey JSON document (`{"keys":[{"kty":"oct","k":…,"kid":…}]}`); keys are
converted to hex and injected into the restream.

## Supported and unsupported schemes

| `license_type` | Result |
| --- | --- |
| `clearkey`, `org.w3.clearkey`, `com.w3.clearkey` | Played via the local restream |
| `widevine`, `com.widevine.alpha` | Rejected with a clear message — no desktop CDM |
| `playready`, `com.microsoft.playready` | Rejected with a clear message — no desktop CDM |
| anything else | Rejected with a clear message |

## Runtime requirements

- ffmpeg with a DASH demuxer exposing `cenc_decryption_key` (FFmpeg 7.1 or
  newer recommended). Stable releases accept one key per stream; the KID→key
  mapping option (`cenc_decryption_keys`) is probed at runtime and used when
  the bundled build supports it.
- Windows ships `ffmpeg.exe` inside the installer/MSIX (`packaging/bin/`);
  Linux packages may bundle it under `packaging/bin/ffmpeg` and always fall
  back to the system `ffmpeg` on `PATH`. See
  [packaging/bin/README.md](../packaging/bin/README.md).

## Manifest handling and quality selection

The restream does not hand the provider URL to ffmpeg directly:

1. The manifest is fetched in Dart (following redirects manually — providers
   hand out signed CDN URLs — with the entry's User-Agent/Referer/Origin).
2. `DashManifestFilter` lists the video renditions and keeps the one nearest
   the requested bandwidth (highest by default), leaving audio untouched.
3. A `<BaseURL>` pointing at the **final** manifest address is injected so
   relative segment URLs resolve against the CDN — resolving against the
   pre-redirect address returns 404s.
4. The rewritten manifest is served from the relay at
   `<token>/manifest.mpd` and regenerated on every demuxer reload (live
   manifests rotate signed URLs and publish times).

The player header shows a quality menu (`Auto`, `720p · 2.5 Mbps`, …) when
the provider exposes more than one rendition; picking one restarts the
restream with the new target. Manifest URLs and keys stay in memory.

## Player tuning (media_kit)

media_kit 1.2.x hardcodes mpv defaults that fail against a decrypting
restream, so the player overrides them on creation for **every** channel:

- `network-timeout=30` — media_kit hardcodes `network-timeout=5`; the relay
  emits HTTP headers with the decoder's first byte, which under a bad CDN
  window can take longer than 5s. With the default, mpv aborts with
  `Failed to open …` (mpv issue reproduces standalone).
- `cache-on-disk=no` — media_kit hardcodes `cache-on-disk: yes`; when mpv
  cannot create its cache file it fails the demuxer open
  (`[lavf/error] Failed to create file cache.`). The demuxer cache stays in
  memory (`demuxer-max-bytes` from the media_kit buffer size).

## Resilience

Live DASH windows fail transiently — dashdec aborts with
`Error when loading first fragment of playlist` (exit 255) on a single bad
fetch. The restream supervisor respawns ffmpeg up to 5 times with a growing
backoff **while keeping the same relay URL**, and resets the counter once a
process stays alive for 5s. When the budget is exhausted the relay closes so
the player's retry flow takes over. Verified on the reference channel:
startup deaths self-heal without surfacing an error to the player.

## Verified performance

Measured with the local validation pipeline (2026-11, FFmpeg 7.1):

- Time to first byte through the whole restream chain: **~0.55 s**.
- Continuous MPEG-TS across repeated live manifest windows: **0
  non-monotonic DTS**.
- Real 1080p ClearKey channel: ~5.4 Mbps relayed with `-c copy`; CPU cost of
  the restream is negligible (no re-encoding), decode stays on the player
  (`hwdec=auto-safe`).

## Alternatives evaluated and rejected

- **better_player 1.x** — uses libmpv on desktop with
  `demuxer-lavf-o=decryption_key` (a MOV demuxer option that the DASH
  demuxer never consumes), requires a system `libmpv` on Linux, and renders
  through software pixel buffers on Windows.
- **fvp / mdk-sdk** — no content-DRM API exists in the SDK (the `MKDrmConfig`
  interface belongs to MediaKind's MKPlayer, an unrelated product).
- **mpv direct decryption** — live DASH demuxing resets timestamps and
  desynchronizes A/V (mpv issue #10298); the decryption option is not
  forwarded reliably to segments.
- **libvlc / flutter_vlc_player** — requires a system `libvlc` and its
  desktop Flutter support is limited.
- **N_m3u8DL-RE pipe** — did not emit data to stdout in testing.
- **Dart CENC proxy** — viable fallback plan if the ffmpeg route ever fails
  on a given channel; not needed today.
