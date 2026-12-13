#!/bin/bash
set -euo pipefail
umask 077
support="$HOME/Library/Application Support/TotalSegmentator-IsiX"
binary="${ISIX_ENGINE:-$support/engine/isix_engine}"
models="${ISIX_MODELS:-$support/models}"
model="${1:-total_fast}"
if [[ "$model" == --list ]]; then
    exec "$binary" catalog "$models"
fi
directories=()
minimum_kib=0
case "$model" in
    total_fast) directories=(totalsegmentator/total_3mm); minimum_kib=1048576 ;;
    total) directories=(totalsegmentator/total_part{1_organs,2_vertebrae,3_cardiac,4_muscles,5_ribs}); minimum_kib=3145728 ;;
esac
mkdir -p "$models"
free_kib="$(df -Pk "$models" | awk 'END {print $4}')"
[[ "$free_kib" -ge "$minimum_kib" ]] || { echo "Espaço insuficiente para provisionar $model." >&2; exit 1; }
"$binary" provision "$models" "$model"
"$binary" status "$models" "$model"
# Measures the GPU kernels now rather than in the first segmentation.
"$binary" warmup "$models" gpu "$model" || echo "Ajuste da GPU não concluído; a primeira segmentação fará as medições." >&2
# The same for the half-precision kernels; the engine skips models without them.
"$binary" warmup "$models" gpu-half "$model" || echo "Ajuste de meia precisão não concluído." >&2
if [[ "$minimum_kib" -gt 0 ]]; then
    (
        cd "$models"
        find "${directories[@]}" -type f ! -name '*.tmp' -print0 | LC_ALL=C sort -z | xargs -0 shasum -a 256 > "$model.sha256"
        shasum -a 256 --check --status "$model.sha256"
    )
fi
