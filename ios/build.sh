#!/usr/bin/env bash
# Builds an unsigned StepMania .ipa for iPhone/iPad (arm64).
#
# Needs macOS with Xcode, CMake and Ninja (brew install cmake ninja).
# GitHub Actions runs this from .github/workflows/ios-ipa.yml.
#
#   ios/build.sh            -> build-ios/StepMania.ipa
#
# The .ipa is unsigned; Sideloadly / AltStore / your own certificate sign it
# when installing (see ios/README.md).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="${WORK:-$ROOT/build-ios}"
CONFIG="${CONFIG:-Release}"
DEPLOYMENT_TARGET="${DEPLOYMENT_TARGET:-16.0}"
BUNDLE_ID="${BUNDLE_ID:-org.stepmania.StepMania}"

SDL_TAG="release-3.4.22"                                 # has UIScene support (needed for the iOS 27 SDK)
GL4ES_COMMIT="8b1a3da5d2331d0f88b70be25963182d46eed857"

mkdir -p "$WORK"
cd "$WORK"
echo "== Xcode: $(xcodebuild -version | head -1), SDK $(xcrun --sdk iphoneos --show-sdk-version)"

COMMON_IOS_ARGS=(
	-DCMAKE_SYSTEM_NAME=iOS
	-DCMAKE_OSX_SYSROOT=iphoneos
	-DCMAKE_OSX_ARCHITECTURES=arm64
	-DCMAKE_OSX_DEPLOYMENT_TARGET="$DEPLOYMENT_TARGET"
	-DCMAKE_BUILD_TYPE="$CONFIG"
	-DCMAKE_XCODE_ATTRIBUTE_CODE_SIGNING_ALLOWED=NO
	-DCMAKE_XCODE_ATTRIBUTE_CODE_SIGNING_REQUIRED=NO
	-DCMAKE_XCODE_ATTRIBUTE_CODE_SIGN_IDENTITY=
)

# --- 1. SDL3, as a framework ------------------------------------------------
if [ ! -d SDL3 ]; then
	git clone --depth 1 -b "$SDL_TAG" https://github.com/libsdl-org/SDL.git SDL3
fi
if [ ! -d sdl-build ]; then
	cmake -S SDL3 -B sdl-build -G Ninja "${COMMON_IOS_ARGS[@]}" \
		-DSDL_FRAMEWORK=ON -DSDL_SHARED=ON -DSDL_STATIC=OFF \
		-DSDL_TESTS=OFF -DSDL_EXAMPLES=OFF -DSDL_TEST_LIBRARY=OFF
fi
cmake --build sdl-build
SDL_FRAMEWORK="$(find "$WORK/sdl-build" -maxdepth 3 -name SDL3.framework -type d | head -1)"
[ -n "$SDL_FRAMEWORK" ] || { echo "SDL3.framework not found"; exit 1; }
echo "== SDL3: $SDL_FRAMEWORK"

# --- 2. gl4es (desktop OpenGL -> OpenGL ES 2) ------------------------------
if [ ! -d gl4es ]; then
	git clone https://github.com/ptitSeb/gl4es.git gl4es
	git -C gl4es checkout -q "$GL4ES_COMMIT"
	git -C gl4es apply "$ROOT/ios/patches/gl4es-ios-main-fbo.diff"
fi
if [ ! -d gl4es-build ]; then
	cmake -S gl4es -B gl4es-build -G Ninja "${COMMON_IOS_ARGS[@]}" \
		-DNOX11=ON -DNOEGL=ON -DSTATICLIB=ON
fi
cmake --build gl4es-build
GL4ES_LIB="$(find "$WORK/gl4es" "$WORK/gl4es-build" -name 'libGL.a' | head -1)"
[ -n "$GL4ES_LIB" ] || { echo "libGL.a (gl4es) not found"; exit 1; }
echo "== gl4es: $GL4ES_LIB"

# Keep only aliases whose gl4es implementation exists in this build.
nm -gU "$GL4ES_LIB" 2>/dev/null | awk 'NF>=3 {print $3}' | sort -u > gl4es-symbols.txt
grep -v '^#' "$ROOT/ios/gl4es-aliases.txt" | \
	awk 'NR==FNR {have[$1]=1; next} ($1 in have)' gl4es-symbols.txt - > gl4es-aliases.txt
echo "== gl4es aliases: $(wc -l < gl4es-aliases.txt)"

