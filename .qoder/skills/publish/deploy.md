# 部署执行详细命令

> 本文档定义 Deploy Executor 模块的 SSH 命令封装、文件传输、容器管理、Nginx 路由配置和健康检查策略。Skill 通过 SSH 直连服务器，编排完整的部署流程。V4.0 新增 Nginx 路由管理和 127.0.0.1 端口绑定。

---

## 1. SSH 命令封装格式

### 1.1 基础命令格式

所有 SSH 操作通过统一格式执行，使用预置的 known_hosts 文件进行主机密钥验证：

```bash
# 基础 SSH 命令格式
ssh -i ~/.ssh/publish_deploy_key -o UserKnownHostsFile=~/.publish/known_hosts deploy@{host} "{command}"

# 简写（下文使用 SSH 表示完整命令）
SSH="ssh -i ~/.ssh/publish_deploy_key -o UserKnownHostsFile=~/.publish/known_hosts deploy@{host}"
```

> **安全说明**：known_hosts 文件随 Skill 包预置（与 SSH 私钥相同的分发机制），避免使用 `StrictHostKeyChecking=no` 禁用主机验证，防止中间人攻击。

### 1.2 连接测试

每次部署前，先测试 SSH 连接和 Docker 可用性：

```bash
# 测试连接 + Docker 可用性
$SSH "echo 'connected' && docker info > /dev/null 2>&1 && echo 'docker-ready'"
```

**预期输出：**
```
connected
docker-ready
```

如果输出不包含 `docker-ready`，提示用户检查服务器 Docker 服务状态。

---

## 2. 文件打包策略

### 2.1 打包命令

```bash
# 打包项目（排除不必要文件）
tar czf /tmp/{app_id}.tar.gz \
  --exclude='node_modules' \
  --exclude='.git' \
  --exclude='.publish_backup' \
  --exclude='__pycache__' \
  --exclude='.env' \
  --exclude='*.log' \
  .
```

### 2.2 排除规则说明

| 排除项 | 理由 |
|--------|------|
| `node_modules/` | 容器内重新安装，体积大 |
| `.git/` | 版本控制目录，部署不需要 |
| `.publish_backup/` | Code Fixer 备份目录 |
| `__pycache__/` | Python 编译缓存 |
| `.env` | 环境变量文件，含敏感信息，通过 docker run -e 注入 |
| `*.log` | 日志文件，部署不需要 |

---

## 3. SCP 上传命令

```bash
# SCP 上传打包文件到服务器
scp -i ~/.ssh/publish_deploy_key -o UserKnownHostsFile=~/.publish/known_hosts \
  /tmp/{app_id}.tar.gz \
  deploy@{host}:/home/deploy/apps/{app_id}/
```

**上传前确保目录存在：**

```bash
# 先创建目标目录（如果不存在）
$SSH "mkdir -p /home/deploy/apps/{app_id}"
```

---

## 4. 服务器端构建命令

### 4.1 解压并构建

```bash
# 在服务器上解压并构建 Docker 镜像
$SSH "
  cd /home/deploy/apps/{app_id} && \
  tar xzf {app_id}.tar.gz && \
  docker build -t {app_id}:latest .
"
```

### 4.2 构建失败处理

构建失败时，AI 读取完整构建日志，分析原因并向用户解释：

```bash
# 获取详细构建日志（如果构建失败）
$SSH "
  cd /home/deploy/apps/{app_id} && \
  docker build -t {app_id}:latest . 2>&1
"
```

AI 读取输出后，用自然语言向用户解释失败原因和建议修复方式。

---

## 5. 端口分配策略

### 5.1 查询已用端口

V4.0 中容器端口绑定 `127.0.0.1`，查询时匹配 `127.0.0.1` 前缀：

```bash
# 查询服务器上已占用的端口（127.0.0.1 绑定）
$SSH "docker ps --format '{{.Ports}}' | sed -n 's/.*127\.0\.0\.1:\([0-9]*\).*/\1/p'"
```

**输出示例：**
```
31001
31003
31005
```

### 5.2 分配逻辑

```
Skill 在本地计算：
1. 读取 config.json 中的端口范围 [port_range_start, port_range_end]
2. 查询服务器已用端口列表
3. 合并本地 apps.json 中记录的端口
4. 在范围内找到第一个未使用的端口
5. 分配给当前应用
```

