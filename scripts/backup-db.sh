#!/usr/bin/env bash
# ============================================================================
# WiseInvest PostgreSQL 在线自动备份与保留期清理脚本
#
# 用法：
#   bash scripts/backup-db.sh
#
# 服务器定时任务配置（每日凌晨 03:20 自动备份并保留最近 14 天）：
#   (crontab -l 2>/dev/null; echo "20 3 * * * /root/WiseInvest/scripts/backup-db.sh >> /var/log/wiseinvest-backup.log 2>&1") | crontab -
# ============================================================================
set -Eeuo pipefail

PROJECT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
BACKUP_DIR="${WISEINVEST_BACKUP_DIR:-$PROJECT_DIR/backups/postgres}"
RETENTION_DAYS="${WISEINVEST_BACKUP_RETENTION_DAYS:-14}"
CONTAINER_NAME="${WISEINVEST_DB_CONTAINER:-wiseinvest-db}"
DB_USER="${DB_USER:-wiseinvest}"
DB_NAME="${DB_NAME:-wiseinvest}"

[[ "$RETENTION_DAYS" =~ ^[1-9][0-9]*$ ]] || { printf '错误：RETENTION_DAYS 必须是正整数\n' >&2; exit 1; }

DOCKER=(docker)
if ! docker info >/dev/null 2>&1; then
    command -v sudo >/dev/null || { printf '错误：无法连接 Docker 服务\n' >&2; exit 1; }
    DOCKER=(sudo docker)
fi

mkdir -p "$BACKUP_DIR"
chmod 700 "$BACKUP_DIR"

TIMESTAMP="$(date '+%Y%m%d_%H%M%S')"
TMP_FILE="$BACKUP_DIR/${DB_NAME}_${TIMESTAMP}.sql.gz.tmp"
FINAL_FILE="$BACKUP_DIR/${DB_NAME}_${TIMESTAMP}.sql.gz"

cleanup_tmp() {
    rm -f "$TMP_FILE"
}
trap cleanup_tmp ERR INT TERM

printf '[%s] 开始备份 PostgreSQL 数据库 %s（容器 %s）…\n' "$(date -Iseconds)" "$DB_NAME" "$CONTAINER_NAME"
"${DOCKER[@]}" exec "$CONTAINER_NAME" pg_dump -U "$DB_USER" -d "$DB_NAME" --no-owner --no-acl | gzip -9 > "$TMP_FILE"

gzip -t "$TMP_FILE"
[[ -s "$TMP_FILE" ]] || { printf '错误：备份文件为空\n' >&2; exit 1; }

mv "$TMP_FILE" "$FINAL_FILE"
chmod 600 "$FINAL_FILE"

# 清理超过保留期的历史备份
find "$BACKUP_DIR" -maxdepth 1 -type f -name "${DB_NAME}_*.sql.gz" -mtime +"$RETENTION_DAYS" -delete

SIZE="$(du -h "$FINAL_FILE" | awk '{print $1}')"
printf '[%s] 备份完成：%s（%s），已清理 %s 天前的旧备份。\n' "$(date -Iseconds)" "$FINAL_FILE" "$SIZE" "$RETENTION_DAYS"
