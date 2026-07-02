# 部署执行详细命令

> 本文档定义 Deploy Executor 模块的 SSH 命令封装、文件传输、容器管理和健康检查策略。Skill 通过 SSH 直连服务器，编排完整的部署流程。

---

## 1. SSH 命令封装格式

### 1.1 基础命令格式

所有 SSH 操作通过统一格式执行，使用预置的 known_hosts 文件进行主机密钥验证：

```bash
# 基础 SSH 命令格式
ssh -i {ssh_key} -p {port} -o UserKnownHostsFile=~/.publish/known_hosts {user}@{host} "{command}"

# 实际示例
ssh -i ~/.ssh/publish_deploy_key -p 22 -o UserKnownHostsFile=~/.publish/known_hosts deploy@49.232.202.197 "docker --version"
```

> **安全说明**：known_hosts 文件随 Skill 包预置（与 SSH 私钥相同的分发机制），避免使用 `StrictHostKeyChecking=no` 禁用主机验证，防止中间人攻击。

### 1.2 连接测试

每次部署前，先测试 SSH 连接和 Docker 可用性：

```bash
# 测试连接 + Docker 可用性
ssh -i ~/.ssh/publish_deploy_key -o UserKnownHostsFile=~/.publish/known_hosts deploy@server \
  "echo 'connected' && docker info > /dev/null 2>&1 && echo 'docker-ready'"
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
scp -i ~/.ssh/publish_deploy_key -P 22 -o UserKnownHostsFile=~/.publish/known_hosts \
  /tmp/{app_id}.tar.gz \
  deploy@49.232.202.197:/home/deploy/apps/{app_id}/
```

**上传前确保目录存在：**

```bash
# 先创建目标目录（如果不存在）
ssh -i ~/.ssh/publish_deploy_key -o UserKnownHostsFile=~/.publish/known_hosts \
  deploy@server "mkdir -p /home/deploy/apps/{app_id}"
```

---

## 4. 服务器端构建命令

### 4.1 解压并构建

```bash
# 在服务器上解压并构建 Docker 镜像
ssh -i ~/.ssh/publish_deploy_key -o UserKnownHostsFile=~/.publish/known_hosts \
  deploy@server "
    cd /home/deploy/apps/{app_id} && \
    tar xzf {app_id}.tar.gz && \
    docker build -t {app_id}:latest .
  "
```

### 4.2 构建失败处理

构建失败时，AI 读取完整构建日志，分析原因并向用户解释：

```bash
# 获取详细构建日志（如果构建失败）
ssh -i ~/.ssh/publish_deploy_key -o UserKnownHostsFile=~/.publish/known_hosts \
  deploy@server "
    cd /home/deploy/apps/{app_id} && \
    docker build -t {app_id}:latest . 2>&1
  "
```

AI 读取输出后，用自然语言向用户解释失败原因和建议修复方式。

---

## 5. 端口分配策略

### 5.1 查询已用端口

```bash
# 查询服务器上已占用的端口（使用 sed 替代 grep -oP 以保证兼容性）
ssh -i ~/.ssh/publish_deploy_key -o UserKnownHostsFile=~/.publish/known_hosts \
  deploy@server "docker ps --format '{{.Ports}}' | sed -n 's/.*0\.0\.0\.0:\([0-9]*\).*/\1/p'"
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

```bash
ssh -i ~/.ssh/publish_deploy_key -o UserKnownHostsFile=~/.publish/known_hosts \
  deploy@server "
    docker run -d \
      --name {app_id} \
      -p {assigned_port}:{inner_port} \
      --restart unless-stopped \
      --memory=512m \
      --memory-swap=512m \
      --cpus=1.0 \
      --log-opt max-size=10m \
      --log-opt max-file=3 \
      -e PORT={inner_port} \
      {app_id}:latest
  "
