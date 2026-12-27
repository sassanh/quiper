#!/bin/bash
set -euo pipefail

# Define variables
APP_NAME="Quiper"
SCHEME="Quiper"
PROJECT="Quiper.xcodeproj"
CONFIGURATION=${CONFIGURATION:-"Release"}
BUILD_DIR="build"

detect_version() {
	if [[ "${GITHUB_REF_TYPE:-}" == "tag" && "${GITHUB_REF_NAME:-}" == v* ]]; then
		echo "${GITHUB_REF_NAME#v}"
		return
	fi

	if git describe --tags --match "v*" --abbrev=0 >/dev/null 2>&1; then
		git describe --tags --match "v*" --abbrev=0 | sed 's/^v//'
		return
	fi

	local latest_tag
	latest_tag=$(git tag -l 'v*' --sort=-v:refname | head -1 | sed 's/^v//')
	if [ -n "$latest_tag" ]; then
		echo "$latest_tag"
		return
	fi

	if [ -f Quiper.xcodeproj/project.pbxproj ]; then
		local marketing_version
		marketing_version=$(grep -m1 'MARKETING_VERSION = ' Quiper.xcodeproj/project.pbxproj | sed -E 's/.*MARKETING_VERSION = ([^;]+);/\1/' | tr -d ' ')
		if [ -n "$marketing_version" ]; then
			echo "$marketing_version"
			return
		fi
	fi

	echo "0.0.0"
}

APP_VERSION=${APP_VERSION:-$(detect_version)}
APP_BUILD=${APP_BUILD:-${GITHUB_RUN_NUMBER:-$(date +'%Y%m%d%H%M')}}

echo "🏗️  Building $APP_NAME v$APP_VERSION ($APP_BUILD)..."

# Clean previous builds
rm -rf "$BUILD_DIR"

# libghostty is built from official Ghostty source into Vendor/ and is not
# committed. Provision it before xcodebuild asks for the framework.
LIBGHOSTTY_XCFRAMEWORK="Vendor/GhosttyKit.xcframework"
if [ ! -d "$LIBGHOSTTY_XCFRAMEWORK" ]; then
	echo "📦 GhosttyKit.xcframework missing; running scripts/build-libghostty.sh..."
	"$(dirname "$0")/scripts/build-libghostty.sh"
fi

# Build with xcodebuild
SIGNING_IDENTITY=${SIGNING_IDENTITY:-"-"}

# Build for any Mac, not just the host: without a generic destination,
# xcodebuild picks the concrete "My Mac" destination and emits only the
# host's architecture.
XCODEBUILD_ARGS=(
	-project "$PROJECT"
	-scheme "$SCHEME"
	-configuration "$CONFIGURATION"
	-destination "generic/platform=macOS"
	-derivedDataPath "$BUILD_DIR"
	MARKETING_VERSION="$APP_VERSION"
	CURRENT_PROJECT_VERSION="$APP_BUILD"
	CODE_SIGN_IDENTITY="$SIGNING_IDENTITY"
)

# If an explicit DEVELOPMENT_TEAM env variable is provided, override the project settings
if [ -n "${DEVELOPMENT_TEAM:-}" ]; then
	XCODEBUILD_ARGS+=("DEVELOPMENT_TEAM=$DEVELOPMENT_TEAM")
elif [ "$SIGNING_IDENTITY" = "-" ]; then
	XCODEBUILD_ARGS+=("DEVELOPMENT_TEAM=")
fi

xcodebuild "${XCODEBUILD_ARGS[@]}" clean build

# Find the built app. Keep this lookup deterministic: the helper's
# standalone staging bundle is outside the products directory by design
# (test sessions resolve app launches ambiguously when a second app named
# Quiper.app lives in the products tree), so never "search" for app bundles
# by name here — name order alone must not decide what ships.
APP_PATH="$BUILD_DIR/Build/Products/$CONFIGURATION/$APP_NAME.app"

if [ ! -d "$APP_PATH" ]; then
	echo "❌ Error: $APP_NAME.app not found at $APP_PATH"
	exit 1
fi

# The engine shell helper is the terminal's entry point and nested signed
# code: a build that dropped it must fail here, not at the first terminal.
ENGINE_SHELL_PATH="$APP_PATH/Contents/MacOS/QuiperEngineShell"
if [ ! -f "$ENGINE_SHELL_PATH" ]; then
	echo "❌ Error: QuiperEngineShell not found at $ENGINE_SHELL_PATH"
	exit 1
