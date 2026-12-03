# 个人工具助手演示站

这是一个独立静态演示项目，提供待办清单、专注计时、随手记和浅色／深色切换。页面不调用慧投 API；清单和便签只存于访问者当前浏览器的 `localStorage`。`hanxusong.asia` 的 HTTPS 首页当前展示此演示站。

## 本地预览

```bash
cd personal-assistant-demo
python3 -m http.server 8765
```

访问 `http://127.0.0.1:8765/`。无需安装前端依赖。

## 腾讯云更新

在仓库根目录执行：

```bash
git pull --ff-only origin feat/tri-platform-alignment-login
bash deploy-site.sh
```

该脚本只更新 Nginx。页面目录以只读方式挂载，原有 `/api/` 与 `/health` 路由继续转发后端。域名解析和证书沿用现有配置。脚本会检查首页标识、样式、脚本、图标和后端健康状态。
