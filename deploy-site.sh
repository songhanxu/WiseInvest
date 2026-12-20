#!/usr/bin/env bash
# 更新已部署环境的域名首页，只重新创建 Nginx。
set -Eeuo pipefail
PROJECT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
cd "$PROJECT_DIR"
fail() { printf '错误：%s\n' "$*" >&2; exit 1; }
DOMAIN="${WISEINVEST_DOMAIN:-hanxusong.asia}"
SSL_DIR="${WISEINVEST_SSL_DIR:-/home/ubuntu/ssl}"
CERT_FILE="$SSL_DIR/hanxusong.asia_bundle.pem"
KEY_FILE="$SSL_DIR/hanxusong.asia.key"
export WISEINVEST_SSL_DIR="$SSL_DIR"
[[ -f personal-assistant-demo/index.html ]] || fail '找不到个人工具助手页面'
[[ -f backend/.env.production ]] || fail '找不到现有部署的 backend/.env.production'
[[ -f "$CERT_FILE" ]] || fail '找不到现有 SSL 证书'
[[ -f "$KEY_FILE" ]] || fail '找不到现有 SSL 私钥'
command -v curl >/dev/null || fail '需要 curl'
command -v docker >/dev/null || fail '需要 Docker'
DOCKER=(docker)
if ! docker info >/dev/null 2>&1; then
    command -v sudo >/dev/null || fail '无法访问 Docker'
    DOCKER=(sudo docker)
fi
"${DOCKER[@]}" info >/dev/null 2>&1 || fail '无法连接 Docker 服务'
LEGACY_COMPOSE=false
if "${DOCKER[@]}" compose version >/dev/null 2>&1; then
    COMPOSE=("${DOCKER[@]}" compose)
elif command -v docker-compose >/dev/null; then
    COMPOSE=(docker-compose)
    if [[ "${DOCKER[0]}" == sudo ]]; then COMPOSE=(sudo docker-compose); fi
    "${COMPOSE[@]}" version >/dev/null 2>&1 || fail 'docker-compose 不可用'
    LEGACY_COMPOSE=true
else
    fail '需要 Docker Compose 或 docker-compose'
fi
COMPOSE+=(-f "$PROJECT_DIR/docker-compose.yml" --project-directory "$PROJECT_DIR")
"${DOCKER[@]}" network inspect app_gateway >/dev/null 2>&1 || "${DOCKER[@]}" network create app_gateway >/dev/null
# 复用服务器已有镜像；本次只变更路由与静态目录挂载。
"${DOCKER[@]}" image inspect wiseinvest-nginx:local >/dev/null 2>&1 || fail '未找到已部署的 Nginx 镜像，请先运行 bash deploy-update.sh'
report_failure() {
    local status=$?
    trap - ERR
    printf '\n首页切换失败，Nginx 最近日志：\n' >&2
    "${COMPOSE[@]}" logs --tail=60 nginx >&2 || true
    exit "$status"
}
trap report_failure ERR
printf '[1/3] 检查新的 Nginx 配置与证书…\n'
"${COMPOSE[@]}" run --rm --no-deps nginx nginx -t
printf '[2/3] 更新域名首页…\n'
if [[ "$LEGACY_COMPOSE" == true ]]; then
    # 避开 Compose 1.29.2 的 ContainerConfig 问题，不删除任何数据卷。
    "${COMPOSE[@]}" rm -s -f nginx
    "${COMPOSE[@]}" up -d --no-deps nginx
else
    "${COMPOSE[@]}" up -d --no-deps --force-recreate nginx
fi
printf '[3/3] 验证 HTTPS 首页与 API 健康检查…\n'
site_html="$(curl -fsS --retry 5 --retry-connrefused --retry-delay 1 --noproxy '*' --resolve "$DOMAIN:443:127.0.0.1" --connect-timeout 3 --max-time 10 "https://$DOMAIN/")"
[[ "$site_html" == *'<title>个人工具助手 · Hanxu Song</title>'* ]] || fail '首页内容不正确'
for path in styles.css app.js favicon.svg health; do
    curl -fsS --noproxy '*' --resolve "$DOMAIN:443:127.0.0.1" --connect-timeout 3 --max-time 10 "https://$DOMAIN/$path" >/dev/null
done
printf '\n首页已切换为个人工具助手：https://%s/\n' "$DOMAIN"
