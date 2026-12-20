#!/usr/bin/env bash
# ============================================================================
# WiseInvest（慧投）统一幂等部署脚本（与 /root/Wayfinder、/root/StudyPal 对齐）
#
# 用法：
#   cd /root/WiseInvest && bash ops/deploy.sh
#   cd /root/WiseInvest && bash ops/deploy.sh --site-only   # 仅更新 Nginx 静态首页与反代配置
# ============================================================================
set -Eeuo pipefail

PROJECT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$PROJECT_DIR"

fail() { printf '错误：%s\n' "$*" >&2; exit 1; }

if [[ "${1:-}" == "--site-only" ]]; then
    shift
    exec bash "$PROJECT_DIR/deploy-site.sh" "$@"
fi
[[ $# -eq 0 ]] || fail "未知参数：$*（仅支持无参数或 --site-only）"

DOMAIN="${WISEINVEST_DOMAIN:-hanxusong.asia}"
SSL_DIR="${WISEINVEST_SSL_DIR:-/home/ubuntu/ssl}"
CERT_FILE="$SSL_DIR/hanxusong.asia_bundle.pem"
KEY_FILE="$SSL_DIR/hanxusong.asia.key"
SITE_MODE="${WISEINVEST_SITE_MODE:-demo}"
TIMEOUT="${DEPLOY_HEALTH_TIMEOUT:-120}"

[[ -f docker-compose.yml ]] || fail '找不到 docker-compose.yml'
[[ -f backend/.env.production ]] || fail '请先根据 backend/.env.example 准备 backend/.env.production（install -m 600 backend/.env.example backend/.env.production）'
[[ -f "$CERT_FILE" ]] || fail "找不到 SSL 证书：$CERT_FILE"
[[ -f "$KEY_FILE" ]] || fail "找不到 SSL 私钥：$KEY_FILE"
[[ "$TIMEOUT" =~ ^[1-9][0-9]*$ ]] || fail 'DEPLOY_HEALTH_TIMEOUT 必须是正整数（秒）'

command -v curl >/dev/null || fail '需要安装 curl'
command -v docker >/dev/null || fail '需要先安装并启动 Docker'

# 校验生产环境变量安全性（绝不输出任何密钥内容）
if grep -Eq '^ALLOW_MOCK_AUTH=(true|1|yes)$' backend/.env.production; then
    fail '生产环境严禁开启 ALLOW_MOCK_AUTH=true，请修改 backend/.env.production'
fi
if grep -Eq '^JWT_SECRET=(change-me-in-production|CHANGE_ME_TO_A_RANDOM_32_CHAR_STRING)?$' backend/.env.production; then
    command -v openssl >/dev/null || fail 'backend/.env.production 中 JWT_SECRET 仍为占位值，请替换为至少 32 位随机字符串'
    printf '检测到 JWT_SECRET 为模板占位值，正在自动生成随机密钥…\n'
    NEW_JWT="$(openssl rand -hex 32)"
    TMP_ENV="$(mktemp)"
    chmod 600 "$TMP_ENV"
    awk -v jwt="$NEW_JWT" '
        /^JWT_SECRET=/ { print "JWT_SECRET=" jwt; next }
        { print }
    ' backend/.env.production > "$TMP_ENV"
    mv "$TMP_ENV" backend/.env.production
    chmod 600 backend/.env.production
fi

DOCKER=(docker)
APT_GET=(apt-get)
if ! docker info >/dev/null 2>&1; then
    command -v sudo >/dev/null || fail '无法访问 Docker，请检查权限及服务状态'
    DOCKER=(sudo docker)
    APT_GET=(sudo apt-get)
fi
"${DOCKER[@]}" info >/dev/null 2>&1 || fail '无法连接 Docker 服务'

# 与 Wayfinder / StudyPal 对齐：优先使用 Docker Compose V2，缺失时自动安装插件
LEGACY_COMPOSE=false
if "${DOCKER[@]}" compose version >/dev/null 2>&1; then
    COMPOSE=("${DOCKER[@]}" compose)
else
    if command -v apt-get >/dev/null 2>&1 && [[ "${WISEINVEST_SKIP_COMPOSE_INSTALL:-0}" != "1" ]]; then
        printf '未检测到 docker compose 插件，正在自动安装 docker-compose-plugin…\n'
        "${APT_GET[@]}" update && "${APT_GET[@]}" install -y docker-compose-plugin || true
    fi
    if "${DOCKER[@]}" compose version >/dev/null 2>&1; then
        COMPOSE=("${DOCKER[@]}" compose)
    elif command -v docker-compose >/dev/null 2>&1; then
        COMPOSE=(docker-compose)
        if [[ "${DOCKER[0]}" == "sudo" ]]; then COMPOSE=(sudo docker-compose); fi
        "${COMPOSE[@]}" version >/dev/null 2>&1 || fail 'Docker Compose 不可用'
        LEGACY_COMPOSE=true
    else
        fail '请先安装 Docker Compose v2 插件（docker-compose-plugin）'
    fi
fi

export WISEINVEST_SSL_DIR="$SSL_DIR"
COMPOSE+=(-f "$PROJECT_DIR/docker-compose.yml" --project-directory "$PROJECT_DIR")

# 确保三项目共享网关网络 app_gateway 存在（连接 wayfinder-api:8787 与 studypal-api:8788）
"${DOCKER[@]}" network inspect app_gateway >/dev/null 2>&1 || "${DOCKER[@]}" network create app_gateway >/dev/null

if [[ "$LEGACY_COMPOSE" == false ]]; then
    "${COMPOSE[@]}" config --quiet
fi

# 记录重建前是否挂载了 Wayfinder 的 lushu.space 独立域名覆盖配置
HAD_WAYFINDER_OVERRIDE=false
if "${DOCKER[@]}" inspect --format '{{range .Mounts}}{{.Destination}}{{"\n"}}{{end}}' wiseinvest-nginx 2>/dev/null | grep -qx '/etc/nginx/lushu-site.inc'; then
    HAD_WAYFINDER_OVERRIDE=true
fi

# 与 Wayfinder 对齐：发现运行中的数据库时，先执行在线快照备份再更新容器
if [[ "${SKIP_PRE_DEPLOY_BACKUP:-0}" != "1" ]]; then
    DB_RUNNING="$("${DOCKER[@]}" inspect --format '{{.State.Running}}' wiseinvest-db 2>/dev/null || true)"
    if [[ "$DB_RUNNING" == "true" ]]; then
        printf '[1/6] 在线备份现有 PostgreSQL 数据库…\n'
        bash "$PROJECT_DIR/ops/backup.sh"
    else
        printf '[1/6] 未检测到运行中的 wiseinvest-db，跳过部署前备份（首次部署）…\n'
    fi
else
    printf '[1/6] 已通过 SKIP_PRE_DEPLOY_BACKUP=1 跳过部署前备份…\n'
fi

report_failure() {
    local status=$?
    trap - ERR
    printf '\n部署失败，后端与共享网关最近日志：\n' >&2
    "${COMPOSE[@]}" logs --tail=80 backend nginx >&2 || true
    exit "$status"
}
trap report_failure ERR

wait_for_health() {
    local url=$1 deadline=$((SECONDS + TIMEOUT))
    while (( SECONDS < deadline )); do
        if curl -fsS --noproxy '*' --connect-timeout 2 --max-time 3 "$url" >/dev/null 2>&1; then
            return 0
        fi
        sleep 2
    done
    printf '健康检查超时：%s\n' "$url" >&2
    return 1
}

wait_for_https() {
    local path="${1:-/health}" deadline=$((SECONDS + TIMEOUT))
    while (( SECONDS < deadline )); do
        if curl -fsS --noproxy '*' --resolve "$DOMAIN:443:127.0.0.1" --connect-timeout 2 --max-time 3 "https://$DOMAIN$path" >/dev/null 2>&1; then
            return 0
        fi
        sleep 2
    done
    printf 'HTTPS 健康检查超时：https://%s%s\n' "$DOMAIN" "$path" >&2
    return 1
}

printf '[2/6] 构建后端与网关镜像…\n'
"${COMPOSE[@]}" build backend
"${COMPOSE[@]}" build nginx

printf '[3/6] 确保 PostgreSQL 与 Redis 基础服务运行…\n'
if [[ "$LEGACY_COMPOSE" == true ]]; then
    "${COMPOSE[@]}" up -d --no-recreate postgres redis
else
    "${COMPOSE[@]}" up -d postgres redis
fi

printf '[4/6] 更新慧投后端容器并等待本机健康检查（127.0.0.1:8080/health）…\n'
if [[ "$LEGACY_COMPOSE" == true ]]; then
    "${COMPOSE[@]}" rm -s -f backend
fi
"${COMPOSE[@]}" up -d --no-deps --force-recreate backend
wait_for_health http://127.0.0.1:8080/health

printf '[5/6] 校验 Nginx 配置并更新共享网关（接入 app_gateway）…\n'
"${COMPOSE[@]}" run --rm --no-deps nginx nginx -t
if [[ "$LEGACY_COMPOSE" == true ]]; then
    "${COMPOSE[@]}" rm -s -f nginx
    "${COMPOSE[@]}" up -d --no-deps nginx
else
    "${COMPOSE[@]}" up -d --no-deps --force-recreate nginx
fi

printf '[6/6] 验证公网 HTTPS 入口与同机服务连通性…\n'
wait_for_health http://127.0.0.1/health
wait_for_https /health

if [[ "$SITE_MODE" == "demo" ]]; then
    site_html="$(curl -fsS --noproxy '*' --resolve "$DOMAIN:443:127.0.0.1" --connect-timeout 2 --max-time 10 "https://$DOMAIN/")"
    [[ "$site_html" == *'<title>个人工具助手 · Hanxu Song</title>'* ]] || fail "HTTPS 首页未返回个人工具助手：https://$DOMAIN/"
fi

# 若同机 Wayfinder / StudyPal 正在运行，顺带验证 app_gateway 反代链路未被中断
if curl -fsS --noproxy '*' --connect-timeout 1 --max-time 2 http://127.0.0.1:8787/health >/dev/null 2>&1; then
    wait_for_https /wayfinder/health
    printf '✓ 已验证同机 Wayfinder 反代连通（https://%s/wayfinder/health）\n' "$DOMAIN"
fi
if curl -fsS --noproxy '*' --connect-timeout 1 --max-time 2 http://127.0.0.1:8788/health >/dev/null 2>&1; then
    wait_for_https /studypal/health
    printf '✓ 已验证同机 StudyPal 反代连通（https://%s/studypal/health）\n' "$DOMAIN"
fi

"${COMPOSE[@]}" ps
printf '\n慧投部署成功：本机 API http://127.0.0.1:8080/health，公网网关 https://%s/api/v1/\n' "$DOMAIN"

if [[ "$HAD_WAYFINDER_OVERRIDE" == true ]]; then
    printf '提示：检测到重建前曾启用 Wayfinder 独立域名覆盖（lushu.space），请按需执行：cd /root/Wayfinder && bash ops/gateway.sh apply\n'
fi
