#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077
binary="$PWD/build/rds-target/release/examples/isix_engine"
bundle="$PWD/build/plugin/Release/TotalSegmentatorIsiX.isixplugin"
support="$HOME/Library/Application Support/TotalSegmentator-IsiX"
codesign --verify --strict "$binary"
codesign --verify --strict "$bundle"
mkdir -p "$support/engine" "$support/models"
staging="$(mktemp "$support/engine/.isix_engine.XXXXXX")"
trap 'rm -f "$staging"' EXIT
install -m 700 "$binary" "$staging"
/usr/bin/python3 Dependencies/upstream/IsiXPluginTemplate/script/install.py install "$bundle"
mv -f "$staging" "$support/engine/isix_engine"