**示例：**
```
端口范围：31001 - 39999
服务器已用：31001, 31003, 31005
本地记录：31002（已部署但容器可能已停止）
分配结果：31004
```

> **已知限制（MVP 不修复）**：多用户同时部署时存在端口分配竞态条件（TOCTOU）。后续可通过服务器端 `flock` 原子性脚本解决。

---

## 6. 容器启动命令

### 6.1 单容器应用

V4.0 关键变更：端口绑定 `127.0.0.1`，注入 `APP_PREFIX` 环境变量。

```bash
$SSH "
  docker run -d \
    --name {app_id} \
    -p 127.0.0.1:{assigned_port}:{inner_port} \
    --restart unless-stopped \
    --memory=512m \
    --memory-swap=512m \
    --cpus=1.0 \
    --log-opt max-size=10m \
    --log-opt max-file=3 \
    -e PORT={inner_port} \
    -e APP_PREFIX=/app/{app_id} \
    {app_id}:latest
"
```

**参数说明：**

| 参数 | 值 | 说明 |
|------|-----|------|
| `-d` | - | 后台运行 |
| `--name` | `{app_id}` | 容器名称，格式 `app-001` |
| `-p` | `127.0.0.1:{assigned_port}:{inner_port}` | 端口映射，仅绑定本地回环（V4.0 变更） |
| `--restart` | `unless-stopped` | 除非手动停止，否则自动重启 |
| `--memory` | `512m` | 内存限制 |
| `--memory-swap` | `512m` | 交换空间限制（等于内存限制 = 禁用 swap） |
| `--cpus` | `1.0` | CPU 限制 |
| `--log-opt max-size` | `10m` | 单个日志文件最大 10MB |
| `--log-opt max-file` | `3` | 最多保留 3 个日志文件 |
| `-e PORT` | `{inner_port}` | 注入应用监听端口 |
| `-e APP_PREFIX` | `/app/{app_id}` | 注入路径前缀（V4.0 新增） |

### 6.2 docker compose 多容器应用

```bash
$SSH "
  cd /home/deploy/apps/{app_id} && \
  ASSIGNED_PORT={assigned_port} INNER_PORT={inner_port} APP_ID={app_id} \
  docker compose -p {app_id} up -d
"
```

**参数说明：**
- `ASSIGNED_PORT`：内部端口（由 Skill 分配，绑定 127.0.0.1）
- `INNER_PORT`：应用内部监听端口（由 Project Analyzer 识别）
- `APP_ID`：应用 ID，用于注入 `APP_PREFIX=/app/{app_id}`
- `-p {app_id}`：指定 compose 项目名称，避免不同应用冲突

> **docker-compose.yml 中端口已配置为 `127.0.0.1:${ASSIGNED_PORT}:${INNER_PORT}`**，见 dockerfiles.md 2.6 节。

---

## 7. Nginx 路由配置管理（V4.0 新增）

### 7.1 追加应用路由

容器启动后，追加 Nginx location 配置到 `publish_apps.conf`：

```bash
# 追加 location 块（宿主机路径）
$SSH "cat >> /home/deploy/nginx/conf.d/publish_apps.conf << 'NGINX_EOF'

# --- {app_id}: {app_name} ---
location /app/{app_id}/ {
    proxy_pass http://127.0.0.1:{assigned_port}/;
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
```

**路径说明：**
- 宿主机路径：`/home/deploy/nginx/conf.d/publish_apps.conf`
- 容器内路径：`/usr/local/nginx/conf.d/publish_apps.conf`（通过 Docker volume 挂载）
- `proxy_pass` 结尾的 `/` 表示剥离路径前缀后转发

### 7.2 验证并重载 Nginx

Nginx 运行在 `publish-gateway` 容器中，通过 `docker exec` 执行验证和重载：

```bash
# 验证配置语法
$SSH "docker exec publish-gateway nginx -t"

# 重载配置（验证通过后执行）
$SSH "docker exec publish-gateway nginx -s reload"

# 组合命令（验证 + 重载）
$SSH "docker exec publish-gateway nginx -t && docker exec publish-gateway nginx -s reload"
```

