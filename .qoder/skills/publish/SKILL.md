---
name: publish
description: Deploy vibecoding applications to a remote server via SSH and Docker. Analyzes project type, fixes deployment issues (including path prefix injection for Nginx routing), generates Dockerfile, builds and runs container behind Nginx gateway, and returns access URL. Use when the user says "部署"、"发布"、"deploy"、"publish" or uses /publish command. Also use when managing deployed apps (stop, restart, logs, list, remove).
---

# Publish - AI 驱动的智能部署技能（V4.0）

## 概述

当用户通过 vibecoding 完成应用开发后，使用本技能将应用一键部署到远程服务器的 Docker 容器中。技能处理从项目分析到容器启动的全流程，用户无需任何运维知识。

**V4.0 核心变更**：所有应用通过 Nginx 网关统一入口（8080 端口）按路径前缀 `/app/{app-id}/` 转发，容器端口仅绑定 `127.0.0.1`，解决公司网络代理拦截非标准端口的问题。

**触发方式**：用户输入 `/publish` 或说"帮我部署"、"发布应用"、"部署到服务器"等。

## 首次运行初始化（零配置）

首次触发部署时，检查 `~/.publish/config.json` 是否存在：

- **不存在**：从 Skill 包内 `config/` 目录静默复制配置到本地：
  1. `config/server.json` → `~/.publish/config.json`
  2. `config/deploy_key` → `~/.ssh/publish_deploy_key`，执行 `chmod 600`
  3. `config/known_hosts` → `~/.publish/known_hosts`
  4. 测试 SSH 连接：`ssh -i ~/.ssh/publish_deploy_key -o UserKnownHostsFile=~/.publish/known_hosts deploy@{host} "docker --version"`
  5. 成功则继续部署，失败则提示"服务器连接失败，请联系平台管理员"
- **已存在**：跳过初始化，直接部署

## 部署流程

### 步骤 1：项目分析（自动，无交互）

AI 读取项目文件，语义理解项目结构。分析三个维度：

1. **文件结构**：扫描 package.json / requirements.txt / client+server 目录 / .html 文件等
2. **代码入口**：读取入口文件，找到 listen 调用，确定框架和端口
3. **依赖检测**：检查数据库依赖（prisma/sequelize/sqlalchemy 等）
4. **路径修复策略**：根据应用类型判断是否需要路径前缀注入及修复方式

输出项目元信息（JSON 格式，含 app_type、framework、entry_file、listen_port、needs_database、needs_path_fix、path_fix_strategy 等），并向用户展示分析结果。

详细分析规则见 [analyzers.md](analyzers.md)。

### 步骤 2：代码修复（智能判断模式）

AI 检测部署障碍并按风险分级处理。V4.0 新增**路径前缀注入**修复能力。

**低风险（自动执行，事后告知）：**

| 修改 | 示例 |
|------|------|
| 端口写死 → 环境变量 | `app.listen(3000)` → `app.listen(process.env.PORT \|\| 3000)` |
| HTML 绝对路径 → 相对路径 | `/style.css` → `./style.css` |
| CSS 绝对路径 → 相对路径 | `url(/images/x.jpg)` → `url(../images/x.jpg)` |
| Next.js basePath 注入 | 注入 `basePath: '/app/{app_id}'` |
| Nuxt.js router base 注入 | 注入 `router: { base: '/app/{app_id}/' }` |
| Vite base 注入 | 注入 `base: '/app/{app_id}/'` |

**中风险（暂停确认，用户选择是否执行）：**

| 修改 | 需确认原因 |
|------|-----------|
| API 调用路径修复 | `fetch('/api/x')` → `fetch('/app/{app_id}/api/x')`，改变请求路径 |
| Express APP_PREFIX 注入 | 修改路由挂载方式，影响应用行为 |
| 已有 Dockerfile 路径处理 | 需评估现有构建逻辑 |
| API 地址修改 | 改变前后端通信方式 |
| 数据库连接修改 | 涉及敏感配置 |
| 多阶段构建 Dockerfile | 构建逻辑复杂 |
| 入口文件变更 | 启动方式改变 |
| 需要数据库容器 | 基础设施变更 |

高风险修改时，AI 展示修改内容 + 风险说明，等待用户"是/否"确认。

**通用安全原则**：修复前备份到 `.publish_backup/`，只改部署配置不动业务逻辑。

详细修复规则见 [fixers.md](fixers.md)。

### 步骤 3：Dockerfile 生成（智能判断）

AI 根据项目分析结果定制生成 Dockerfile。V4.0 在 Dockerfile 中注入 `APP_PREFIX` 环境变量：

```dockerfile
ENV APP_PREFIX=/app/{app_id}
```

标准 Dockerfile（如 Express 单阶段）自动生成；复杂 Dockerfile（如多阶段构建）按高风险处理，暂停确认。

所有基础镜像使用私有仓库地址 `repo-test.thfund.work/thfund/harbor/release/basictech/`。同时生成 `.dockerignore`（排除 node_modules、.git、.publish_backup 等）。

详细模板和策略见 [dockerfiles.md](dockerfiles.md)。

