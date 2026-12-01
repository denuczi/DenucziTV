# Third-party license inventory for the bundled FFmpeg runtime

This inventory corresponds to the exact Windows x64 runtime described in
`BINARIES.json`: FFmpeg `n8.1.3-1018-g945159fc5b-20261130`, built by
BtbN/FFmpeg-Builds at commit `c749f2e6531ef8ff4b83c5babe7af739d5243aa6`.

The SPDX expressions below identify the licenses declared by each pinned project.
The authoritative texts are the files under `LICENSES/third-party/`; where a
project offers a choice, the complete license files are included. Transitive
build dependencies are pinned by the included BtbN scripts and are reproducible
from the exact commits recorded there; this table covers the components directly
enabled in the FFmpeg configuration plus the explicitly pinned build components.

| Component | SPDX | Pinned revision | License text |
| --- | --- | --- | --- |
| AMF | MIT | [`57ee0cfb0e1a08d9041f77435653794c1b012be0`](https://github.com/GPUOpen-LibrariesAndSDKs/AMF/tree/57ee0cfb0e1a08d9041f77435653794c1b012be0) | `LICENSES/third-party/AMF/LICENSE.txt` |
| aribb24 | LGPL-2.1-or-later | [`5e9be272f96e00f15a2f3c5f8ba7e124862aec38`](https://github.com/nkoriyama/aribb24/tree/5e9be272f96e00f15a2f3c5f8ba7e124862aec38) | `LICENSES/third-party/aribb24/COPYING` |
| Chromaprint | LGPL-2.1-or-later | [`3b38c100022bdfb49be7797c4828a476f1621d55`](https://github.com/acoustid/chromaprint/tree/3b38c100022bdfb49be7797c4828a476f1621d55) | `LICENSES/third-party/Chromaprint/LICENSE.md` |
| dav1d | BSD-2-Clause | [`6c7bee685677fd997a431302be4fea8ea4017606`](https://code.videolan.org/videolan/dav1d/-/tree/6c7bee685677fd997a431302be4fea8ea4017606) | `LICENSES/third-party/dav1d/COPYING` |
| fontconfig | HPND | [`bb21be622280981392c0335fc22202fbba46d247`](https://gitlab.freedesktop.org/fontconfig/fontconfig/-/tree/bb21be622280981392c0335fc22202fbba46d247) | `LICENSES/third-party/fontconfig/COPYING` |
| FreeType | FTL OR GPL-2.0-or-later | [`dbb00e529e69a2be629a9ef98498e4f9b188aab1`](https://gitlab.freedesktop.org/freetype/freetype/-/tree/dbb00e529e69a2be629a9ef98498e4f9b188aab1) | `LICENSES/third-party/FreeType/FTL.TXT, GPLv2.TXT, LICENSE.TXT` |
| game-music-emu | LGPL-2.1-or-later | [`8238afd9503a59ffcec0e2685584d5ce819ad7c6`](https://github.com/libgme/game-music-emu/tree/8238afd9503a59ffcec0e2685584d5ce819ad7c6) | `LICENSES/third-party/game-music-emu/license.gpl2.txt, license.txt` |
| GMP | LGPL-3.0-or-later OR GPL-2.0-or-later | [`f9095918ead819c0a2340232891b5acac24b8085`](https://github.com/BtbN/gmplib/tree/f9095918ead819c0a2340232891b5acac24b8085) | `LICENSES/third-party/GMP/COPYING.LESSERv3, COPYINGv3` |
| GNU FriBidi | LGPL-2.1-or-later | [`15393e4937aa95bcf865d92143735746aeb654fa`](https://github.com/fribidi/fribidi/tree/15393e4937aa95bcf865d92143735746aeb654fa) | `LICENSES/third-party/GNU-FriBidi/COPYING` |
| GNU libiconv | LGPL-2.1-or-later | `baaba39736e3b498e1597bf0e5e899b1f753fb01` | `LICENSES/third-party/GNU-libiconv/COPYING` |
| HarfBuzz | MIT | [`8f1a4e0634a35182e5dd04401edcf57acf5eb12e`](https://github.com/harfbuzz/harfbuzz/tree/8f1a4e0634a35182e5dd04401edcf57acf5eb12e) | `LICENSES/third-party/HarfBuzz/COPYING` |
| Kvazaar | LGPL-2.1-or-later | [`ec7562da7f5971f9fa3f984db358371e74bf3c7d`](https://github.com/ultravideo/kvazaar/tree/ec7562da7f5971f9fa3f984db358371e74bf3c7d) | `LICENSES/third-party/Kvazaar/LICENSE` |
| LAME | LGPL-2.0-or-later | `7153` | `LICENSES/third-party/LAME/COPYING, LICENSE` |
| LCEVCdec | BSD-3-Clause | [`e295d8438ba554bc541fb269baa9cbd567b626a8`](https://github.com/v-novaltd/LCEVCdec/tree/e295d8438ba554bc541fb269baa9cbd567b626a8) | `LICENSES/third-party/LCEVCdec/COPYING, LICENSE.md` |
| libaom | BSD-2-Clause | [`aac27b8f291ed449fac576bcce0ad0ca189be851`](https://aomedia.googlesource.com/aom/+/aac27b8f291ed449fac576bcce0ad0ca189be851) | `LICENSES/third-party/libaom/LICENSE` |
| libaribcaption | MIT | [`d59c9d6403645dd7e8098b02b887a6723b15259b`](https://github.com/xqq/libaribcaption/tree/d59c9d6403645dd7e8098b02b887a6723b15259b) | `LICENSES/third-party/libaribcaption/LICENSE` |
| libass | ISC | [`21b5a54fceff49c126c201d4b51c6445287a5072`](https://github.com/libass/libass/tree/21b5a54fceff49c126c201d4b51c6445287a5072) | `LICENSES/third-party/libass/COPYING` |
| libbluray | LGPL-2.1-or-later | [`4613535451af402c6d72665e8cd88be1b29c9158`](https://code.videolan.org/videolan/libbluray/-/tree/4613535451af402c6d72665e8cd88be1b29c9158) | `LICENSES/third-party/libbluray/COPYING` |
| libjxl | BSD-3-Clause | [`a14f4e0ff32c07cbd19eae144c850e8bbfee2261`](https://github.com/libjxl/libjxl/tree/a14f4e0ff32c07cbd19eae144c850e8bbfee2261) | `LICENSES/third-party/libjxl/LICENSE` |
| libplacebo | LGPL-2.1-or-later | [`e608e5b799b6515af2689fddbbed66ffae7b724c`](https://code.videolan.org/videolan/libplacebo/-/tree/e608e5b799b6515af2689fddbbed66ffae7b724c) | `LICENSES/third-party/libplacebo/LICENSE` |
| librist | BSD-2-Clause | [`a911bee8904d88beb1ccd3349ff9a3de1cadc1a6`](https://code.videolan.org/rist/librist/-/tree/a911bee8904d88beb1ccd3349ff9a3de1cadc1a6) | `LICENSES/third-party/librist/COPYING` |
| librsvg | LGPL-2.1-or-later | [`a6ab2529560de5e17551a9ca3ed9e8a9b9bc9a2e`](https://github.com/GNOME/librsvg/tree/a6ab2529560de5e17551a9ca3ed9e8a9b9bc9a2e) | `LICENSES/third-party/librsvg/COPYING.LIB` |
| libssh | LGPL-2.1-or-later | [`5138d46fd3b844d525b05938bf55a6d0d924c8d2`](https://gitlab.com/libssh/libssh-mirror/-/tree/5138d46fd3b844d525b05938bf55a6d0d924c8d2) | `LICENSES/third-party/libssh/COPYING` |
| libtheora | BSD-3-Clause | [`28fd5ec77f0ad0e07a371cef1047828116f6bd8a`](https://github.com/xiph/theora/tree/28fd5ec77f0ad0e07a371cef1047828116f6bd8a) | `LICENSES/third-party/libtheora/COPYING, LICENSE` |
| libva | MIT | [`f052e984e0c8bf10784198cc311b23c567b1367f`](https://github.com/intel/libva/tree/f052e984e0c8bf10784198cc311b23c567b1367f) | `LICENSES/third-party/libva/COPYING` |
| libvmaf | BSD-2-Clause-Patent | [`cf677baaa039723876fff8c2677164f25102e684`](https://github.com/Netflix/vmaf/tree/cf677baaa039723876fff8c2677164f25102e684) | `LICENSES/third-party/libvmaf/LICENSE` |
| libvorbis | BSD-3-Clause | [`1b75110b5a2754ba1931d82dd83cb822b266a21d`](https://github.com/xiph/vorbis/tree/1b75110b5a2754ba1931d82dd83cb822b266a21d) | `LICENSES/third-party/libvorbis/COPYING` |
| libvpx | BSD-3-Clause | [`7e000a41a7727d5b9477dbbe5727431560d6a16c`](https://chromium.googlesource.com/webm/libvpx/+/7e000a41a7727d5b9477dbbe5727431560d6a16c) | `LICENSES/third-party/libvpx/LICENSE` |
| libwebp | BSD-3-Clause | [`67b8354c37d21f36d6d5cdd027ca0bcf94d3243d`](https://chromium.googlesource.com/webm/libwebp/+/67b8354c37d21f36d6d5cdd027ca0bcf94d3243d) | `LICENSES/third-party/libwebp/COPYING` |
| libxml2 | MIT | [`21c8223ac091b81d5914c52eb20b1b063e29cb92`](https://github.com/GNOME/libxml2/tree/21c8223ac091b81d5914c52eb20b1b063e29cb92) | `LICENSES/third-party/libxml2/Copyright` |
| Little CMS | MIT | [`ed288c301bd85eaabcb9e1ae0f73540c5f129e1e`](https://github.com/mm2/Little-CMS/tree/ed288c301bd85eaabcb9e1ae0f73540c5f129e1e) | `LICENSES/third-party/Little-CMS/LICENSE` |
| LV2 | ISC | [`3c57dae600a5ad8d05acd53ee3490f7d91cb7be6`](https://github.com/lv2/lv2/tree/3c57dae600a5ad8d05acd53ee3490f7d91cb7be6) | `LICENSES/third-party/LV2/COPYING` |
| nv-codec-headers | MIT | [`f2053071ea93137255b6dcf42e9b4c9e0965a44e`](https://github.com/FFmpeg/nv-codec-headers/tree/f2053071ea93137255b6dcf42e9b4c9e0965a44e) | `LICENSES/third-party/nv-codec-headers/nvEncodeAPI.h` |
| oneVPL | MIT | [`412c5cffe3022d5ebb8a955c3b30afe7bd2e3929`](https://github.com/intel/libvpl/tree/412c5cffe3022d5ebb8a955c3b30afe7bd2e3929) | `LICENSES/third-party/oneVPL/LICENSE` |
| OpenAL Soft | LGPL-2.0-or-later | [`0609c8df5848040a13d67d790ac65ed95fad265f`](https://github.com/kcat/openal-soft/tree/0609c8df5848040a13d67d790ac65ed95fad265f) | `LICENSES/third-party/OpenAL-Soft/COPYING` |
| OpenAPV | BSD-3-Clause | [`3f0291391dbb1fbc27229b2543aad4ce778b0d72`](https://github.com/AcademySoftwareFoundation/openapv/tree/3f0291391dbb1fbc27229b2543aad4ce778b0d72) | `LICENSES/third-party/OpenAPV/LICENSE` |
| OpenCL-Headers | Apache-2.0 | [`82f60316cc142e7b21dc1d8983b26de18858fbd9`](https://github.com/KhronosGroup/OpenCL-Headers/tree/82f60316cc142e7b21dc1d8983b26de18858fbd9) | `LICENSES/third-party/OpenCL-Headers/LICENSE` |
| opencore-amr | Apache-2.0 | `7dba8c32238418ce0b316a852b2224df586ca896` | `LICENSES/third-party/opencore-amr/LICENSE` |
| OpenH264 | BSD-2-Clause | [`1bca62311e447fd9c39fc93de2c4b96cd5ce971c`](https://github.com/cisco/openh264/tree/1bca62311e447fd9c39fc93de2c4b96cd5ce971c) | `LICENSES/third-party/OpenH264/LICENSE` |
| OpenJPEG | BSD-2-Clause | [`8314119b067c0fc77834731168daaebd379fdb12`](https://github.com/uclouvain/openjpeg/tree/8314119b067c0fc77834731168daaebd379fdb12) | `LICENSES/third-party/OpenJPEG/LICENSE` |
| OpenMPT | BSD-3-Clause | [`ad7ba02b3fd1212e65cca02c41476af4368491ce`](https://github.com/OpenMPT/openmpt/tree/ad7ba02b3fd1212e65cca02c41476af4368491ce) | `LICENSES/third-party/OpenMPT/LICENSE` |
| Opus | BSD-3-Clause | [`f1afc4222aff7c5456d27581ec618ae64158fbe1`](https://github.com/xiph/opus/tree/f1afc4222aff7c5456d27581ec618ae64158fbe1) | `LICENSES/third-party/Opus/COPYING` |
| rav1e | BSD-2-Clause | [`31435de9d76fddd38f6dcc31d4014574cebb2092`](https://github.com/xiph/rav1e/tree/31435de9d76fddd38f6dcc31d4014574cebb2092) | `LICENSES/third-party/rav1e/LICENSE` |
| SDL2 | Zlib | [`fe30456e94e89ef2cab50172121bffb7f7f50830`](https://github.com/libsdl-org/SDL/tree/fe30456e94e89ef2cab50172121bffb7f7f50830) | `LICENSES/third-party/SDL2/LICENSE.txt` |
| serd | ISC | [`b621b0bc790d1e8102d3138ead16b974ddda8432`](https://github.com/drobilla/serd/tree/b621b0bc790d1e8102d3138ead16b974ddda8432) | `LICENSES/third-party/serd/COPYING` |
| shaderc | Apache-2.0 | [`05814952134d09f8b54ae925afe578fc341cf6c1`](https://github.com/google/shaderc/tree/05814952134d09f8b54ae925afe578fc341cf6c1) | `LICENSES/third-party/shaderc/LICENSE` |
| Snappy | BSD-3-Clause | [`946606459314e55d029c85f9a8c46f8809467f0f`](https://github.com/google/snappy/tree/946606459314e55d029c85f9a8c46f8809467f0f) | `LICENSES/third-party/Snappy/COPYING` |
| sord | ISC | [`4b5232bb91e7f2f1b84df384494d073fabbcd312`](https://github.com/drobilla/sord/tree/4b5232bb91e7f2f1b84df384494d073fabbcd312) | `LICENSES/third-party/sord/COPYING` |
| SoX Resampler | LGPL-2.1-or-later | `945b592b70470e29f917f4de89b4281fbbd540c0` | `LICENSES/third-party/SoX-Resampler/COPYING.LGPL` |
| SPIRV-Cross | Apache-2.0 | [`57e4efcc84112abcd426dc5ec248b5339bee04f2`](https://github.com/KhronosGroup/SPIRV-Cross/tree/57e4efcc84112abcd426dc5ec248b5339bee04f2) | `LICENSES/third-party/SPIRV-Cross/LICENSE` |
| SPIRV-Headers | MIT | [`5c6004e758e0c80185ef2cee93ae5c10fa342a5b`](https://github.com/KhronosGroup/SPIRV-Headers/tree/5c6004e758e0c80185ef2cee93ae5c10fa342a5b) | `LICENSES/third-party/SPIRV-Headers/LICENSE` |
| sratom | ISC | [`9e8ee84eed502e6030ce8bb49694fd28542b08fc`](https://github.com/drobilla/sratom/tree/9e8ee84eed502e6030ce8bb49694fd28542b08fc) | `LICENSES/third-party/sratom/COPYING` |
| SRT | MPL-2.0 | [`23af65f7dafb0f65b80312b859f80aeece557924`](https://github.com/Haivision/srt/tree/23af65f7dafb0f65b80312b859f80aeece557924) | `LICENSES/third-party/SRT/LICENSE` |
| SVT-AV1 | BSD-2-Clause-Patent | [`5fdf6b2f373bd96256bb6b45f892077b1b4431d9`](https://github.com/AOMediaCodec/SVT-AV1/tree/5fdf6b2f373bd96256bb6b45f892077b1b4431d9) | `LICENSES/third-party/SVT-AV1/LICENSE.md` |
| TwoLAME | LGPL-2.1-or-later | [`6fced852d4d5cfad58cf9dbe3ea619b08e87d398`](https://github.com/njh/twolame/tree/6fced852d4d5cfad58cf9dbe3ea619b08e87d398) | `LICENSES/third-party/TwoLAME/COPYING` |
| uavs3d | BSD-3-Clause | [`0e20d2c291853f196c68922a264bcd8471d75b68`](https://github.com/uavs3/uavs3d/tree/0e20d2c291853f196c68922a264bcd8471d75b68) | `LICENSES/third-party/uavs3d/COPYING` |
| VapourSynth | LGPL-2.1-or-later | [`R82`](https://github.com/vapoursynth/vapoursynth/tree/R82) | `LICENSES/third-party/VapourSynth/COPYING.LESSER` |
| Vulkan-Headers | Apache-2.0 OR MIT | [`v1.4.368`](https://github.com/KhronosGroup/Vulkan-Headers/tree/v1.4.368) | `LICENSES/third-party/Vulkan-Headers/LICENSE.md` |
| Vulkan-Shim-Loader | Apache-2.0 OR MIT | [`65b3936528cd92eb4ea3de485d03f858a3850484`](https://github.com/BtbN/Vulkan-Shim-Loader/tree/65b3936528cd92eb4ea3de485d03f858a3850484) | `LICENSES/third-party/Vulkan-Shim-Loader/LICENSE` |
| VVenC | BSD-3-Clause | [`7804c92e133983e5d81c88d0ae642201d73ee457`](https://github.com/fraunhoferhhi/vvenc/tree/7804c92e133983e5d81c88d0ae642201d73ee457) | `LICENSES/third-party/VVenC/LICENSE.txt` |
| XZ Utils | 0BSD OR LGPL-2.1-or-later | [`f54febc540607b3bdee0a0e6793355df2a7e9f61`](https://github.com/tukaani-project/xz/tree/f54febc540607b3bdee0a0e6793355df2a7e9f61) | `LICENSES/third-party/XZ-Utils/COPYING, COPYING.GPLv3, COPYING.LGPLv2.1` |
| ZeroMQ | MPL-2.0 | [`46493370217ac135246617fa2f6ac819d8b61bfc`](https://github.com/zeromq/libzmq/tree/46493370217ac135246617fa2f6ac819d8b61bfc) | `LICENSES/third-party/ZeroMQ/LICENSE` |
| zimg | WTFPL | [`67e0603271c080e22c8429856dd4a8a56587e61e`](https://github.com/sekrit-twc/zimg/tree/67e0603271c080e22c8429856dd4a8a56587e61e) | `LICENSES/third-party/zimg/COPYING` |
| zix | Zlib | [`17d632393f5addb6fa24dda2927b96515407cca7`](https://github.com/drobilla/zix/tree/17d632393f5addb6fa24dda2927b96515407cca7) | `LICENSES/third-party/zix/COPYING` |
| zlib | Zlib | [`99623ef7097352da7993ba614161fd6a311e046e`](https://github.com/madler/zlib/tree/99623ef7097352da7993ba614161fd6a311e046e) | `LICENSES/third-party/zlib/LICENSE` |

FFmpeg itself is LGPLv3 for this build; `LICENSE.md`, `COPYING.LGPLv3`,
`COPYING.LGPLv2.1`, and `COPYING.GPLv3` are in `LICENSES/FFmpeg/`. The BtbN
build scripts license is in `LICENSES/BtbN/` and in the pinned BtbN archive.

## Scope and non-included components

This inventory covers the external components enabled by the FFmpeg
configuration and the build components pinned by the BtbN scripts. The BtbN
scripts also pin the transitive dependencies used to build those components;
their exact source revisions are in the included BtbN archive.

The following are outside this FFmpeg inventory and retain their own notices:
the MinGW-w64/GCC toolchain runtime linked into the DLLs (including `libgomp`
under the GCC Runtime Library Exception), Windows system libraries, the NVIDIA
driver APIs used through `ffnvcodec`, the application's existing `libmpv-2.dll`,
and the Flutter/Visual C++ runtimes already covered by the DenucziTV packaging.

NVIDIA components are not redistributed as files by this runtime. The
`--enable-cuda-llvm` and `--enable-ffnvcodec` build options use the NVIDIA
headers and driver interfaces under NVIDIA's applicable terms.
