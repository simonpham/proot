# PRoot for Otter

[PRoot](https://github.com/termux/proot) built for Android, as Otter ships it. Otter's Terminal runs Debian under it. This repository holds the exact sources the libraries were built from, the script that builds them, and the libraries themselves. It is a submodule of Otter at `third_party/proot`.

| | |
| --- | --- |
| PRoot | Termux's fork, commit [`313522956f1b`](https://github.com/termux/proot/commit/313522956f1b189a231ae26e06b345c323eb8f44) (2026-12-10). Source: `src/proot-313522956f1b.tar.gz`, made with `git archive`, and the changes in `patches` |
| talloc | 2.4.3 from [samba.org](https://download.samba.org/pub/talloc/), linked in statically. Source: `src/talloc-2.4.3.tar.gz`, unchanged |
| Toolchain | Android NDK r23c (23.2.8568313), API level 24 |
| ABIs | `arm64-v8a`, `armeabi-v7a`, `x86_64` |

`src/SHA256SUMS` lists the source tarballs and `jniLibs.sha256` the built libraries.

## What is in `jniLibs`

Each ABI has `libproot.so`, the PRoot program, and `libproot-loader.so`, the small loader PRoot starts guest programs through. Both are programs, not libraries. They are named `lib*.so` because Android only installs files with those names into an app's `nativeLibraryDir`, and apps that target Android 10 or later may only run programs from there. Otter's APK extracts them (`useLegacyPackaging`), and sets `PROOT_LOADER` to the loader's path when it starts PRoot.

## What is changed

`patches/0001` lets programs have a sandbox of their own, as Firefox does. Such a sandbox has the kernel send the program the signal `SIGSYS` for some system calls, and the program answers them itself. Android stops the calls it doesn't allow with the same signal. PRoot took all of them for Android's, so the processes that draw Firefox's pages crashed. Now it passes on the ones that are the program's own, and keeps the program's handler from getting lost.

`patches/0002` ends the programs when Android kills PRoot, as it does when an app has more than 32 processes. PRoot can't end them itself then. Before, they stayed without working: some kept the processor busy, and the Terminal they were in never closed.

## Build

On Linux or macOS, with the NDK r23c at `~/Android/Sdk/ndk/23.2.8568313` (or `NDK=...`), `python3` and `make`:

```sh
./build.sh
```

It checks the source tarballs against `src/SHA256SUMS`. For each ABI it builds talloc as a static library, using `talloc-cross-answers.txt` for the checks a cross-compiler can't run, and only waf's `talloc` target, since talloc's own tests need `telldir`, which Android lacks before API 23. It then builds PRoot with its loader kept separate, links both with 16 KB page alignment, which Android 15 and later devices and Play require, strips them into `jniLibs/<abi>/` and rewrites `jniLibs.sha256`. `mock-bin/pkg-config` keeps talloc's configure from picking up the build machine's libraries.

Building the same sources with the same NDK gives the same files, but for two bytes of padding in one of them, which a build on macOS leaves at 0. `git diff jniLibs.sha256` shows whether a rebuild changed anything.

## Licenses

- **PRoot** is free software under the GNU General Public License, version 2. See [COPYING](COPYING), which also names its authors. The copyright holder is STMicroelectronics.
- **talloc** is free software under the GNU Lesser General Public License, version 3 or later. Its license and notices are in its source tarball. Its source and PRoot's are both here, so the combined program can be rebuilt with a changed talloc.
- `build.sh`, `talloc-cross-answers.txt` and `mock-bin` follow the approach of [green-green-avk/build-proot-android](https://github.com/green-green-avk/build-proot-android) (MIT) and are offered under the same terms; see [LICENSE-build-scripts](LICENSE-build-scripts).