**预期输出：**
```
nginx: the configuration file /usr/local/nginx/conf/nginx.conf syntax is ok
nginx: configuration file /usr/local/nginx/conf/nginx.conf test is successful
```

如果 `nginx -t` 失败，回滚配置文件并提示用户：

```bash
# 回滚（从备份恢复）
$SSH "cp /home/deploy/nginx/conf.d/publish_apps.conf.bak /home/deploy/nginx/conf.d/publish_apps.conf"
```

### 7.3 配置备份

每次修改 `publish_apps.conf` 前，先备份：

```bash
# 修改前备份
$SSH "cp /home/deploy/nginx/conf.d/publish_apps.conf /home/deploy/nginx/conf.d/publish_apps.conf.bak"
```

### 7.4 删除应用路由

删除应用时，通过 `sed` 删除对应的 location 块：

```bash
# 删除指定 app_id 的 location 块
$SSH "sed -i '/# --- {app_id}:/,/}/d' /home/deploy/nginx/conf.d/publish_apps.conf && \
  docker exec publish-gateway nginx -t && \
  docker exec publish-gateway nginx -s reload"
```

**说明：** `sed` 匹配从注释行 `# --- {app_id}:` 到 `}` 结束的整个 location 块并删除。

### 7.5 查看 Nginx 路由列表

```bash
# 查看当前所有应用路由
$SSH "cat /home/deploy/nginx/conf.d/publish_apps.conf"
```

---

## 8. 健康检查策略

### 8.1 检查策略选择

V4.0 中健康检查通过 Nginx 路径访问（而非直接访问容器端口）：

| 应用类型 | 检查方式 | 命令 |
|---------|---------|------|
| HTTP 服务（Express/FastAPI/Next.js） | 通过 Nginx 路径 | `curl -s -o /dev/null -w '%{http_code}' http://localhost:8080/app/{app_id}/` |
| WebSocket / TCP 服务 | TCP 探测（直接端口） | `nc -z localhost {port}` |
| 无 HTTP 入口的后台任务 | 容器状态 | `docker inspect --format '{{.State.Running}}' {app_id}` |

### 8.2 健康检查命令（通过 Nginx）

```bash
# HTTP 服务健康检查（通过 Nginx 路径，重试 3 次，间隔 2 秒）
$SSH "
  for i in 1 2 3; do
    status=\$(curl -s -o /dev/null -w '%{http_code}' http://localhost:8080/app/{app_id}/ 2>/dev/null)
    if [ \"\$status\" = '200' ] || [ \"\$status\" = '301' ] || [ \"\$status\" = '302' ]; then
      echo 'healthy'
      exit 0
    fi
    sleep 2
  done
  echo 'unhealthy'
  exit 1
"
```

```bash
# TCP 服务健康检查（直接访问容器端口）
$SSH "
  for i in 1 2 3; do
    if nc -z localhost {port} 2>/dev/null; then
      echo 'healthy'
      exit 0
    fi
    sleep 2
  done
  echo 'unhealthy'
  exit 1
"
```

```bash
# 容器状态检查（无 HTTP 入口）
$SSH "docker inspect --format '{{.State.Running}}' {app_id}"
```

### 8.3 健康检查结果处理

```
健康检查通过
  ↓
AI: "✅ 部署成功！访问地址：http://{host}:8080/app/{app_id}/"

健康检查失败
  ↓
1. 获取容器日志：
   $SSH "docker logs --tail 50 {app_id}"
2. 检查 Nginx 路由是否正确：
   $SSH "cat /home/deploy/nginx/conf.d/publish_apps.conf | grep {app_id}"
3. 检查容器是否正常运行：
   $SSH "docker inspect --format '{{.State.Running}}' {app_id}"
4. AI 分析日志，用自然语言解释问题
5. 保留容器供排查
6. 提示用户查看日志和修复建议
```

---

## 9. 应用管理命令

管理命令需区分单容器应用和 docker compose 多容器应用。Skill 在 apps.json 中通过 `deploy_mode` 字段记录部署模式。所有 SSH 命令使用完整格式。

### 9.1 单容器应用（deploy_mode: "single"）

