#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
plugin=TotalSegmentatorIsiX
sdk="${ISIX_SDK_DIR:-$PWD/Dependencies/upstream/IsiXPluginTemplate/SDK}"
xcodebuild -project "Plugin/$plugin.xcodeproj" -scheme "$plugin" -destination "generic/platform=macOS" -derivedDataPath "$PWD/build/DerivedData" -configuration Release \
    ISIX_SDK_DIR="$sdk" SYMROOT="$PWD/build/plugin" OBJROOT="$PWD/build/plugin-intermediates" build
bundle="$PWD/build/plugin/Release/$plugin.isixplugin"
/usr/bin/python3 Dependencies/upstream/IsiXPluginTemplate/script/verify_bundle.py "$bundle" --archs arm64
echo "$bundle"
