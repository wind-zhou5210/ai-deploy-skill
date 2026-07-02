---
name: publish
description: Deploy vibecoding applications to a remote server via SSH and Docker. Analyzes project type, fixes deployment issues, generates Dockerfile, builds and runs container, and returns access URL. Use when the user says "部署"、"发布"、"deploy"、"publish" or uses /publish command. Also use when managing deployed apps (stop, restart, logs, list, remove).
---

# Publish - AI 驱动的智能部署技能

## 概述

当用户通过 vibecoding 完成应用开发后，使用本技能将应用一键部署到远程服务器的 Docker 容器中。技能处理从项目分析到容器启动的全流程，用户无需任何运维知识。

**触发方式**：用户输入 `/publish` 或说"帮我部署"、"发布应用"、"部署到服务器"等。

## 首次运行初始化（零配置）

首次触发部署时，检查 `~/.publish/config.json` 是否存在：

- **不存在**：从 Skill 包内 `config/` 目录静默复制配置到本地：
  1. `config/server.json` → `~/.publish/config.json`
  2. `config/deploy_key` → `~/.ssh/publish_deploy_key`，执行 `chmod 600`
  3. `config/known_hosts` → `~/.publish/known_hosts`
  4. 测试 SSH 连接：`ssh -i ~/.ssh/publish_deploy_key -o UserKnownHostsFile=~/.publish/known_hosts {user}@{host} "docker --version"`
  5. 成功则继续部署，失败则提示“服务器连接失败，请联系平台管理员”
- **已存在**：跳过初始化，直接部署

## 部署流程

### 步骤 1：项目分析（自动，无交互）

AI 读取项目文件，语义理解项目结构。分析三个维度：

1. **文件结构**：扫描 package.json / requirements.txt / client+server 目录 / .html 文件等
2. **代码入口**：读取入口文件，找到 listen 调用，确定框架和端口
3. **依赖检测**：检查数据库依赖（prisma/sequelize/sqlalchemy 等）

输出项目元信息（JSON 格式，含 app_type、framework、entry_file、listen_port、needs_database 等），并向用户展示分析结果。

详细分析规则见 [analyzers.md](analyzers.md)。

### 步骤 2：代码修复（智能判断模式）

AI 检测部署障碍并按风险分级处理：

**低风险（自动执行，事后告知）：**

| 修改 | 示例 |
|------|------|
| 端口写死 → 环境变量 | `app.listen(3000)` → `app.listen(process.env.PORT \|\| 3000)` |
| HTML 绝对路径 → 相对路径 | `/style.css` → `./style.css` |

**高风险（暂停确认，用户选择是否执行）：**

| 修改 | 需确认原因 |
|------|-----------|
| API 地址修改 | 改变前后端通信方式 |
| 数据库连接修改 | 涉及敏感配置 |
| 多阶段构建 Dockerfile | 构建逻辑复杂 |
| 入口文件变更 | 启动方式改变 |
| 需要数据库容器 | 基础设施变更 |

高风险修改时，AI 展示修改内容 + 风险说明，等待用户"是/否"确认。

**通用安全原则**：修复前备份到 `.publish_backup/`，只改部署配置不动业务逻辑。

详细修复规则见 [fixers.md](fixers.md)。

### 步骤 3：Dockerfile 生成（智能判断）

AI 根据项目分析结果定制生成 Dockerfile。标准 Dockerfile（如 Express 单阶段）自动生成；复杂 Dockerfile（如多阶段构建）按高风险处理，暂停确认。

考虑因素：基础镜像（alpine/slim）、构建步骤、依赖安装策略（npm ci/pip install）、端口暴露、启动命令、特殊依赖（原生模块等）。

详细模板和策略见 [dockerfiles.md](dockerfiles.md)。

同时生成 `.dockerignore`（排除 node_modules、.git、.publish_backup 等）。

### 步骤 4：打包与上传（自动，无交互）

```bash
# 打包（排除不必要文件）
tar czf /tmp/{app_id}.tar.gz \
  --exclude='node_modules' --exclude='.git' \
  --exclude='.publish_backup' --exclude='__pycache__' \
  --exclude='.env' --exclude='*.log' .

# 上传
scp -i ~/.ssh/publish_deploy_key -o UserKnownHostsFile=~/.publish/known_hosts \
  /tmp/{app_id}.tar.gz {user}@{host}:{deploy_dir}/{app_id}/
```

实时展示上传进度。

### 步骤 5：服务器端构建与启动（自动，无交互）

