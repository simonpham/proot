#!/bin/bash
# Builds PRoot and its loader for Android, from the sources in src/ and the
# changes in patches/, into jniLibs/<abi>/ as libproot.so and
# libproot-loader.so, the names Android installs into an app's
# nativeLibraryDir.
#
# Needs: Linux or macOS, the Android NDK r23c (NDK=... or
# ~/Android/Sdk/ndk/23.2.8568313), python3, make. talloc is built as a static
# library and linked in.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
NDK="${NDK:-$HOME/Android/Sdk/ndk/23.2.8568313}"
case "$(uname)" in Darwin) host=darwin-x86_64 ;; *) host=linux-x86_64 ;; esac
BIN="$NDK/toolchains/llvm/prebuilt/$host/bin"
API=24
PROOT_SRC="$HERE/src/proot-313522956f1b.tar.gz"
TALLOC_SRC="$HERE/src/talloc-2.4.3.tar.gz"
WORK="${WORK:-$HERE/.build}"

(cd "$HERE/src" && sha256sum -c --quiet SHA256SUMS)

rm -rf "$WORK" && mkdir -p "$WORK"
# waf looks for "python"; some systems only have python3.
mkdir -p "$WORK/shim" && ln -sf "$(command -v python3)" "$WORK/shim/python"
export PATH="$WORK/shim:$PATH"

for target in aarch64:arm64-v8a armv7a:armeabi-v7a x86_64:x86_64; do
  arch="${target%%:*}"
  abi="${target#*:}"
  case "$arch" in
    armv7a) triple=armv7a-linux-androideabi ;;
    *) triple=$arch-linux-android ;;
  esac
  cc="$BIN/$triple$API-clang"
  static="$WORK/static-$arch"
  mkdir -p "$static/include" "$static/lib"

  # talloc, as a static library. Only the library target: talloc's own
  # tests use telldir, which Android lacks before API 23.
  rm -rf "$WORK/talloc" && mkdir "$WORK/talloc"
  tar -xzf "$TALLOC_SRC" -C "$WORK/talloc" --strip-components=1
  (
    cd "$WORK/talloc"
    cp "$HERE/talloc-cross-answers.txt" cross-answers.txt
    # talloc's configure probes the host's pkg-config; a failing one keeps
    # it from finding host libraries.
    export PATH="$HERE/mock-bin:$PATH" CC="$cc" AR="$BIN/llvm-ar"
    ./configure --prefix="$WORK/talloc-root" --disable-rpath --disable-python \
      --cross-compile --cross-answers=cross-answers.txt >/dev/null
    PYTHONHASHSEED=1 WAF_MAKE=1 ./buildtools/bin/waf build --targets=talloc >/dev/null
    "$BIN/llvm-ar" rcs "$static/lib/libtalloc.a" bin/default/talloc*.o
    cp talloc.h "$static/include/"
  )

  # PRoot, with its loader kept as a separate file (PROOT_LOADER points
  # PRoot at it at run time).
  rm -rf "$WORK/proot" && mkdir "$WORK/proot"
  tar -xzf "$PROOT_SRC" -C "$WORK/proot" --strip-components=1
  for change in "$HERE"/patches/*.patch; do
    patch -s -p1 -d "$WORK/proot" < "$change"
  done
  (
    cd "$WORK/proot/src"
    # Not git: it would put the version of whatever repository this is in.
    # 16 KB pages: Android 15 and later run on devices with them, and Play
    # requires ELF segments aligned to match.
    CFLAGS="-I$static/include" \
      LDFLAGS="-L$static/lib -Wl,-z,max-page-size=16384" \
      LOADER_LDFLAGS="-Wl,-z,max-page-size=16384" make -s \
      CC="$cc" STRIP="$BIN/llvm-strip" OBJCOPY="$BIN/llvm-objcopy" \
      OBJDUMP="$BIN/llvm-objdump" PROOT_UNBUNDLE_LOADER=. GIT=false proot loader >/dev/null
    out="$HERE/jniLibs/$abi"
    mkdir -p "$out"
    "$BIN/llvm-strip" -o "$out/libproot.so" proot
    "$BIN/llvm-strip" -o "$out/libproot-loader.so" loader/loader
    chmod 644 "$out"/*.so
  )
  echo "built $abi"
done

(cd "$HERE" && find jniLibs -name "*.so" | sort | xargs sha256sum > jniLibs.sha256)
rm -rf "$WORK"
