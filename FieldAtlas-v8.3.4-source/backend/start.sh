#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
. .venv/bin/activate
exec uvicorn app.main:app --host "${FIELDATLAS_HOST:-0.0.0.0}" --port "${FIELDATLAS_PORT:-8000}" --proxy-headers