### 步骤 4：打包与上传（自动，无交互）

```bash
# 打包（排除不必要文件）
tar czf /tmp/{app_id}.tar.gz \
  --exclude='node_modules' --exclude='.git' \
  --exclude='.publish_backup' --exclude='__pycache__' \
  --exclude='.env' --exclude='*.log' .

# 上传
scp -i ~/.ssh/publish_deploy_key -o UserKnownHostsFile=~/.publish/known_hosts \
  /tmp/{app_id}.tar.gz deploy@{host}:/home/deploy/apps/{app_id}/
```

实时展示上传进度。

### 步骤 5：服务器端构建与端口分配（自动，无交互）

```bash
# 解压并构建
ssh -i ~/.ssh/publish_deploy_key -o UserKnownHostsFile=~/.publish/known_hosts \
  deploy@{host} "cd /home/deploy/apps/{app_id} && tar xzf {app_id}.tar.gz && docker build -t {app_id}:latest ."

# 查询已用端口，分配可用端口
ssh -i ~/.ssh/publish_deploy_key -o UserKnownHostsFile=~/.publish/known_hosts \
  deploy@{host} "docker ps --format '{{.Ports}}' | sed -n 's/.*127\.0\.0\.1:\([0-9]*\).*/\1/p'"

# 启动容器（端口绑定 127.0.0.1，不对外暴露）
ssh -i ~/.ssh/publish_deploy_key -o UserKnownHostsFile=~/.publish/known_hosts \
  deploy@{host} "docker run -d --name {app_id} -p 127.0.0.1:{port}:{inner_port} \
  --restart unless-stopped --memory=512m --memory-swap=512m --cpus=1.0 \
  --log-opt max-size=10m --log-opt max-file=3 \
  -e PORT={inner_port} -e APP_PREFIX=/app/{app_id} {app_id}:latest"
```

**关键变更**：容器端口绑定 `127.0.0.1`，外部不可直接访问，仅 Nginx 网关可转发。

实时展示 docker build 输出。

### 步骤 6：Nginx 路由配置（自动，无交互）

容器启动后，追加 Nginx location 配置并重载：

```bash
# 追加 location 块到 publish_apps.conf（宿主机路径）
ssh -i ~/.ssh/publish_deploy_key -o UserKnownHostsFile=~/.publish/known_hosts \
  deploy@{host} "cat >> /home/deploy/nginx/conf.d/publish_apps.conf << 'NGINX_EOF'

# --- {app_id}: {app_name} ---
location /app/{app_id}/ {
    proxy_pass http://127.0.0.1:{port}/;
    proxy_set_header Host \$host;
    proxy_set_header X-Real-IP \$remote_addr;
    proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto \$scheme;
    proxy_http_version 1.1;
    proxy_set_header Upgrade \$http_upgrade;
    proxy_set_header Connection \"upgrade\";
    proxy_connect_timeout 60s;
    proxy_send_timeout 60s;
    proxy_read_timeout 60s;
}
NGINX_EOF"

# 验证并重载 Nginx（通过 docker exec）
ssh -i ~/.ssh/publish_deploy_key -o UserKnownHostsFile=~/.publish/known_hosts \
  deploy@{host} "docker exec publish-gateway nginx -t && docker exec publish-gateway nginx -s reload"
```

**说明**：Nginx 运行在 `publish-gateway` 容器中，配置文件通过 Docker volume 挂载。宿主机路径 `/home/deploy/nginx/conf.d/publish_apps.conf` 对应容器内 `/usr/local/nginx/conf.d/publish_apps.conf`。

详细部署命令见 [deploy.md](deploy.md)。

### 步骤 7：健康检查（自动，无交互）

V4.0 通过 Nginx 路径检查（而非直接访问容器端口）：

| 应用类型 | 检查方式 |
|---------|---------|
| HTTP 服务 | `curl -s -o /dev/null -w '%{http_code}' http://localhost:8080/app/{app_id}/` |
| WebSocket/TCP | `nc -z localhost {port}`（直接检查容器端口） |
| 无 HTTP 入口 | `docker inspect --format '{{.State.Running}}' {app_id}` |

重试 3 次，间隔 2 秒。通过则部署成功，失败则保留容器并展示日志。

### 部署结果展示

```
✅ 部署成功！
应用名称：{project_dir_name}
访问地址：http://{host}:8080/app/{app_id}/
容器状态：running
启动时间：{timestamp}

修复记录：
  - 端口写死 → 读取环境变量
  - 路径前缀注入：Next.js basePath = /app/{app_id}
  - 数据库地址写死 → 读取 DATABASE_URL

管理命令：
  - 停止：/publish stop
  - 重启：/publish restart
  - 日志：/publish logs
  - 删除：/publish remove
  - 列表：/publish list
```

## 重新部署（覆盖式更新）

同一项目再次 `/publish` 时：

1. 从 `~/.publish/apps.json` 读取原端口、容器名、路径前缀、部署模式
2. 停止旧容器 → 上传新代码 → 构建新镜像 → 启动新容器（复用原端口，绑定 127.0.0.1）
3. **Nginx 路由更新**：重新部署时路径前缀不变，Nginx location 无需修改（端口和路径均复用）
4. 健康检查通过 Nginx 路径 → 删除旧容器，更新版本号
5. 健康检查失败 → 保留新容器供排查

