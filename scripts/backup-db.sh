#!/usr/bin/env bash
# 兼容入口：转发至统一运维目录 ops/backup.sh
set -Eeuo pipefail
PROJECT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
exec bash "$PROJECT_DIR/ops/backup.sh" "$@"
