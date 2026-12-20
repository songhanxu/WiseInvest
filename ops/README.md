# 慧投（WiseInvest）部署、网关与备份指南

使用 Docker Compose v2。慧投（WiseInvest）与路书（Wayfinder）、学伴（StudyPal）在腾讯云同一台 Ubuntu 服务器上按 `/root/` 同级目录共存，统一以 `bash ops/deploy.sh` 作为幂等部署入口。

## 1. 三项目同机部署拓扑

| 项目 | 服务器目录 | 容器名 | 本机监听（不裸露公网） | 共享网络 | 公网 HTTPS 入口（由 `wiseinvest-nginx` 反代） |
|------|-----------|--------|------------------------|---------|----------------------------------------------|
| **WiseInvest（慧投）** | `/root/WiseInvest` | `wiseinvest-api`<br>`wiseinvest-db`<br>`wiseinvest-redis`<br>`wiseinvest-nginx` | `127.0.0.1:8080`<br>`127.0.0.1:5432`<br>`127.0.0.1:6379`<br>公网 `80` / `443` | `default` + `app_gateway`（Nginx） | `https://hanxusong.asia/api/v1/`<br>`https://hanxusong.asia/health` |
| **Wayfinder（路书）** | `/root/Wayfinder` | `wayfinder-api` | `127.0.0.1:8787` | `app_gateway` | `https://hanxusong.asia/wayfinder/`（备案通过后亦可经 `ops/gateway.sh` 接入 `lushu.space`） |
| **StudyPal（学伴）** | `/root/StudyPal` | `studypal-api` | `127.0.0.1:8788` | `app_gateway` | `https://hanxusong.asia/studypal/` |

- **共享网关网络 `app_gateway`**：三个项目的 `ops/deploy.sh` 均会自动执行 `docker network inspect app_gateway || docker network create app_gateway`，先后启动顺序不限。
- **动态 DNS 解析**：`nginx/conf.d/wiseinvest-site.conf` 内置 Docker DNS `resolver 127.0.0.11 valid=30s ipv6=off;`，即使 `wayfinder-api` 或 `studypal-api` 尚未启动或临时重启，`wiseinvest-nginx` 也能正常启动并自动恢复转发。

## 2. 首次部署

在服务器克隆仓库并准备生产环境变量与 HTTPS 证书（默认读取 `/home/ubuntu/ssl/hanxusong.asia_bundle.pem` 与 `hanxusong.asia.key`，可通过 `WISEINVEST_SSL_DIR` 自定义目录）：

```bash
git clone https://github.com/songhanxu/WiseInvest.git /root/WiseInvest
cd /root/WiseInvest
test -f backend/.env.production || install -m 600 backend/.env.example backend/.env.production
nano backend/.env.production
bash ops/deploy.sh
docker compose ps
curl -fsS http://127.0.0.1:8080/health
curl -fsS https://hanxusong.asia/health
```

`backend/.env.production` 关键检查项：
- `SERVER_MODE=release`、`ALLOW_MOCK_AUTH=false`（脚本会自动拦截 `ALLOW_MOCK_AUTH=true`）；
- `JWT_SECRET`：若仍为模板占位值，脚本会自动调用 `openssl rand -hex 32` 生成 64 位随机十六进制密钥并以 `600` 权限写回；
- `DB_PASSWORD`、LLM 接口密钥（`OPENAI_API_KEY` / `OPENAI_BASE_URL` / `OPENAI_MODEL`）、`SEC_USER_AGENT`（项目名 + 联系邮箱），以及按需配置的微信/短信/SMTP 凭证。

## 3. 日常更新（三项目统一命令）

三个项目日常拉取最新 `main` 分支后，均使用完全一致的更新方式：

```bash
# 更新慧投（自动在线备份 PostgreSQL → 构建镜像 → 滚动更新 backend 与共享 nginx → 校验同机反代）
cd /root/WiseInvest && git pull && bash ops/deploy.sh

# 更新路书
cd /root/Wayfinder  && git pull && bash ops/deploy.sh

# 更新学伴
cd /root/StudyPal   && git pull && bash ops/deploy.sh
```

若仅修改了 `hanxusong.asia` 静态首页或 Nginx 路由配置、无需重新编译 Go 后端：

```bash
cd /root/WiseInvest && bash ops/deploy.sh --site-only
```

> 兼容说明：仓库根目录原有的 `deploy.sh`、`deploy-update.sh`、`deploy-site.sh` 与 `scripts/backup-db.sh` 均已同步接入 `app_gateway` 并保留向后兼容。若服务器已通过 `/root/Wayfinder/ops/gateway.sh apply` 挂载 `lushu.space` 独立域名配置，重建 `wiseinvest-nginx` 后脚本会自动提示按需重新执行 `cd /root/Wayfinder && bash ops/gateway.sh apply`。

## 4. 域名首页与备案模式说明

- **备案过渡期（默认 `WISEINVEST_SITE_MODE=demo`）**：`https://hanxusong.asia/` 展示静态「个人工具助手」（`personal-assistant-demo/`），同时 `/api/v1/`、`/wayfinder/`、`/studypal/` 正常对 iOS 客户端与小程序提供 HTTPS 服务。
- **备案完成后切换 Web 端**：将 `nginx/conf.d/wiseinvest-site.conf` 的 `root` 切换至前端构建产物目录 `/usr/share/nginx/html`（`try_files $uri $uri/ /index.html;`），并以 `WISEINVEST_SITE_MODE=app bash ops/deploy.sh` 部署即可。

## 5. 数据库备份与恢复

1. **部署前自动备份**：每次运行 `bash ops/deploy.sh` 时，若检测到 `wiseinvest-db` 正在运行，会先调用 `ops/backup.sh` 在 `backups/postgres/` 生成 `.sql.gz` 在线快照并校验 `gzip -t`。
2. **每日定时备份**：在服务器 `root` 的 `crontab` 中添加以下任务（`03:10` 执行，与路书 `03:20` 备份错峰 10 分钟，默认保留最近 30 天）：

```cron
10 3 * * * cd /root/WiseInvest && bash ops/backup.sh >> /var/log/wiseinvest-backup.log 2>&1
```

3. **手动备份与恢复校验**：

```bash
cd /root/WiseInvest
bash ops/backup.sh
ls -lh backups/postgres/

# 恢复前先停止 backend 写入并再做一次当前库快照，随后导入目标备份：
docker compose stop backend
gunzip -c backups/postgres/wiseinvest_YYYYMMDD_HHMMSS.sql.gz | docker exec -i wiseinvest-db psql -U wiseinvest -d wiseinvest
docker compose start backend
curl -fsS http://127.0.0.1:8080/health
```