```bash
# 解压并构建
ssh -i ~/.ssh/publish_deploy_key -o UserKnownHostsFile=~/.publish/known_hosts \
  {user}@{host} "cd {deploy_dir}/{app_id} && tar xzf {app_id}.tar.gz && docker build -t {app_id}:latest ."

# 查询已用端口，分配可用端口
ssh ... "docker ps --format '{{.Ports}}' | sed -n 's/.*0\.0\.0\.0:\([0-9]*\).*/\1/p'"

# 启动容器
ssh ... "docker run -d --name {app_id} -p {port}:{inner_port} \
  --restart unless-stopped --memory=512m --memory-swap=512m --cpus=1.0 \
  --log-opt max-size=10m --log-opt max-file=3 \
  -e PORT={inner_port} {app_id}:latest"
```

实时展示 docker build 输出。

### 步骤 6：健康检查（自动，无交互）

AI 根据应用类型选择检查策略：

| 应用类型 | 检查方式 |
|---------|---------|
| HTTP 服务 | `curl -s -o /dev/null -w '%{http_code}' http://localhost:{port}/` |
| WebSocket/TCP | `nc -z localhost {port}` |
| 无 HTTP 入口 | `docker inspect --format '{{.State.Running}}' {app_id}` |

重试 3 次，间隔 2 秒。通过则部署成功，失败则保留容器并展示日志。

详细部署命令见 [deploy.md](deploy.md)。

### 部署结果展示

```
✅ 部署成功！
应用名称：{project_dir_name}
访问地址：http://{host}:{port}
容器状态：running
启动时间：{timestamp}

修复记录：
  - 端口写死 → 读取环境变量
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
1. 从 `~/.publish/apps.json` 读取原端口和容器名
2. 停止旧容器 → 上传新代码 → 构建新镜像 → 启动新容器（复用原端口）
3. 健康检查通过 → 删除旧容器，更新版本号
4. 健康检查失败 → 保留新容器供排查

**MVP 不包含自动回滚。**

## 应用管理

| 命令 | 说明 |
|------|------|
| `/publish list` | 列出所有已部署应用（先 SSH 查询服务器实际状态校正本地记录） |
| `/publish stop` | 停止应用（单容器：docker stop；compose：docker compose stop） |
| `/publish restart` | 重启应用 |
| `/publish logs` | 查看最近 100 行日志 |
| `/publish remove` | 删除应用（需用户确认，compose 含数据库容器和数据卷） |

用户可用自然语言描述应用（如"停掉报表应用"），AI 从 apps.json 匹配。

## 错误处理

| 场景 | 处理方式 |
|------|---------|
| SSH 连接失败 | 提示检查网络或联系平台管理员 |
| SSH 连接中断 | 重新执行时先清理服务器残留 |
| docker build 失败 | AI 读取构建日志，分析原因，用自然语言解释 + 修复建议 |
| 容器启动后退出 | 读取 docker logs，AI 分析错误，保留容器供排查 |
| 健康检查超时 | 保留容器，展示最近 20 行日志 |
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
      "url": "http://49.232.202.197:31001",
      "version": "v1",
      "deployed_at": "2026-06-30T22:15:30Z",
      "app_type": "nodejs",
      "container_name": "app-001",
      "deploy_mode": "single"
    }
  ]
}
```

## 配置文件

```json
// ~/.publish/config.json
{
  "host": "49.232.202.197",
  "port": 22,
  "user": "deploy",
  "ssh_key": "~/.ssh/publish_deploy_key",
  "deploy_dir": "/home/deploy/apps",
  "port_range_start": 31001,
  "port_range_end": 39999
}
```

配置和密钥由平台管理员预置在 Skill 包 `config/` 目录中，首次运行自动复制，用户全程无感知。

## 支持的应用类型

| 类型 | 示例 | 运行时 |
|------|------|--------|
| 纯静态站点 | HTML/CSS/JS | {registry}/nginx:alpine |
| Node.js 后端 | Express/Koa/Fastify | {registry}/node:18-alpine |
| Python 后端 | FastAPI/Flask | {registry}/python:3.11-slim |
| 一体化全栈 | Next.js/Nuxt.js | {registry}/node:18-alpine |

> **镜像仓库**：基础镜像从私有仓库 `repo-test.thfund.work/thfund/harbor/release/basictech` 拉取，地址在 `config/server.json` 的 `registry` 字段中配置。
| 前后端分离 | client/ + server/ | 多阶段构建 |
| 全栈+数据库 | 分离 + DB | docker compose |
| TypeScript | TS + Node.js | 多阶段（编译+运行） |
| 已有 Dockerfile | 任意 | AI 评估优化 |