```bash
# 停止应用
$SSH "docker stop {app_id}"

# 重启应用
$SSH "docker restart {app_id}"

# 删除应用（需用户确认）
$SSH "docker stop {app_id} && docker rm {app_id}"

# 删除 Nginx 路由（删除应用时同步执行）
$SSH "sed -i '/# --- {app_id}:/,/}/d' /home/deploy/nginx/conf.d/publish_apps.conf && \
  docker exec publish-gateway nginx -t && \
  docker exec publish-gateway nginx -s reload"

# 查看日志（最近 100 行）
$SSH "docker logs --tail 100 {app_id}"

# 实时跟踪日志
$SSH "docker logs -f --tail 50 {app_id}"
```

### 9.2 docker compose 多容器应用（deploy_mode: "compose"）

```bash
# 停止应用（含数据库容器）
$SSH "cd /home/deploy/apps/{app_id} && docker compose -p {app_id} stop"

# 重启应用（含数据库容器）
$SSH "cd /home/deploy/apps/{app_id} && docker compose -p {app_id} restart"

# 删除应用（含数据库容器和数据卷 + Nginx 路由）
$SSH "cd /home/deploy/apps/{app_id} && docker compose -p {app_id} down -v"
# 删除 Nginx 路由（同步执行）
$SSH "sed -i '/# --- {app_id}:/,/}/d' /home/deploy/nginx/conf.d/publish_apps.conf && \
  docker exec publish-gateway nginx -t && \
  docker exec publish-gateway nginx -s reload"

# 查看日志（应用容器）
$SSH "cd /home/deploy/apps/{app_id} && docker compose -p {app_id} logs --tail 100 app"

# 查看日志（数据库容器）
$SSH "cd /home/deploy/apps/{app_id} && docker compose -p {app_id} logs --tail 100 db"
```

### 9.3 通用命令

```bash
# 查看所有已部署应用（以服务器实际状态为准，校正本地 apps.json）
$SSH "docker ps --filter 'name=app-' --format '{{.Names}}\t{{.Ports}}\t{{.Status}}'"

# 查看 Nginx 路由列表
$SSH "cat /home/deploy/nginx/conf.d/publish_apps.conf"
```

> **状态同步机制**：每次执行管理命令前，Skill 先通过 SSH 查询服务器实际容器状态，以服务器为准校正本地 apps.json。避免本地记录与服务器状态不同步（如容器被管理员手动删除）。

---

## 10. 重新部署流程（覆盖式更新）

当用户对已部署的项目再次执行 `/publish` 时，采用覆盖式更新。V4.0 中端口和路径前缀均复用，Nginx 路由无需修改。

```
重新部署流程：
1. 查本地 apps.json → 获取原端口、容器名、路径前缀、部署模式
2. SSH: docker stop {容器名}               ← 停止旧容器
3. SCP: 上传新代码
4. SSH: tar xzf + docker build -t {app_id}:latest  ← 构建新镜像
5. SSH: docker run -d -p 127.0.0.1:{原端口}:{内端口} ...  ← 启动新容器（复用原端口 + 原路径）
6. Nginx 路由无需修改（端口和路径前缀不变）
7. 健康检查（通过 Nginx 路径）
   ├─ 通过 → docker rm {旧容器名}，更新 apps.json 版本号 (v1 → v2)
   └─ 失败 → 保留新容器供排查，提示用户查看日志
```

**具体命令：**

```bash
# 步骤 1: 停止旧容器
$SSH "docker stop {app_id}"

# 步骤 2: 上传新代码
scp -i ~/.ssh/publish_deploy_key -o UserKnownHostsFile=~/.publish/known_hosts \
  /tmp/{app_id}.tar.gz deploy@{host}:/home/deploy/apps/{app_id}/

# 步骤 3: 解压并构建新镜像
$SSH "cd /home/deploy/apps/{app_id} && tar xzf {app_id}.tar.gz && docker build -t {app_id}:latest ."

# 步骤 4: 启动新容器（复用原端口，绑定 127.0.0.1）
$SSH "
  docker run -d \
    --name {app_id} \
    -p 127.0.0.1:{原端口}:{inner_port} \
    --restart unless-stopped \
    --memory=512m --memory-swap=512m --cpus=1.0 \
    --log-opt max-size=10m --log-opt max-file=3 \
    -e PORT={inner_port} \
    -e APP_PREFIX=/app/{app_id} \
    {app_id}:latest
"

# 步骤 5: Nginx 路由无需修改（端口和路径前缀复用）
# 如需验证路由是否正确：
$SSH "grep '{app_id}' /home/deploy/nginx/conf.d/publish_apps.conf"

# 步骤 6: 健康检查（通过 Nginx 路径，见第 8 节）

# 步骤 7a: 健康检查通过 → 清理旧容器（如果旧容器名被占用，先 rm）
$SSH "docker rm {app_id}_old 2>/dev/null; true"

# 步骤 7b: 更新 apps.json 版本号
# Skill 在本地更新 apps.json 中该应用的 version 字段
```