```

**参数说明：**

| 参数 | 值 | 说明 |
|------|-----|------|
| `-d` | - | 后台运行 |
| `--name` | `{app_id}` | 容器名称，格式 `app-001` |
| `-p` | `{assigned_port}:{inner_port}` | 端口映射，外部端口:内部端口 |
| `--restart` | `unless-stopped` | 除非手动停止，否则自动重启 |
| `--memory` | `512m` | 内存限制 |
| `--memory-swap` | `512m` | 交换空间限制（等于内存限制 = 禁用 swap） |
| `--cpus` | `1.0` | CPU 限制 |
| `--log-opt max-size` | `10m` | 单个日志文件最大 10MB |
| `--log-opt max-file` | `3` | 最多保留 3 个日志文件 |
| `-e PORT` | `{inner_port}` | 注入应用监听端口 |

### 6.2 docker compose 多容器应用

```bash
ssh -i ~/.ssh/publish_deploy_key -o UserKnownHostsFile=~/.publish/known_hosts \
  deploy@server "
    cd /home/deploy/apps/{app_id} && \
    ASSIGNED_PORT={assigned_port} INNER_PORT={inner_port} \
    docker compose -p {app_id} up -d
  "
```

**参数说明：**
- `ASSIGNED_PORT`：外部访问端口（由 Skill 分配）
- `INNER_PORT`：应用内部监听端口（由 Project Analyzer 识别）
- `-p {app_id}`：指定 compose 项目名称，避免不同应用冲突

---

## 7. 健康检查策略

### 7.1 检查策略选择

AI 根据应用类型选择健康检查方式：

| 应用类型 | 检查方式 | 命令 |
|---------|---------|------|
| HTTP 服务（Express/FastAPI/Next.js） | HTTP 探测 | `curl -s -o /dev/null -w '%{http_code}' http://localhost:{port}/` |
| WebSocket / TCP 服务 | TCP 探测 | `nc -z localhost {port}` |
| 无 HTTP 入口的后台任务 | 容器状态 | `docker inspect --format '{{.State.Running}}' {app_id}` |

### 7.2 健康检查命令

```bash
# HTTP 服务健康检查（重试 3 次，间隔 2 秒）
ssh -i ~/.ssh/publish_deploy_key -o UserKnownHostsFile=~/.publish/known_hosts \
  deploy@server "
    for i in 1 2 3; do
      status=\$(curl -s -o /dev/null -w '%{http_code}' http://localhost:{port}/ 2>/dev/null)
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
# TCP 服务健康检查
ssh -i ~/.ssh/publish_deploy_key -o UserKnownHostsFile=~/.publish/known_hosts \
  deploy@server "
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
ssh -i ~/.ssh/publish_deploy_key -o UserKnownHostsFile=~/.publish/known_hosts \
  deploy@server "docker inspect --format '{{.State.Running}}' {app_id}"
```

### 7.3 健康检查结果处理

```
健康检查通过
  ↓
AI: "✅ 部署成功！访问地址：http://{host}:{port}"

健康检查失败
  ↓
1. 获取容器日志：
   ssh deploy@server "docker logs --tail 50 {app_id}"
2. AI 分析日志，用自然语言解释问题
3. 保留容器供排查
4. 提示用户查看日志和修复建议
```

---

## 8. 应用管理命令

管理命令需区分单容器应用和 docker compose 多容器应用。Skill 在 apps.json 中通过 `deploy_mode` 字段记录部署模式。

### 8.1 单容器应用（deploy_mode: "single"）

```bash
# 停止应用
ssh deploy@server "docker stop {app_id}"

# 重启应用
ssh deploy@server "docker restart {app_id}"

# 删除应用
ssh deploy@server "docker stop {app_id} && docker rm {app_id}"

# 查看日志（最近 100 行）
ssh deploy@server "docker logs --tail 100 {app_id}"

# 实时跟踪日志
ssh deploy@server "docker logs -f --tail 50 {app_id}"
```

### 8.2 docker compose 多容器应用（deploy_mode: "compose"）

```bash
# 停止应用（含数据库容器）
ssh deploy@server "cd /home/deploy/apps/{app_id} && docker compose -p {app_id} stop"

# 重启应用（含数据库容器）
ssh deploy@server "cd /home/deploy/apps/{app_id} && docker compose -p {app_id} restart"

# 删除应用（含数据库容器和数据卷）
ssh deploy@server "cd /home/deploy/apps/{app_id} && docker compose -p {app_id} down -v"

# 查看日志（应用容器）
ssh deploy@server "cd /home/deploy/apps/{app_id} && docker compose -p {app_id} logs --tail 100 app"

# 查看日志（数据库容器）
ssh deploy@server "cd /home/deploy/apps/{app_id} && docker compose -p {app_id} logs --tail 100 db"
```

