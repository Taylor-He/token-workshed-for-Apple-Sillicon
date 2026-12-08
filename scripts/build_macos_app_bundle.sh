#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export MACOSX_DEPLOYMENT_TARGET=14.0
APP_NAME="Token Workshed 0.3.0.app"
APP_OUTPUT_DIR="${TOKEN_WORKSHED_APP_OUTPUT_DIR:-$ROOT_DIR/dist}"
if [[ "$APP_OUTPUT_DIR" != /* ]]; then
  echo "App output directory must be an absolute path: $APP_OUTPUT_DIR" >&2
  exit 2
fi
APP_PATH="$APP_OUTPUT_DIR/$APP_NAME"
MACOS_DIR="$APP_PATH/Contents/MacOS"
RESOURCES_DIR="$APP_PATH/Contents/Resources"
APP_ICON_COMPOSER_SOURCE="$ROOT_DIR/assets/brand/Token Workshed.icon"
ROBO_SERVER_APP_SOURCE="${TOKEN_WORKSHED_ROBOSERVER_APP_SOURCE:-$ROOT_DIR/dist/token-workshed-roboserver.app}"
MIRAGE_SOURCE_DIR="${TOKEN_WORKSHED_MIRAGE_SOURCE_DIR:-$ROOT_DIR/../Mirage Virtual Machines}"
ICON_STAGE_DIR="$ROOT_DIR/build/workshed030-icon-source"
ICON_COMPILE_DIR="$ROOT_DIR/build/workshed030-icon-compiled"
ICON_INFO_PLIST="$ROOT_DIR/build/workshed030-icon-info.plist"
UI_HELPER_APP_PATH="$APP_PATH/Contents/Helpers/Workshed UI.app"
UI_HELPER_MACOS_DIR="$UI_HELPER_APP_PATH/Contents/MacOS"
COMPANION_APP_NAME="Token Workshed 0.3.0 IDE.app"
COMPANION_APP_PATH="$APP_OUTPUT_DIR/$COMPANION_APP_NAME"
APP_BUNDLE_ID="${TOKEN_WORKSHED_APP_BUNDLE_ID:-com.taylorhe.tokenworkshed.workshed030}"
COMPANION_BUNDLE_ID="${TOKEN_WORKSHED_IDE_BUNDLE_ID:-com.taylorhe.tokenworkshed.workshed030.ide}"
APP_VERSION="${TOKEN_WORKSHED_VERSION:-0.3.0}"
COMPANION_MACOS_DIR="$COMPANION_APP_PATH/Contents/MacOS"
COMPANION_RESOURCES_DIR="$COMPANION_APP_PATH/Contents/Resources"
NATIVE_UI_SRC="${TOKEN_WORKSHED_NATIVE_UI_SOURCE_BIN:-$ROOT_DIR/native-ui/target/release/token-workshed-native-ui}"
NATIVE_UI_DEST="$UI_HELPER_MACOS_DIR/token-workshed-native-ui"
LAUNCHER_SRC="$ROOT_DIR/native-ui/src/macos_app_launcher.swift"
BACKEND_RUNNER_SRC="$ROOT_DIR/native-ui/src/macos_backend_runner.swift"
COMPANION_LAUNCHER_SRC="$ROOT_DIR/native-ui/src/macos_ide_launcher.swift"
BACKUP_DIR="$ROOT_DIR/build/app-backups"
APP_BUILD_KIND="${TOKEN_WORKSHED_APP_BUILD_KIND:-release}"
ISOLATED_DATA_ROOT="${TOKEN_WORKSHED_ISOLATED_DATA_ROOT:-}"
SWIFT_MODULE_CACHE_DIR="${TOKEN_WORKSHED_SWIFT_MODULE_CACHE:-$ROOT_DIR/build/swift-module-cache}"
CLANG_MODULE_CACHE_DIR="${TOKEN_WORKSHED_CLANG_MODULE_CACHE:-$ROOT_DIR/build/clang-module-cache}"

case "$APP_BUILD_KIND" in
  release|development) ;;
  isolated-test)
    if [[ -z "$ISOLATED_DATA_ROOT" || "$ISOLATED_DATA_ROOT" != /* ]]; then
      echo "TOKEN_WORKSHED_ISOLATED_DATA_ROOT must be an absolute path for isolated-test builds." >&2
      exit 2
    fi
    ;;
  *)
    echo "TOKEN_WORKSHED_APP_BUILD_KIND must be release, development, or isolated-test." >&2
    exit 2
    ;;
esac

if [[ ! "$APP_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Invalid app version: $APP_VERSION (expected MAJOR.MINOR.PATCH)." >&2
  exit 2
fi

if [[ ! -x "$NATIVE_UI_SRC" ]]; then
  echo "Missing native UI binary: $NATIVE_UI_SRC"
  echo "Build it first with: cd native-ui && cargo build --release"
  exit 1
fi

if [[ ! -d "$APP_ICON_COMPOSER_SOURCE" || ! -f "$APP_ICON_COMPOSER_SOURCE/icon.json" ]]; then
  echo "Missing Token Workshed Icon Composer document: $APP_ICON_COMPOSER_SOURCE" >&2
  exit 1
fi
mkdir -p "$BACKUP_DIR"
mkdir -p "$SWIFT_MODULE_CACHE_DIR" "$CLANG_MODULE_CACHE_DIR"
if [[ -e "$APP_PATH" ]]; then
  backup_name="Token Workshed 0.3.0.app.$(date +%Y%m%d-%H%M%S).bak"
  mv "$APP_PATH" "$BACKUP_DIR/$backup_name"
  echo "Moved existing app bundle to: $BACKUP_DIR/$backup_name"
fi

mkdir -p "$MACOS_DIR" "$RESOURCES_DIR" "$UI_HELPER_MACOS_DIR"

# The manager must travel with the app. The installer also places source under
# Application Support for upgrades, but a fresh app launch must not depend on
# an uninstalled source component or a developer checkout.
APP_SOURCE_DIR="$RESOURCES_DIR/source"
mkdir -p "$APP_SOURCE_DIR"
COPYFILE_DISABLE=1 rsync -a \
  --exclude "/.git" \
  --exclude "/.venv/" --exclude "/venv/" --exclude "/__pycache__/" \
  --exclude "/*.py[co]" --exclude "**/__pycache__/***" --exclude "**/*.py[co]" \
  --exclude "/.DS_Store" --exclude "/.pytest_cache/" --exclude "/.ruff_cache/" \
  --exclude "/tests/" --exclude "/examples/" --exclude "**/tests/" --exclude "**/examples/" \
  --exclude "/*.egg-info/" --exclude "/.token-workshed-state/" \
  --exclude "/.openclaw/" --exclude "/.codex/" --exclude "/.aws/" \
  --exclude "/.ssh/" --exclude "/.gnupg/" --exclude "/node_modules/" \
  --include "/docs/" --include "/docs/0.3.0/" --include "/docs/0.3.0/***" --exclude "/docs/**" \
  --include "**/.env.example" --exclude "**/.env" --exclude "**/.env.*" \
  --exclude "**/*.log" --exclude "**/.DS_Store" --exclude "._*" --exclude "**/._*" \
  --exclude "/build/" --exclude "/dist/" --exclude "/release-candidate/" --exclude "/testdist*/" \
  --exclude "/native-ui/target/" --exclude "/native-ui/vendor/" \
  --exclude "/integrations/cypherclaw/" --exclude "/integrations/hermes/" \
  --exclude "/integrations/openclaw" --exclude "/integrations/node-runtime/" \
  --exclude "/memory/" --exclude "/AGENTS.md" --exclude "/BOOTSTRAP.md" \
  --exclude "/HEARTBEAT.md" --exclude "/IDENTITY.md" --exclude "/MEMORY.md" \
  --exclude "/SOUL.md" --exclude "/TOOLS.md" --exclude "/USER.md" \
  "$ROOT_DIR/" "$APP_SOURCE_DIR/"

if [[ ! -f "$APP_SOURCE_DIR/token_workshed_nextcore/desktop_ui.py" ]]; then
  echo "Bundled manager source is incomplete: $APP_SOURCE_DIR" >&2
  exit 1
fi
if find "$APP_SOURCE_DIR" \( -name '.venv' -o -name '.git' -o -name '._*' -o -name '.env' -o -name '*.pem' -o -name '*.p12' \) -print -quit | grep -q .; then
  echo "Bundled manager source contains forbidden cache, metadata, or secret material." >&2
  exit 1
fi
cp "$ROOT_DIR/scripts/install_gpu_telemetry_authorization.sh" "$RESOURCES_DIR/install_gpu_telemetry_authorization.sh"
cp "$ROOT_DIR/scripts/uninstall_gpu_telemetry_authorization.sh" "$RESOURCES_DIR/uninstall_gpu_telemetry_authorization.sh"
chmod 644 "$RESOURCES_DIR/install_gpu_telemetry_authorization.sh" "$RESOURCES_DIR/uninstall_gpu_telemetry_authorization.sh"
if [[ -d "$MIRAGE_SOURCE_DIR" ]]; then
  mirage_build="$MIRAGE_SOURCE_DIR/.build"
  mirage_bundle_source="$RESOURCES_DIR/mirage-source"
  mirage_bundle_build="$mirage_bundle_source/.build"
  mirage_kernel="$mirage_build/kernel-arm64"
  mirage_instance_image="$mirage_build/mirage-alpine-3.24.4-aarch64-instance.cpio.gz"
  mirage_instance_manifest="$mirage_build/mirage-alpine-3.24.4-aarch64-instance.manifest"
  mirage_vz_helper_source="$MIRAGE_SOURCE_DIR/tools/macos-vz-instance/main.swift"
  mirage_vz_entitlements="$MIRAGE_SOURCE_DIR/tools/macos-vz-smoke/MirageVirtualization.entitlements"
  if [[ -r "$mirage_vz_helper_source" \
      && -r "$mirage_vz_entitlements" \
      && -r "$mirage_kernel/Image" \
      && -r "$mirage_kernel/kernel.version" \
      && -r "$mirage_kernel/kernel.config.sha256" \
      && -r "$mirage_instance_image" \
      && -r "$mirage_instance_manifest" ]]; then
    mkdir -p "$mirage_bundle_build/kernel-arm64" \
      "$mirage_bundle_source/tools/macos-vz-instance" \
      "$mirage_bundle_source/kernel"
    mkdir -p "$SWIFT_MODULE_CACHE_DIR" "$CLANG_MODULE_CACHE_DIR"
    swiftc -swift-version 5 -O -framework Virtualization -parse-as-library \
      -module-cache-path "$SWIFT_MODULE_CACHE_DIR" \
      -Xcc "-fmodules-cache-path=$CLANG_MODULE_CACHE_DIR" \
      "$mirage_vz_helper_source" -o "$mirage_bundle_build/mirage-vz-instance"
    /usr/bin/codesign --force --sign - --entitlements "$mirage_vz_entitlements" \
      "$mirage_bundle_build/mirage-vz-instance"
    cp "$MIRAGE_SOURCE_DIR/go.mod" "$mirage_bundle_source/go.mod"
    cp "$mirage_vz_helper_source" "$mirage_bundle_source/tools/macos-vz-instance/main.swift"
    cp "$MIRAGE_SOURCE_DIR/kernel/build-arm64.sh" "$mirage_bundle_source/kernel/build-arm64.sh"
    cp "$MIRAGE_SOURCE_DIR/kernel/Containerfile" "$mirage_bundle_source/kernel/Containerfile"
    cp "$mirage_kernel/Image" "$mirage_bundle_build/kernel-arm64/Image"
    cp "$mirage_kernel/kernel.version" "$mirage_bundle_build/kernel-arm64/kernel.version"
    cp "$mirage_kernel/kernel.config.sha256" "$mirage_bundle_build/kernel-arm64/kernel.config.sha256"
    cp "$mirage_instance_image" "$mirage_bundle_build/mirage-alpine-3.24.4-aarch64-instance.cpio.gz"
    cp "$mirage_instance_manifest" "$mirage_bundle_build/mirage-alpine-3.24.4-aarch64-instance.manifest"
    GOOS=darwin GOARCH=arm64 GOCACHE="$ROOT_DIR/build/mirage-go-cache" \
      go -C "$MIRAGE_SOURCE_DIR" build -trimpath -buildvcs=false \
      -ldflags='-buildid= -s -w' -o "$RESOURCES_DIR/mirage-execd" ./cmd/mirage-execd
    chmod 500 "$RESOURCES_DIR/mirage-execd" "$mirage_bundle_build/mirage-vz-instance"
    chmod 400 "$mirage_bundle_build/kernel-arm64/Image" \
      "$mirage_bundle_build/kernel-arm64/kernel.version" \
      "$mirage_bundle_build/kernel-arm64/kernel.config.sha256" \
      "$mirage_bundle_build/mirage-alpine-3.24.4-aarch64-instance.cpio.gz" \
      "$mirage_bundle_build/mirage-alpine-3.24.4-aarch64-instance.manifest"
    echo "Bundled the local mirage.instance.v1 manager, Alpine Base image, kernel, disk builder context, and Virtualization helper."
  else
    echo "Mirage source found, but its signed helper or pinned Alpine/kernel assets are incomplete; this app build will keep Local Mirage unavailable."
  fi
else
  echo "Mirage source checkout not found; this app build will keep Local Mirage unavailable."
fi
if [[ -d "$ROBO_SERVER_APP_SOURCE" ]]; then
  ditto "$ROBO_SERVER_APP_SOURCE" "$RESOURCES_DIR/token-workshed-roboserver.app"
else
  echo "RoboServer bundle not found; continuing without the optional bundled RoboServer app."
fi

rm -rf "$ICON_STAGE_DIR" "$ICON_COMPILE_DIR"
mkdir -p "$ICON_STAGE_DIR" "$ICON_COMPILE_DIR"
ditto "$APP_ICON_COMPOSER_SOURCE" "$ICON_STAGE_DIR/AppIcon.icon"
if ! xcrun actool \
  "$ICON_STAGE_DIR/AppIcon.icon" \
  --compile "$ICON_COMPILE_DIR" \
  --output-format human-readable-text \
  --notices \
  --warnings \
  --output-partial-info-plist "$ICON_INFO_PLIST" \
  --app-icon AppIcon \
  --enable-on-demand-resources NO \
  --development-region en \
  --target-device mac \
  --minimum-deployment-target "$MACOSX_DEPLOYMENT_TARGET" \
  --platform macosx \
  >"$ICON_STAGE_DIR/actool.log" 2>&1; then
  tail -n 20 "$ICON_STAGE_DIR/actool.log" >&2
fi

if [[ -f "$ICON_COMPILE_DIR/AppIcon.icns" && -f "$ICON_COMPILE_DIR/Assets.car" ]]; then
  cp "$ICON_COMPILE_DIR/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
  cp "$ICON_COMPILE_DIR/Assets.car" "$RESOURCES_DIR/Assets.car"
else
  previous_icon_resources=""
  for candidate in "$BACKUP_DIR"/Token\ Workshed\ 0.3.0.app.*.bak/Contents/Resources; do
    if [[ -f "$candidate/AppIcon.icns" && -f "$candidate/Assets.car" \
          && "$candidate/AppIcon.icns" -nt "$APP_ICON_COMPOSER_SOURCE/icon.json" \
          && ( -z "$previous_icon_resources" \
               || "$candidate/AppIcon.icns" -nt "$previous_icon_resources/AppIcon.icns" ) ]]; then
      previous_icon_resources="$candidate"
    fi
  done
  if [[ -z "$previous_icon_resources" ]]; then
    echo "Icon Composer did not produce app icon assets, and no current compiled icon is available." >&2
    exit 1
  fi
  echo "Reusing the latest compiled icon matching the current Icon Composer source."
  cp "$previous_icon_resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
  cp "$previous_icon_resources/Assets.car" "$RESOURCES_DIR/Assets.car"
fi

cp "$NATIVE_UI_SRC" "$NATIVE_UI_DEST"
chmod +x "$NATIVE_UI_DEST"

printf 'APPL????' > "$UI_HELPER_APP_PATH/Contents/PkgInfo"
cat >"$UI_HELPER_APP_PATH/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>token-workshed-native-ui</string>
  <key>CFBundleIdentifier</key>
  <string>${APP_BUNDLE_ID}.ui</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>Token Workshed 0.3.0 UI</string>
  <key>CFBundleDisplayName</key>
  <string>Token Workshed 0.3.0 UI</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>${APP_VERSION}</string>
  <key>CFBundleVersion</key>
  <string>${APP_VERSION}</string>
  <key>LSUIElement</key>
  <true/>
</dict>
</plist>
PLIST

swiftc -swift-version 5 -target arm64-apple-macosx14.0 -O \
  -module-cache-path "$SWIFT_MODULE_CACHE_DIR" \
  -Xcc "-fmodules-cache-path=$CLANG_MODULE_CACHE_DIR" \
  "$BACKEND_RUNNER_SRC" -o "$MACOS_DIR/workshed-runner"
swiftc -swift-version 5 -parse-as-library -target arm64-apple-macosx14.0 -O \
  -module-cache-path "$SWIFT_MODULE_CACHE_DIR" \
  -Xcc "-fmodules-cache-path=$CLANG_MODULE_CACHE_DIR" \
  "$LAUNCHER_SRC" -o "$MACOS_DIR/workshed"
chmod +x "$MACOS_DIR/workshed"
printf 'APPL????' > "$APP_PATH/Contents/PkgInfo"

cat >"$APP_PATH/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>workshed</string>
  <key>CFBundleIdentifier</key>
  <string>${APP_BUNDLE_ID}</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>Token Workshed 0.3.0</string>
  <key>CFBundleDisplayName</key>
  <string>Token Workshed 0.3.0</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>${APP_VERSION}</string>
  <key>CFBundleVersion</key>
  <string>${APP_VERSION}</string>
  <key>TokenWorkshedBuildKind</key>
  <string>${APP_BUILD_KIND}</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleIconName</key>
  <string>AppIcon</string>
  <key>CFBundleURLTypes</key>
  <array>
    <dict>
      <key>CFBundleURLName</key>
      <string>Token Workshed 0.3.0 IDE launcher</string>
      <key>CFBundleURLSchemes</key>
      <array>
        <string>tokenworkshedworkshed030</string>
      </array>
    </dict>
  </array>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
  <key>NSHighResolutionCapable</key>
  <true/>
</dict>
</plist>
PLIST

if [[ "$APP_BUILD_KIND" == "isolated-test" ]]; then
  /usr/libexec/PlistBuddy -c "Add :LSEnvironment dict" "$APP_PATH/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Add :LSEnvironment:TOKEN_WORKSHED_INSTALL_ROOT string $ISOLATED_DATA_ROOT/support" "$APP_PATH/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Add :LSEnvironment:TOKEN_WORKSHED_AGENT_DATA_DIR string $ISOLATED_DATA_ROOT/agent" "$APP_PATH/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Add :LSEnvironment:TOKEN_WORKSHED_DESKTOP_STATE_PATH string $ISOLATED_DATA_ROOT/desktop-state.json" "$APP_PATH/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Add :LSEnvironment:TOKEN_WORKSHED_WORKSHED_ROOT string $ISOLATED_DATA_ROOT/workshed" "$APP_PATH/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Add :LSEnvironment:XDG_DATA_HOME string $ISOLATED_DATA_ROOT/xdg" "$APP_PATH/Contents/Info.plist"
fi

# The Swift launcher is linked with a temporary ad-hoc signature, while this
# script writes Info.plist and nested executables afterward. Seal the finished
# local bundle so Launch Services can verify its executable and metadata.
/usr/bin/codesign --force --deep --sign - "$APP_PATH"

echo "Built app bundle: $APP_PATH"
echo "Native UI binary: $NATIVE_UI_DEST"

if [[ "${TOKEN_WORKSHED_SKIP_IDE_COMPANION:-0}" == "1" ]]; then
  echo "Skipping IDE Companion bundle as requested."
else
  if [[ -e "$COMPANION_APP_PATH" ]]; then
    companion_backup_name="Token Workshed 0.3.0 IDE.app.$(date +%Y%m%d-%H%M%S).bak"
    mv "$COMPANION_APP_PATH" "$BACKUP_DIR/$companion_backup_name"
    echo "Moved existing companion bundle to: $BACKUP_DIR/$companion_backup_name"
  fi

mkdir -p "$COMPANION_MACOS_DIR" "$COMPANION_RESOURCES_DIR"
cp "$NATIVE_UI_SRC" "$COMPANION_MACOS_DIR/token-workshed-native-ui"
chmod +x "$COMPANION_MACOS_DIR/token-workshed-native-ui"

swiftc -swift-version 5 -target arm64-apple-macosx14.0 -O \
  -module-cache-path "$SWIFT_MODULE_CACHE_DIR" \
  -Xcc "-fmodules-cache-path=$CLANG_MODULE_CACHE_DIR" \
  "$COMPANION_LAUNCHER_SRC" -o "$COMPANION_MACOS_DIR/workshed-ide"
chmod +x "$COMPANION_MACOS_DIR/workshed-ide"
printf 'APPL????' > "$COMPANION_APP_PATH/Contents/PkgInfo"

cat >"$COMPANION_APP_PATH/Contents/Info.plist" <<COMPANION_PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>workshed-ide</string>
  <key>CFBundleIdentifier</key>
  <string>${COMPANION_BUNDLE_ID}</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>Token Workshed 0.3.0 IDE</string>
  <key>CFBundleDisplayName</key>
  <string>Token Workshed 0.3.0 IDE</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>${APP_VERSION}</string>
  <key>CFBundleVersion</key>
  <string>${APP_VERSION}</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
  <key>NSHighResolutionCapable</key>
  <true/>
</dict>
</plist>
COMPANION_PLIST

/usr/bin/codesign --force --deep --sign - "$COMPANION_APP_PATH"

echo "Built IDE Companion bundle: $COMPANION_APP_PATH"
fi