# --- 2b. FFmpeg (movie backgrounds), static, for iphoneos arm64 -------------
FF_SRC="$ROOT/extern/ffmpeg"
FF_PREFIX="$WORK/ffmpeg-install"
WITH_FFMPEG=OFF
if [ -x "$FF_SRC/configure" ]; then
	if [ ! -f "$FF_PREFIX/lib/libavcodec.a" ]; then
		SDK_PATH="$(xcrun --sdk iphoneos --show-sdk-path)"
		IOS_CC="$(xcrun --sdk iphoneos -f clang)"
		FF_FLAGS="-arch arm64 -isysroot $SDK_PATH -miphoneos-version-min=$DEPLOYMENT_TARGET"
		rm -rf ffmpeg-build && mkdir ffmpeg-build
		( cd ffmpeg-build && "$FF_SRC/configure" \
			--prefix="$FF_PREFIX" \
			--enable-cross-compile --target-os=darwin --arch=aarch64 \
			--cc="$IOS_CC" --as="$IOS_CC" --sysroot="$SDK_PATH" \
			--extra-cflags="$FF_FLAGS -w" --extra-ldflags="$FF_FLAGS" \
			--disable-autodetect --disable-programs --disable-doc \
			--disable-avdevice --disable-avfilter --disable-devices --disable-filters \
			--disable-network --disable-postproc --disable-swresample \
			--disable-lzma --disable-bzlib --disable-iconv \
			--enable-zlib \
			--enable-pthreads --enable-static --disable-shared --enable-pic \
			> "$WORK/ffmpeg-configure.log" 2>&1 ) || {
				echo "FFmpeg configure failed:"; tail -60 "$WORK/ffmpeg-configure.log"
				tail -80 ffmpeg-build/ffbuild/config.log 2>/dev/null; exit 1; }
		make -C ffmpeg-build -j"$(sysctl -n hw.ncpu)" > "$WORK/ffmpeg-make.log" 2>&1 || {
			echo "FFmpeg build failed:"; grep -E "error" "$WORK/ffmpeg-make.log" | head -40; tail -40 "$WORK/ffmpeg-make.log"; exit 1; }
		make -C ffmpeg-build install > /dev/null
	fi
	WITH_FFMPEG=ON
	echo "== FFmpeg: $(ls "$FF_PREFIX/lib")"
else
	echo "== FFmpeg source not checked out; building without movie backgrounds"
fi

# --- 2c. libarchive (unpacking .zip/.rar song archives), static ----------------
LA_PREFIX="$WORK/libarchive-install"
if [ ! -f "$LA_PREFIX/lib/libarchive.a" ]; then
	rm -rf libarchive-src libarchive-build
	git clone -q --depth 1 --branch v3.8.9 https://github.com/libarchive/libarchive.git libarchive-src
	cmake -S libarchive-src -B libarchive-build -G Ninja \
		-DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_ARCHITECTURES=arm64 \
		-DCMAKE_OSX_DEPLOYMENT_TARGET="$DEPLOYMENT_TARGET" \
		-DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$LA_PREFIX" \
		-DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY \
		-DBUILD_SHARED_LIBS=OFF -DENABLE_TEST=OFF \
		-DENABLE_TAR=OFF -DENABLE_CPIO=OFF -DENABLE_CAT=OFF -DENABLE_UNZIP=OFF \
		-DENABLE_OPENSSL=OFF -DENABLE_MBEDTLS=OFF -DENABLE_NETTLE=OFF \
		-DENABLE_LIBB2=OFF -DENABLE_LZ4=OFF -DENABLE_LZO=OFF -DENABLE_LZMA=OFF \
		-DENABLE_ZSTD=OFF -DENABLE_LIBXML2=OFF -DENABLE_EXPAT=OFF -DENABLE_PCREPOSIX=OFF \
		-DENABLE_PCRE2POSIX=OFF -DENABLE_LIBGCC=OFF -DENABLE_CNG=OFF -DENABLE_ICONV=OFF \
		-DENABLE_ACL=OFF -DENABLE_XATTR=OFF -DENABLE_WIN32_XMLLITE=OFF \
		-DENABLE_ZLIB=ON -DENABLE_BZip2=ON \
		> "$WORK/libarchive-configure.log" 2>&1 || {
			echo "libarchive configure failed:"; tail -60 "$WORK/libarchive-configure.log"; exit 1; }
	cmake --build libarchive-build --target archive_static > "$WORK/libarchive-build.log" 2>&1 || {
		echo "libarchive build failed:"; grep -E "error" "$WORK/libarchive-build.log" | head -40; tail -30 "$WORK/libarchive-build.log"; exit 1; }
	mkdir -p "$LA_PREFIX/lib" "$LA_PREFIX/include"
	cp "$(find libarchive-build -name 'libarchive*.a' | head -1)" "$LA_PREFIX/lib/libarchive.a"
	cp libarchive-src/libarchive/archive.h libarchive-src/libarchive/archive_entry.h "$LA_PREFIX/include/"
