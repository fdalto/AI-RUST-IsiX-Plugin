#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ "$(uname -m)" == arm64 && "$(uname -s)" == Darwin ]] || { echo "Requer macOS ARM64." >&2; exit 1; }
source="$PWD/Dependencies/upstream/rust-dicom-station"
# RDS f99236cc15ff6783cb4f8a703be6b63901306d80.
lock_hash="$(shasum -a 256 "$source/Cargo.lock" | awk '{print $1}')"
[[ "$lock_hash" == 909e539bef67eaf539d30c2c1ac35fbd63c7029e36717731f674296b6ed0f754 ]] || {
    echo "Cargo.lock diverge da versão RDS fixada." >&2
    exit 1
}
case "${1:-build}" in
    build|test) ;;
    *) echo "Uso: $0 [build|test]" >&2; exit 2 ;;
esac
stage="$PWD/build/rds-source"
mkdir -p "$stage"
# --delete: the files the patches create must not survive into the next build.
rsync -ac --delete --exclude=.git --exclude=target --exclude=data-test "$source/" "$stage/"
# Applied in this order; each patch carries its own Cargo.lock entries.
for adaptation in label-map slice-spacing dicom-rust-codecs metal-convolutions autotune-cache; do
    patch -d "$stage" -p1 --quiet < "Engine/rds-$adaptation.patch"
done
cp Engine/isix_engine.rs "$stage/examples/isix_engine.rs"
export CARGO_TARGET_DIR="$PWD/build/rds-target"
cargo "${1:-build}" --manifest-path "$stage/Cargo.toml" --locked --release --example isix_engine
[[ "${1:-build}" != test ]] || exit 0
binary="$CARGO_TARGET_DIR/release/examples/isix_engine"
codesign --force --sign "${ENGINE_SIGN_IDENTITY:--}" "$binary"
codesign --verify --strict "$binary"
echo "$binary"
