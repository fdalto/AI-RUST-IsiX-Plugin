#!/bin/bash
set -euo pipefail
umask 077
[[ $# -ge 2 && $# -le 4 ]] || { echo "Uso: $0 DIRETORIO_TC_ANONIMIZADA gpu|cpu [ID_MODELO_TC] [full|head|abdomen|thorax|spine]" >&2; exit 2; }
support="$HOME/Library/Application Support/TotalSegmentator-IsiX"
binary="${ISIX_ENGINE:-$support/engine/isix_engine}"
models="${ISIX_MODELS:-$support/models}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
"$binary" manifest "$1" "$work/input.json"
/usr/bin/python3 - "$work/input.json" "${3:-total_fast}" "${4:-full}" <<'PYTHON'
import json
from pathlib import Path
import sys

path = Path(sys.argv[1])
manifest = json.loads(path.read_text())
manifest["model"] = sys.argv[2]
manifest["profile"] = sys.argv[3]
path.write_text(json.dumps(manifest))
PYTHON
/usr/bin/time "${ISIX_TIME_FLAG:--l}" "$binary" segment "$models" "$2" "$work/input.json" "$work"
test -s "$work/seg.dcm"
# Summarize metrics without printing source or derived UIDs.
/usr/bin/python3 - "$work/result.json" <<'PY'
import json
import sys
with open(sys.argv[1]) as result:
    data = json.load(result)
print({key: data[key] for key in ("model", "profile", "submodels", "backend", "loadSeconds", "inferenceSeconds", "exportSeconds")})
PY