fi
echo "== libarchive: $(ls -la "$LA_PREFIX/lib/libarchive.a" | awk '{print $5}') bytes"

# --- 3. StepMania -------------------------------------------------------------
cmake -S "$ROOT" -B sm-build -G Xcode "${COMMON_IOS_ARGS[@]}" \
	-DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY \
	-DHAVE__MKDIR= \
	-DHAVE_ENDIAN_H= \
	-DSM_SDL3_FRAMEWORK="$SDL_FRAMEWORK" \
	-DSM_GL4ES_LIBRARY="$GL4ES_LIB" \
	-DSM_GL4ES_ALIASES="$WORK/gl4es-aliases.txt" \
	-DSM_IOS_BUNDLE_ID="$BUNDLE_ID" \
	-DSM_IOS_BUILD_NUMBER="${GITHUB_RUN_NUMBER:-0}" \
	-DWITH_FFMPEG="$WITH_FFMPEG" -DSM_FFMPEG_PREFIX="$FF_PREFIX" -DSM_LIBARCHIVE_PREFIX="$LA_PREFIX" -DWITH_MINIMAID=OFF
set +e
cmake --build sm-build --config "$CONFIG" --target StepMania -- -sdk iphoneos -quiet \
	-IDEBuildingContinueBuildingAfterErrors=YES > "$WORK/xcodebuild.log" 2>&1
BUILD_STATUS=$?
set -e
grep -v -E "warning:|^\s*$" "$WORK/xcodebuild.log" | tail -40
if [ "$BUILD_STATUS" != 0 ]; then
	echo "== Errors:"
	grep -E " error: |^ld: |Undefined symbol|referenced from" "$WORK/xcodebuild.log" | sort -u | head -200
	exit 1
fi

APP="$(find "$WORK/sm-build" -name 'StepMania.app' -type d -path "*$CONFIG-iphoneos*" | head -1)"
[ -n "$APP" ] || APP="$(find "$WORK/sm-build" "$ROOT" -maxdepth 4 -name 'StepMania.app' -type d | head -1)"
[ -n "$APP" ] || { echo "StepMania.app not found"; exit 1; }
echo "== App: $APP"

echo "== Info.plist as built:"
plutil -p "$APP/Info.plist" | grep -E "DTPlatformVersion|DTXcode|UIDeviceFamily|UIApplicationSceneManifest|UISceneDelegateClassName|UIRequiresFullScreen|CFBundleShortVersionString|CFBundleVersion|CFBundleIcon|DTSDKName|MinimumOSVersion|UILaunchScreen" -A3 | head -60
ls "$APP" | grep -i -E "Assets.car|AppIcon" || echo "warning: no compiled icon"

# Sanity checks that catch the usual packaging mistakes.
[ -f "$APP/Frameworks/SDL3.framework/SDL3" ] || { echo "SDL3.framework was not embedded"; exit 1; }
for d in Themes NoteSkins Data; do
	[ -d "$APP/$d" ] || [ -d "$APP/Resources/$d" ] || { echo "Missing $d in the app bundle"; exit 1; }
done
otool -L "$APP/StepMania" | grep -q OpenGLES && echo "warning: StepMania links OpenGLES directly (gl4es aliases may be bypassed)"

# --- 4. Package ----------------------------------------------------------------
rm -rf Payload StepMania.ipa
mkdir Payload
cp -R "$APP" Payload/
( cd "$WORK" && zip -qry StepMania.ipa Payload )
rm -rf Payload
echo "== Built $WORK/StepMania.ipa ($(du -h StepMania.ipa | cut -f1)), version 5.1.${GITHUB_RUN_NUMBER:-0} (build ${GITHUB_RUN_NUMBER:-0})"
