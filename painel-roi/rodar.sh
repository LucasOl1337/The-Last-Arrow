#!/usr/bin/env bash
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$DIR"

if [[ -f ".env" ]]; then
  set -a
  # shellcheck disable=SC1091
  source ".env"
  set +a
fi

HOST="${PAINEL_HOST:-127.0.0.1}"
PORTA="${PAINEL_PORTA:-8843}"

exec python3 "$DIR/app.py" --host "$HOST" --porta "$PORTA" "$@"
