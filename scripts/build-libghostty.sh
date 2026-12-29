#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REPOSITORY_ROOT=$(cd "$SCRIPT_DIR/.." && pwd)

GHOSTTY_TAG="v1.4.0"
ZIG_VERSION="0.17.0"
CACHE_ROOT="${HOME}/Library/Caches/Quiper/libghostty"
TOOLCHAIN_ROOT="${CACHE_ROOT}/zig-${ZIG_VERSION}"
GHOSTTY_DIRECTORY="${CACHE_ROOT}/ghostty-${GHOSTTY_TAG}"
ZIG_GLOBAL_CACHE_DIRECTORY="${CACHE_ROOT}/zig-global-cache"
VENDOR_DIRECTORY="${REPOSITORY_ROOT}/Vendor"
XCFRAMEWORK_DESTINATION="${VENDOR_DIRECTORY}/GhosttyKit.xcframework"
XCFRAMEWORK_PATCH_STAMP="${VENDOR_DIRECTORY}/.GhosttyKit.xcframework.patch-sha256"
PATCH_FILE="${REPOSITORY_ROOT}/scripts/patches/ghostty-terminal-snapshot.patch"

case "$(uname -m)" in
arm64)
	ZIG_ARCHITECTURE="aarch64"
	ZIG_SHA256="b607e9b9234790a008116ae5bdb71c6243b84b9fb42a53a9e70fde41c06c536a"
	;;
x86_64)
	ZIG_ARCHITECTURE="x86_64"
	ZIG_SHA256="4f9a1c5269aa17ebda5e6d3c2b89d6cbf36f7d2b22a0306e9ab98f25f95529c6"
	;;
*)
	echo "Unsupported host architecture: $(uname -m)" >&2
	exit 1
	;;
esac

ZIG_TARBALL_NAME="zig-${ZIG_ARCHITECTURE}-macos-${ZIG_VERSION}"
ZIG_TARBALL_PATH="${CACHE_ROOT}/${ZIG_TARBALL_NAME}.tar.xz"
ZIG_DOWNLOAD_URL="https://ziglang.org/download/${ZIG_VERSION}/${ZIG_TARBALL_NAME}.tar.xz"
ZIG_BINARY="${TOOLCHAIN_ROOT}/${ZIG_TARBALL_NAME}/zig"

verify_checksum() {
	local path="$1"
	local expected="$2"
	local actual
	actual="$(shasum -a 256 "$path" | awk '{print $1}')"
	[ "$actual" = "$expected" ]
}

if [ ! -d "${GHOSTTY_DIRECTORY}/.git" ]; then
	echo "Cloning Ghostty ${GHOSTTY_TAG}..."
	git clone --branch "$GHOSTTY_TAG" --depth 1 https://github.com/ghostty-org/ghostty.git "$GHOSTTY_DIRECTORY"
fi

if ! git -C "$GHOSTTY_DIRECTORY" rev-parse --verify --quiet "refs/tags/${GHOSTTY_TAG}" >/dev/null; then
	git -C "$GHOSTTY_DIRECTORY" fetch --depth 1 origin "refs/tags/${GHOSTTY_TAG}:refs/tags/${GHOSTTY_TAG}"
fi

if [ "$(git -C "$GHOSTTY_DIRECTORY" rev-parse HEAD)" != "$(git -C "$GHOSTTY_DIRECTORY" rev-parse "refs/tags/${GHOSTTY_TAG}^{commit}")" ]; then
	git -C "$GHOSTTY_DIRECTORY" checkout --detach "$GHOSTTY_TAG"
fi

if ! git -C "$GHOSTTY_DIRECTORY" apply --reverse --check "$PATCH_FILE" >/dev/null 2>&1; then
	if ! git -C "$GHOSTTY_DIRECTORY" apply --check "$PATCH_FILE"; then
		echo "Ghostty patch does not apply to ${GHOSTTY_DIRECTORY}" >&2
		exit 1
	fi
	git -C "$GHOSTTY_DIRECTORY" apply "$PATCH_FILE"
fi