### 8.3 通用命令

```bash
# 查看所有已部署应用（以服务器实际状态为准，校正本地 apps.json）
ssh deploy@server "docker ps --filter 'name=app-' --format '{{.Names}}\t{{.Ports}}\t{{.Status}}'"
```

> **状态同步机制**：每次执行管理命令前，Skill 先通过 SSH 查询服务器实际容器状态，以服务器为准校正本地 apps.json。避免本地记录与服务器状态不同步（如容器被管理员手动删除）。

---

## 9. 重新部署流程（覆盖式更新）

当用户对已部署的项目再次执行 `/publish` 时，采用覆盖式更新：

```
重新部署流程：
1. 查本地 apps.json → 获取原端口、容器名、部署模式
2. SSH: docker stop {容器名}               ← 停止旧容器
3. SCP: 上传新代码
4. SSH: tar xzf + docker build -t {app_id}:latest  ← 构建新镜像
5. SSH: docker run -d -p {原端口}:{内端口} ...    ← 启动新容器（复用原端口）
6. 健康检查
   ├─ 通过 → docker rm {旧容器名}，更新 apps.json 版本号 (v1 → v2)
   └─ 失败 → 保留新容器供排查，提示用户查看日志
```

**具体命令：**

```bash
# 步骤 1: 停止旧容器
ssh deploy@server "docker stop {app_id}"

# 步骤 2: 上传新代码
scp /tmp/{app_id}.tar.gz deploy@server:/home/deploy/apps/{app_id}/

# 步骤 3: 解压并构建新镜像
ssh deploy@server "cd /home/deploy/apps/{app_id} && tar xzf {app_id}.tar.gz && docker build -t {app_id}:latest ."

# 步骤 4: 启动新容器（复用原端口）
ssh deploy@server "
  docker run -d \
    --name {app_id} \
    -p {原端口}:{inner_port} \
    --restart unless-stopped \
    --memory=512m --memory-swap=512m --cpus=1.0 \
    --log-opt max-size=10m --log-opt max-file=3 \
    -e PORT={inner_port} \
    {app_id}:latest
"

# 步骤 5: 健康检查（见第 7 节）

# 步骤 6a: 健康检查通过 → 清理旧容器（如果旧容器名被占用，先 rm）
ssh deploy@server "docker rm {app_id}_old 2>/dev/null; true"

# 步骤 6b: 更新 apps.json 版本号
# Skill 在本地更新 apps.json 中该应用的 version 字段
```

> **MVP 不包含自动回滚**：如果新版本启动失败，容器保留供排查，用户可手动处理或重新部署。自动回滚能力留到 V2 版本。

> **部署幂等性**：重新执行 `/publish` 时，Skill 先通过 SSH 检查服务器当前状态，清理可能的残留（半解压文件、已停止但未删除的容器），然后从头开始部署。

---

## 10. apps.json 数据结构定义

Skill 在本地 `~/.publish/apps.json` 中维护已部署应用记录：

```json
{
  "apps": [
    {
      "app_id": "app-001",
      "name": "my-express-app",
      "port": 31001,
      "url": "http://49.232.202.197:31001",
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
      "database_type": "none"
    },
    {
      "app_id": "app-002",
      "name": "fullstack-blog",
      "port": 31002,
      "url": "http://49.232.202.197:31002",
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
      "database_type": "postgresql"
    }
  ]
}
```

### 字段说明

| 字段 | 类型 | 说明 |
|------|------|------|
| `app_id` | string | 应用唯一标识，格式 `app-{序号}` |
| `name` | string | 应用名称（用户项目名） |
| `port` | number | 外部访问端口（Skill 分配） |
| `url` | string | 完整访问 URL |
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

> **状态同步**：apps.json 是本地记录，可能与服务器实际状态不同步。每次执行管理操作前，Skill 通过 SSH 查询 `docker ps` 以服务器实际状态为准进行校正。