fi

# The release artifact must run natively on both Apple silicon and Intel;
# refuse to ship a build that lost either slice.
if [ "$CONFIGURATION" = "Release" ]; then
	BUILT_ARCHS=$(lipo -archs "$APP_PATH/Contents/MacOS/$APP_NAME" 2>/dev/null || true)
	if [[ "$BUILT_ARCHS" != *arm64* || "$BUILT_ARCHS" != *x86_64* ]]; then
		echo "❌ Error: $APP_NAME is not universal (architectures: ${BUILT_ARCHS:-unknown})"
		exit 1
	fi
	HELPER_ARCHS=$(lipo -archs "$ENGINE_SHELL_PATH" 2>/dev/null || true)
	if [[ "$HELPER_ARCHS" != *arm64* || "$HELPER_ARCHS" != *x86_64* ]]; then
		echo "❌ Error: QuiperEngineShell is not universal (architectures: ${HELPER_ARCHS:-unknown})"
		exit 1
	fi
	# The xcframework slice the app links into its binary must cover both
	# architectures too; a single-arch Ghostty would silently limit the app.
	LIBGHOSTTY_BINARY="$LIBGHOSTTY_XCFRAMEWORK/macos-arm64_x86_64/ghostty-internal.a"
	if [ ! -f "$LIBGHOSTTY_BINARY" ]; then
		echo "❌ Error: libghostty macOS slice not found at $LIBGHOSTTY_BINARY"
		exit 1
	fi
	LIBGHOSTTY_ARCHS=$(lipo -archs "$LIBGHOSTTY_BINARY" 2>/dev/null || true)
	if [[ "$LIBGHOSTTY_ARCHS" != *arm64* || "$LIBGHOSTTY_ARCHS" != *x86_64* ]]; then
		echo "❌ Error: libghostty macOS slice is not universal (architectures: ${LIBGHOSTTY_ARCHS:-unknown})"
		exit 1
	fi
fi

# Copy to root for easy access. Replace, never merge: leftover files from
# an earlier build would sit outside the code seal and invalidate it.
rm -rf "./$APP_NAME.app"
cp -R "$APP_PATH" .

if [ "$SIGNING_IDENTITY" != "-" ] && command -v codesign >/dev/null 2>&1; then
	# The host app's entitlements file only: the helper is re-signed below
	# with its own identity and its own entitlements, so only the host's
	# exact path may be used here.
	XCENT="$BUILD_DIR/Build/Intermediates.noindex/Quiper.build/$CONFIGURATION/Quiper.build/$APP_NAME.app.xcent"
	if [ -f "$XCENT" ]; then
		/usr/libexec/PlistBuddy -c "Delete :com.apple.security.get-task-allow" "$XCENT" 2>/dev/null || true
		echo "🔏 Re-signing for distribution (identity: $SIGNING_IDENTITY)..."
		# Nested code first: the outer seal covers the helper, and --deep
		# would push the main app's entitlements into it.
		# Every nested login-item helper: a release build nests Quiper.app and
		# a development build QuiperDev.app, so signing by one hard-coded name
		# could skip the helper silently. The glob stays inside the app bundle.
		for helper in "$APP_NAME.app/Contents/Library/LoginItems/"*.app; do
			if [ -d "$helper" ]; then
				codesign --force --options runtime --timestamp --sign "$SIGNING_IDENTITY" "$helper"
			fi
		done
		# The engine shell helper does not need the host's entitlements, but as
		# nested code it must carry its own distribution-grade signature before
		# the outer seal is applied.
		ENGINE_SHELL="$APP_NAME.app/Contents/MacOS/QuiperEngineShell"
		codesign --force --options runtime --timestamp --sign "$SIGNING_IDENTITY" "$ENGINE_SHELL"
		# If the Ghostty slice ever embeds a dylib, it is nested code too. The
		# static slice needs no pass here.
		for dylib in "$APP_NAME.app/Contents/Frameworks/"*.dylib; do
			if [ -f "$dylib" ]; then
				codesign --force --options runtime --timestamp --sign "$SIGNING_IDENTITY" "$dylib"
			fi
		done
		codesign --force --options runtime --timestamp --sign "$SIGNING_IDENTITY" --entitlements "$XCENT" "$APP_NAME.app"
	fi
fi

echo "✅ Successfully built $APP_NAME.app"
echo "   Location: $(pwd)/$APP_NAME.app"
