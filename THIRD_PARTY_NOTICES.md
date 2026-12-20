# Third-party notices / 第三方声明

FramePick (帧择) itself is released under the MIT License (see `LICENSE`).
The application bundle also contains the following third-party components.
Their licenses apply to those components; they are not relicensed by MIT.

| Component | Version | Purpose | License / notice files |
|---|---|---|---|
| LibRaw | 0.22.3 (Homebrew arm64 dylib `libraw.25.dylib`) | RAW decoding / previews | `LICENSES/LibRaw/LICENSE.LGPL`, `LICENSES/LibRaw/LICENSE.CDDL`, `LICENSES/LibRaw/COPYRIGHT` |
| LLVM OpenMP runtime (`libomp.dylib`) | 23.1.4 | LibRaw threading runtime | `LICENSES/libomp/LICENSE.TXT` |
| libjpeg-turbo (`libjpeg.8.dylib`) | 3.2.1 | JPEG codec runtime needed by LibRaw | `LICENSES/jpeg-turbo/LICENSE.md` |
| Little CMS (`liblcms2.2.dylib`) | 2.20 | colour management runtime needed by LibRaw | `LICENSES/little-cms2/LICENSE` |
| ExifTool | 13.55, bundled in `Resources/ExifTool` | Focus-point / metadata extraction via `/usr/bin/perl` | Copyright 2003–2026 Phil Harvey; "This is free software; you can redistribute it and/or modify it under the same terms as Perl itself" (Perl Artistic License / GNU GPL). See header of `Resources/ExifTool/exiftool`; project: https://exiftool.org/ |

Notes for redistribution:
- The bundled native libraries are copied into `FramePick.app/Contents/Frameworks` and their install names/rpaths are rewritten to `@rpath/...` so the app does not depend on Homebrew at runtime.
- LibRaw is dynamically linked. If you redistribute binaries, keep the LibRaw license files, the CDDL/LGPL notices, and make the corresponding source available per the license terms (LibRaw upstream: https://www.libraw.org/ ; Homebrew formula source metadata is available from https://formulae.brew.sh/formula/libraw).
- ExifTool is distributed as an executable Perl script and modules; its original copyright/license notice is retained in the script. A Perl interpreter (`/usr/bin/perl`) is required on macOS; FramePick also falls back to a system `exiftool` if present.
- If you add or update a dependency, add its license file here and in the app's `Contents/Resources/LICENSES` before publishing a DMG.

For source builds on Apple Silicon Homebrew typically installs these under `/opt/homebrew`. Override paths with `LIBRAW_PREFIX`, `LIBOMP_PREFIX`, `JPEGTURBO_PREFIX`, `LCMS2_PREFIX` if needed.