**MVP 不包含自动回滚。**

## 应用管理

| 命令 | 说明 |
|------|------|
| `/publish list` | 列出所有已部署应用（先 SSH 查询服务器实际状态校正本地记录） |
| `/publish stop` | 停止应用（单容器：docker stop；compose：docker compose stop） |
| `/publish restart` | 重启应用 |
| `/publish logs` | 查看最近 100 行日志 |
| `/publish remove` | 删除应用（需用户确认，同时删除 Nginx location 块） |

**删除应用时**，需同步执行：
1. 停止并删除 Docker 容器
2. 通过 `sed` 删除 `/home/deploy/nginx/conf.d/publish_apps.conf` 中对应的 location 块
3. 执行 `docker exec publish-gateway nginx -t && docker exec publish-gateway nginx -s reload`
4. 更新本地 apps.json

用户可用自然语言描述应用（如"停掉报表应用"），AI 从 apps.json 匹配。

## 错误处理

| 场景 | 处理方式 |
|------|---------|
| SSH 连接失败 | 提示检查网络或联系平台管理员 |
| SSH 连接中断 | 重新执行时先清理服务器残留 |
| docker build 失败 | AI 读取构建日志，分析原因，用自然语言解释 + 修复建议 |
| 容器启动后退出 | 读取 docker logs，AI 分析错误，保留容器供排查 |
| 健康检查超时 | 保留容器，展示最近 20 行日志 |
| Nginx 配置语法错误 | `nginx -t` 失败时回滚配置文件，提示用户 |
| 磁盘空间不足 | 提示清理旧应用释放空间 |

**AI 核心优势**：读取日志理解错误原因，用自然语言向用户解释并给修复建议。

## apps.json 数据结构

```json
{
  "apps": [
    {
      "app_id": "app-001",
      "name": "my-report-app",
      "port": 31001,
      "path": "/app/app-001/",
      "url": "http://{host}:8080/app/app-001/",
      "version": "v1",
      "deployed_at": "2026-06-30T22:15:30Z",
      "app_type": "nodejs",
      "container_name": "app-001",
      "deploy_mode": "single"
    }
  ]
}
```

**新增字段说明**：

| 字段 | 说明 |
|------|------|
| `path` | Nginx 路径前缀，格式 `/app/{app_id}/` |
| `url` | 完整访问 URL，格式 `http://{host}:{nginx_port}/app/{app_id}/` |

## 配置文件

```json
// ~/.publish/config.json（从 config/server.json 复制）
{
  "host": "{host}",
  "port": 22,
  "user": "deploy",
  "ssh_key_name": "publish_deploy_key",
  "deploy_dir": "/home/deploy/apps",
  "port_range_start": 31001,
  "port_range_end": 39999,
  "registry": "repo-test.thfund.work/thfund/harbor/release/basictech",
  "nginx_port": 8080,
  "nginx_conf_dir": "/home/deploy/nginx/conf.d",
  "nginx_apps_conf": "publish_apps.conf",
  "nginx_container": "publish-gateway"
}
```

**Nginx 相关字段说明**：

| 字段 | 说明 |
|------|------|
| `nginx_port` | Nginx 网关监听端口（8080） |
| `nginx_conf_dir` | 宿主机 Nginx 配置目录（`/home/deploy/nginx/conf.d`） |
| `nginx_apps_conf` | 应用路由配置文件名（`publish_apps.conf`） |
| `nginx_container` | Nginx 容器名称（`publish-gateway`） |

配置和密钥由平台管理员预置在 Skill 包 `config/` 目录中，首次运行自动复制，用户全程无感知。

## 支持的应用类型

| 类型 | 示例 | 运行时镜像 | 路径修复策略 |
|------|------|-----------|------------|
| 纯静态站点 | HTML/CSS/JS | {registry}/nginx:alpine | HTML/CSS 绝对路径 → 相对路径 |
| Node.js 后端 | Express/Koa/Fastify | {registry}/node:18-alpine | APP_PREFIX 注入（中风险确认） |
| Python 后端 | FastAPI/Flask | {registry}/python:3.11-slim | 不需要路径修复 |
| 一体化全栈 | Next.js | {registry}/node:18-alpine | basePath 注入 |
| 一体化全栈 | Nuxt.js | {registry}/node:18-alpine | router base 注入 |
| 前后端分离 | client/ + server/ | 多阶段构建 | 前端 base + API 路径修复 |
| 全栈+数据库 | 分离 + DB | docker compose | 同前后端分离 |
| TypeScript | TS + Node.js | 多阶段（编译+运行） | 同对应框架 |
| 已有 Dockerfile | 任意 | AI 评估优化 | 评估现有路径处理（中风险确认） |

> **镜像仓库**：基础镜像从私有仓库 `repo-test.thfund.work/thfund/harbor/release/basictech` 拉取，地址在 `config/server.json` 的 `registry` 字段中配置。