> **MVP 不包含自动回滚**：如果新版本启动失败，容器保留供排查，用户可手动处理或重新部署。自动回滚能力留到 V2 版本。

> **部署幂等性**：重新执行 `/publish` 时，Skill 先通过 SSH 检查服务器当前状态，清理可能的残留（半解压文件、已停止但未删除的容器），然后从头开始部署。

---

## 11. apps.json 数据结构定义

Skill 在本地 `~/.publish/apps.json` 中维护已部署应用记录：

```json
{
  "apps": [
    {
      "app_id": "app-001",
      "name": "my-express-app",
      "port": 31001,
      "path": "/app/app-001/",
      "url": "http://{host}:8080/app/app-001/",
      "version": "v2",
      "deployed_at": "2026-06-30T22:15:30Z",
      "updated_at": "2026-07-01T10:30:00Z",
      "app_type": "nodejs",
      "framework": "express",
      "language": "typescript",
      "container_name": "app-001",
      "deploy_mode": "single",
      "inner_port": 3000,
      "needs_database": false,
      "database_type": "none",
      "needs_path_fix": true,
      "path_fix_strategy": "APP_PREFIX"
    },
    {
      "app_id": "app-002",
      "name": "fullstack-blog",
      "port": 31002,
      "path": "/app/app-002/",
      "url": "http://{host}:8080/app/app-002/",
      "version": "v1",
      "deployed_at": "2026-07-01T14:00:00Z",
      "updated_at": "2026-07-01T14:00:00Z",
      "app_type": "fullstack-db",
      "framework": "nextjs + postgresql",
      "language": "typescript",
      "container_name": "app-002",
      "deploy_mode": "compose",
      "inner_port": 3000,
      "needs_database": true,
      "database_type": "postgresql",
      "needs_path_fix": true,
      "path_fix_strategy": "basePath"
    }
  ]
}
```

### 字段说明

| 字段 | 类型 | 说明 |
|------|------|------|
| `app_id` | string | 应用唯一标识，格式 `app-{序号}` |
| `name` | string | 应用名称（用户项目名） |
| `port` | number | 内部端口（绑定 127.0.0.1，仅 Nginx 访问） |
| `path` | string | Nginx 路径前缀，格式 `/app/{app_id}/`（V4.0 新增） |
| `url` | string | 完整访问 URL，格式 `http://{host}:{nginx_port}/app/{app_id}/`（V4.0 更新） |
| `version` | string | 部署版本，首次 `v1`，每次重新部署递增 |
| `deployed_at` | string | 首次部署时间（ISO 8601） |
| `updated_at` | string | 最近更新时间（ISO 8601） |
| `app_type` | string | 应用类型（来自 Project Analyzer） |
| `framework` | string | 框架名称（来自 Project Analyzer） |
| `language` | string | 编程语言（来自 Project Analyzer） |
| `container_name` | string | Docker 容器名称（通常等于 app_id） |
| `deploy_mode` | string | 部署模式：`single`（单容器）或 `compose`（多容器） |
| `inner_port` | number | 应用内部监听端口 |
| `needs_database` | boolean | 是否使用数据库 |
| `database_type` | string | 数据库类型（`postgresql` / `mysql` / `mongodb` / `none`） |
| `needs_path_fix` | boolean | 是否需要路径前缀修复（V4.0 新增） |
| `path_fix_strategy` | string | 路径修复策略（V4.0 新增）：`relative_path` / `basePath` / `router_base` / `vite_base` / `APP_PREFIX` / `none` |

> **状态同步**：apps.json 是本地记录，可能与服务器实际状态不同步。每次执行管理操作前，Skill 通过 SSH 查询 `docker ps` 和 Nginx 路由配置，以服务器实际状态为准进行校正。