PATCH_SHA256="$(shasum -a 256 "$PATCH_FILE" | awk '{print $1}')"
if [ -d "$XCFRAMEWORK_DESTINATION" ] && [ -f "$XCFRAMEWORK_PATCH_STAMP" ] && [ "$(cat "$XCFRAMEWORK_PATCH_STAMP")" = "$PATCH_SHA256" ]; then
	echo "Using existing ${XCFRAMEWORK_DESTINATION}"
	exit 0
fi

mkdir -p "$CACHE_ROOT" "$TOOLCHAIN_ROOT" "$ZIG_GLOBAL_CACHE_DIRECTORY"

if [ ! -x "$ZIG_BINARY" ]; then
	if [ ! -f "$ZIG_TARBALL_PATH" ] || ! verify_checksum "$ZIG_TARBALL_PATH" "$ZIG_SHA256"; then
		echo "Downloading Zig ${ZIG_VERSION} (${ZIG_ARCHITECTURE})..."
		rm -f "${ZIG_TARBALL_PATH}.partial"
		curl -fL --retry 3 --output "${ZIG_TARBALL_PATH}.partial" "$ZIG_DOWNLOAD_URL"
		if ! verify_checksum "${ZIG_TARBALL_PATH}.partial" "$ZIG_SHA256"; then
			echo "Zig checksum mismatch for ${ZIG_DOWNLOAD_URL}" >&2
			rm -f "${ZIG_TARBALL_PATH}.partial"
			exit 1
		fi
		mv -f "${ZIG_TARBALL_PATH}.partial" "$ZIG_TARBALL_PATH"
	fi
	tar -xf "$ZIG_TARBALL_PATH" -C "$TOOLCHAIN_ROOT"
fi

if [ ! -x "$ZIG_BINARY" ]; then
	echo "Zig binary missing at ${ZIG_BINARY}" >&2
	exit 1
fi

echo "Building Ghostty ${GHOSTTY_TAG} with Zig ${ZIG_VERSION}..."
(
	cd "$GHOSTTY_DIRECTORY"
	ZIG_GLOBAL_CACHE_DIR="$ZIG_GLOBAL_CACHE_DIRECTORY" "$ZIG_BINARY" build \
		-Demit-xcframework=true \
		-Demit-macos-app=false \
		-Doptimize=ReleaseFast \
		-Dxcframework-target=universal
)

BUILT_XCFRAMEWORK="${GHOSTTY_DIRECTORY}/macos/GhosttyKit.xcframework"
if [ ! -d "$BUILT_XCFRAMEWORK" ]; then
	echo "Ghostty build did not produce ${BUILT_XCFRAMEWORK}" >&2
	exit 1
fi

mkdir -p "$VENDOR_DIRECTORY"
STAGED_XCFRAMEWORK="${VENDOR_DIRECTORY}/.GhosttyKit.xcframework.staging.$$"
PREVIOUS_XCFRAMEWORK="${VENDOR_DIRECTORY}/.GhosttyKit.xcframework.previous.$$"
cleanup() {
	if [ -e "$PREVIOUS_XCFRAMEWORK" ]; then
		if [ ! -e "$XCFRAMEWORK_DESTINATION" ]; then
			mv "$PREVIOUS_XCFRAMEWORK" "$XCFRAMEWORK_DESTINATION" || true
		fi
		rm -rf "$PREVIOUS_XCFRAMEWORK"
	fi
	rm -rf "$STAGED_XCFRAMEWORK"
}
trap cleanup EXIT

rm -rf "$STAGED_XCFRAMEWORK"
ditto "$BUILT_XCFRAMEWORK" "$STAGED_XCFRAMEWORK"

if [ -e "$XCFRAMEWORK_DESTINATION" ]; then
	mv "$XCFRAMEWORK_DESTINATION" "$PREVIOUS_XCFRAMEWORK"
fi
mv "$STAGED_XCFRAMEWORK" "$XCFRAMEWORK_DESTINATION"
rm -rf "$PREVIOUS_XCFRAMEWORK"
printf '%s\n' "$PATCH_SHA256" > "$XCFRAMEWORK_PATCH_STAMP"

echo "Installed ${XCFRAMEWORK_DESTINATION}"
