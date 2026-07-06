# 部署执行详细命令

> 本文档定义 Deploy Executor 模块的 SSH 命令封装、文件传输、容器管理、网络初始化、Nginx 路由配置、配置验证和健康检查策略。Skill 通过 SSH 直连服务器，编排完整的部署流程。V4.1 新增自定义 Docker 网络、SCP + tee 配置写入和 5 步配置验证。V5.0 新增容器安全限制（pids-limit、no-new-privileges、cap-drop ALL）和 Nginx 安全增强配置（HTTPS、访问认证、限流）。

---

## 1. SSH 命令封装格式

### 1.1 基础命令格式

所有 SSH 操作通过统一格式执行，使用预置的 known_hosts 文件进行主机密钥验证：

```bash
# 基础 SSH 命令格式
ssh -i ~/.ssh/publish_deploy_key -o UserKnownHostsFile=~/.publish/known_hosts deploy@{host} "{command}"

# 简写（下文使用 SSH 表示完整命令）
SSH="ssh -i ~/.ssh/publish_deploy_key -o UserKnownHostsFile=~/.publish/known_hosts deploy@{host}"
SCP="scp -i ~/.ssh/publish_deploy_key -o UserKnownHostsFile=~/.publish/known_hosts"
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
$SCP /tmp/{app_id}.tar.gz \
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

## 5. 网络初始化（V4.1 新增）

### 5.1 创建自定义网络

V4.1 使用自定义 Docker 网络 `publish-net`，容器间通过容器名 DNS 解析通信，无需端口映射。

```bash
# 创建 publish-net 网络（已存在则跳过）
$SSH "docker network create publish-net 2>/dev/null || true"

# 确保 Nginx 网关已加入网络（已加入则跳过）
$SSH "docker network connect publish-net publish-gateway 2>/dev/null || true"
```

**说明：**
- `publish-net` 是用户自定义 bridge 网络，内置 DNS 解析器
- 容器名即可作为 hostname 访问，无需 IP 硬编码
- 网络创建和网关加入只需执行一次（首次部署时）
- 后续部署应用容器时通过 `--network publish-net` 自动加入

### 5.2 网络验证

```bash
# 验证网络是否存在
$SSH "docker network inspect publish-net --format '{{.Name}}'"

# 验证网关是否已加入
$SSH "docker inspect publish-gateway --format '{{range \$k, \$v := .NetworkSettings.Networks}}{{\$k}} {{end}}'"
# 预期输出包含：publish-net
```

### 5.3 为什么不再需要端口分配

| 对比项 | V4.0 | V4.1 |
|--------|------|------|
| 容器端口映射 | `-p 127.0.0.1:{port}:{inner_port}` | 无（不映射端口） |
| Nginx 访问方式 | `proxy_pass http://127.0.0.1:{port}/` | `proxy_pass http://{app_id}:{inner_port}/` |
| 端口分配步骤 | 需要（查询已用端口 + 分配） | 不需要 |
| 端口冲突风险 | 存在 | 消除 |
| 容器间通信 | 通过宿主机 127.0.0.1（失败） | 通过 publish-net 网络 DNS 解析（成功） |

> **注意**：apps.json 中仍保留 `port` 字段用于记录应用内部端口，但不再用于端口映射。

---

## 6. 容器启动命令

### 6.1 单容器应用

V4.1 关键变更：使用 `--network publish-net`，不再映射端口，注入 `APP_PREFIX` 环境变量。
V5.0 安全增强：增加 `--pids-limit`、`--security-opt no-new-privileges`、`--cap-drop ALL` 安全限制参数。

```bash
$SSH "
  docker run -d \
    --name {app_id} \
    --network publish-net \
    --restart unless-stopped \
    --memory=512m \
    --memory-swap=512m \
    --cpus=1.0 \
    --pids-limit=100 \
    --security-opt no-new-privileges \
    --cap-drop ALL \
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
| `--network` | `publish-net` | 加入自定义网络，支持容器名 DNS 解析（V4.1 新增） |
| `--restart` | `unless-stopped` | 除非手动停止，否则自动重启 |
| `--memory` | `512m` | 内存限制 |
| `--memory-swap` | `512m` | 交换空间限制（等于内存限制 = 禁用 swap） |
| `--cpus` | `1.0` | CPU 限制 |
| `--pids-limit` | `100` | 容器内最大进程数限制，防止 fork 炸弹 |
| `--security-opt` | `no-new-privileges` | 禁止容器内进程获取新权限 |
| `--cap-drop` | `ALL` | 移除所有 Linux capabilities，最小权限原则 |
| `--log-opt max-size` | `10m` | 单个日志文件最大 10MB |
| `--log-opt max-file` | `3` | 最多保留 3 个日志文件 |
| `-e PORT` | `{inner_port}` | 注入应用监听端口 |
| `-e APP_PREFIX` | `/app/{app_id}` | 注入路径前缀 |

> **V4.0 → V4.1 变更**：移除 `-p 127.0.0.1:{assigned_port}:{inner_port}`，改为 `--network publish-net`。容器间通信通过容器名 DNS 解析，不再需要端口映射。
>
> **V5.0 安全增强**：新增 `--pids-limit=100`（限制容器内进程数，防止 fork bomb）、`--security-opt no-new-privileges`（禁止 setuid 提权）、`--cap-drop ALL`（移除所有 Linux capabilities）。对于需要特定 capability 的应用（如绑定 1024 以下端口），可按需添加 `--cap-add NET_BIND_SERVICE`。如需进一步加固，可添加 `--read-only --tmpfs /tmp`（只读根文件系统 + 临时文件系统），但部分写入本地文件的应用可能不兼容。

#### 6.1.1 容器安全限制说明

容器启动命令中包含以下安全加固参数：

| 安全参数 | 值 | 作用说明 |
|---------|-----|----------|
| `--pids-limit` | `100` | 限制容器内最大进程数为 100，防止恶意进程通过 fork 炸弹耗尽宿主机资源 |
| `--security-opt no-new-privileges` | - | 禁止容器内进程通过 setuid/setgid 获取新权限，防止提权攻击 |
| `--cap-drop ALL` | `ALL` | 移除所有 Linux capabilities（如 CAP_NET_ADMIN、CAP_SYS_ADMIN 等），容器仅保留运行所需的最小权限 |
| `--memory` / `--memory-swap` | `512m` / `512m` | 限制容器内存使用量和 swap 使用量（两者相等等于禁用 swap），防止单个容器耗尽宿主机内存 |
| `--cpus` | `1.0` | 限制容器最大可用 CPU 核心数，防止单个容器抢占全部 CPU 资源 |
| `--log-opt max-size` / `max-file` | `10m` / `3` | 限制单个日志文件最大 10MB、最多保留 3 个文件，防止日志撑满磁盘 |
| `--restart unless-stopped` | - | 容器异常退出时自动重启，除非手动停止 |

> **安全设计原则**：默认采用最小权限策略——移除所有 capabilities、禁止提权、限制资源。如应用需要特定 capability（如绑定低于 1024 的端口），通过 `--cap-add` 单独添加所需权限。

### 6.2 docker compose 多容器应用

```bash
$SSH "
  cd /home/deploy/apps/{app_id} && \
  INNER_PORT={inner_port} APP_ID={app_id} \
  docker compose -p {app_id} up -d
"
```

**docker-compose.yml 中端口配置更新（V4.1）：**

```yaml
services:
  app:
    build: .
    networks:
      - publish-net
    environment:
      - PORT=${INNER_PORT}
      - APP_PREFIX=/app/${APP_ID}
      - DATABASE_URL=postgresql://appuser:apppass@db:5432/appdb
    depends_on:
      db:
        condition: service_healthy
    restart: unless-stopped
    deploy:
      resources:
        limits:
          memory: 512M
          cpus: "1.0"
    pids_limit: 100
    security_opt:
      - no-new-privileges
    cap_drop:
      - ALL
    logging:
      driver: json-file
      options:
        max-size: "10m"
        max-file: "3"

  db:
    image: {registry}/postgres:16-alpine
    networks:
      - publish-net
    environment:
      - POSTGRES_USER=appuser
      - POSTGRES_PASSWORD=apppass
      - POSTGRES_DB=appdb
    volumes:
      - db_data:/var/lib/postgresql/data
    restart: unless-stopped
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U appuser -d appdb"]
      interval: 5s
      timeout: 3s
      retries: 5

networks:
  publish-net:
    external: true

volumes:
  db_data:
```

**关键说明：**
- `INNER_PORT` 和 `APP_ID` 由 Skill 在 `docker compose` 启动时注入
- 应用容器和数据库容器均加入 `publish-net` 外部网络（V4.1 变更）
- 不再映射端口到宿主机，Nginx 通过容器名访问应用（V4.1 变更）
- `APP_PREFIX` 注入路径前缀环境变量
- 数据库使用健康检查，确保 `app` 容器在数据库就绪后才启动
- 数据卷 `db_data` 持久化数据库数据
- V5.0 安全增强：`app` 容器增加 `pids_limit`、`security_opt`、`cap_drop` 安全限制（同 `docker run`）
- **安全加固**：应用容器配置 `pids_limit`、`security_opt: no-new-privileges`、`cap_drop: ALL`（与单容器模式一致）

---

## 7. Nginx 路由配置管理

### 7.1 追加应用路由（SCP + tee 方式）

V4.1 关键变更：使用 SCP 上传完整配置文件 + `docker exec tee` 写入容器内 bind mount 文件，避免 `sed -i` 破坏 inode。

```bash
# 1. 备份当前配置
$SSH "cp /home/deploy/nginx/conf.d/publish_apps.conf /home/deploy/nginx/conf.d/publish_apps.conf.bak"

# 2. 读取当前配置内容
CURRENT_CONF=$($SSH "cat /home/deploy/nginx/conf.d/publish_apps.conf")

# 3. 追加新 location 块（proxy_pass 使用容器名）
NEW_CONF="${CURRENT_CONF}

# --- {app_id}: {app_name} ---
location /app/{app_id}/ {
    proxy_pass http://{app_id}:{inner_port}/;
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
}"

# 4. 上传到服务器临时文件
echo "$NEW_CONF" | $SSH "cat > /tmp/publish_apps_new.conf"

# 5. 通过 tee 写入容器内 bind mount 文件（安全，不破坏 inode）
$SSH "docker exec -i publish-gateway tee /usr/local/nginx/conf.d/publish_apps.conf < /tmp/publish_apps_new.conf > /dev/null"

# 6. 同步更新宿主机文件（供下次读取）
$SSH "cp /tmp/publish_apps_new.conf /home/deploy/nginx/conf.d/publish_apps.conf"

# 7. 验证并重载 Nginx
$SSH "docker exec publish-gateway nginx -t && docker exec publish-gateway nginx -s reload"
```

**路径说明：**
- 宿主机路径：`/home/deploy/nginx/conf.d/publish_apps.conf`
- 容器内路径：`/usr/local/nginx/conf.d/publish_apps.conf`（通过 Docker volume 挂载）
- `proxy_pass` 结尾的 `/` 表示剥离路径前缀后转发
- `proxy_pass` 使用容器名 `{app_id}` 而非 `127.0.0.1:{port}`（V4.1 变更）

**为什么使用 tee 而非 sed -i：**

| 操作方式 | 是否安全 | 原因 |
|---------|---------|------|
| `sed -i` | 危险 | 创建新文件 + 重命名，inode 变更，破坏 bind mount |
| `cat >>`（heredoc 追加） | 不安全 | PowerShell 解析 `>` 和 `$` 报错 |
| `docker cp` | 失败 | 尝试 unlink bind mount 文件，报 `device or resource busy` |
| `tee`（docker exec -i） | **安全** | 打开现有文件描述符写入，不改变 inode |
| 停止容器→写入→启动 | 最可靠 | 重建 bind mount（回退方案） |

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
# 回滚后需通过 tee 重新写入容器
$SSH "docker exec -i publish-gateway tee /usr/local/nginx/conf.d/publish_apps.conf < /home/deploy/nginx/conf.d/publish_apps.conf > /dev/null"
$SSH "docker exec publish-gateway nginx -s reload"
```

### 7.3 配置备份

每次修改 `publish_apps.conf` 前，先备份：

```bash
# 修改前备份
$SSH "cp /home/deploy/nginx/conf.d/publish_apps.conf /home/deploy/nginx/conf.d/publish_apps.conf.bak"
```

### 7.4 删除应用路由（SCP + tee 方式）

V4.1 变更：删除 location 块改为生成完整配置文件 + tee 写入，替代 `sed -i`。

```bash
# 1. 读取当前配置
CURRENT_CONF=$($SSH "cat /home/deploy/nginx/conf.d/publish_apps.conf")

# 2. 移除指定 app_id 的 location 块（通过 grep -v 过滤注释行和 location 块内内容）
# 使用 awk 精确删除从注释行到 } 结束的整个块
NEW_CONF=$(echo "$CURRENT_CONF" | awk '
  /^# --- {app_id}:/ { skip=1; next }
  skip && /^}/ { skip=0; next }
  !skip { print }
')

# 3. 上传到服务器临时文件
echo "$NEW_CONF" | $SSH "cat > /tmp/publish_apps_new.conf"

# 4. 通过 tee 写入容器内 bind mount 文件
$SSH "docker exec -i publish-gateway tee /usr/local/nginx/conf.d/publish_apps.conf < /tmp/publish_apps_new.conf > /dev/null"

# 5. 同步更新宿主机文件
$SSH "cp /tmp/publish_apps_new.conf /home/deploy/nginx/conf.d/publish_apps.conf"

# 6. 验证并重载
$SSH "docker exec publish-gateway nginx -t && docker exec publish-gateway nginx -s reload"
```

**说明：** awk 匹配从注释行 `# --- {app_id}:` 到 `}` 结束的整个 location 块并删除。使用 tee 写入而非 `sed -i`，避免破坏 bind mount inode。

### 7.5 失败回退方案

如果 tee 写入失败（如容器未运行），使用停止容器→写入→启动方案：

```bash
# 回退方案：停止容器 → 直接写入宿主机文件 → 启动容器
$SSH "docker stop publish-gateway"
$SCP /tmp/publish_apps_new.conf deploy@{host}:/home/deploy/nginx/conf.d/publish_apps.conf
$SSH "docker start publish-gateway && sleep 2"
```

原理：停止容器释放 bind mount，`cp` 写入新内容到宿主机文件，启动容器时 Docker 重新建立 bind mount。

### 7.6 查看 Nginx 路由列表

```bash
# 查看当前所有应用路由（宿主机文件）
$SSH "cat /home/deploy/nginx/conf.d/publish_apps.conf"

# 查看容器内实际加载的配置（验证一致性）
$SSH "docker exec publish-gateway cat /usr/local/nginx/conf.d/publish_apps.conf"

# 查看 Nginx 完整生效配置
$SSH "docker exec publish-gateway nginx -T 2>&1 | grep -A 15 'publish_apps'"
```

### 7.7 Nginx 安全增强配置（V5.0 新增，可选）

以下安全增强配置均为可选项，按需启用。默认部署不包含这些配置。

#### a) HTTPS 支持（可选）

如需 HTTPS，在 Nginx 网关配置中增加 SSL server 块：

```nginx
# HTTPS 配置（需域名和证书）
server {
    listen 443 ssl;
    server_name your-domain.com;
    
    ssl_certificate /etc/nginx/ssl/cert.pem;
    ssl_certificate_key /etc/nginx/ssl/key.pem;
    
    # ... 其他配置同 HTTP
}
```

证书获取方式：
- Let's Encrypt（免费）：`certbot certonly --standalone -d your-domain.com`
- 自签名（测试用）：`openssl req -x509 -newkey rsa:2048 -keyout key.pem -out cert.pem -days 365 -nodes`

> **注意**：使用 HTTPS 时，需将证书文件挂载到 `publish-gateway` 容器中，并在启动网关时映射 443 端口。

#### b) 访问认证（可选）

如需为应用添加访问认证（Basic Auth）：

```nginx
location /app/{app_id}/ {
    auth_basic "Restricted";
    auth_basic_user_file /etc/nginx/.htpasswd;
    proxy_pass http://{app_id}:{inner_port}/;
    # ... 其他 proxy 配置
}
```

生成密码文件：

```bash
htpasswd -c /etc/nginx/.htpasswd username
```

> **注意**：`.htpasswd` 文件需挂载到 `publish-gateway` 容器中。可使用 `docker cp` 或 bind mount 方式挂载。

#### c) 限流配置

在 Nginx 网关的主配置（`nginx.conf` 的 `http` 块）中增加限流区域定义：

```nginx
limit_req_zone $binary_remote_addr zone=publish:10m rate=10r/s;
```

在应用的 location 中使用限流：

```nginx
location /app/{app_id}/ {
    limit_req zone=publish burst=20 nodelay;
    proxy_pass http://{app_id}:{inner_port}/;
    # ... 其他 proxy 配置
}
```

**限流参数说明：**
- `rate=10r/s`：每秒最多 10 个请求
- `burst=20`：允许突发 20 个请求排队
- `nodelay`：突发请求立即处理（不延迟）

> **注意**：限流区域定义需放在 `nginx.conf` 的 `http` 块中（而非 `conf.d/` 下的应用配置文件），修改后需重载 Nginx。

---

## 8. 配置验证（V4.1 新增）

Nginx 配置写入后，执行 5 步验证确保配置正确生效：

### 8.1 验证步骤

```bash
# 步骤 1: 验证容器内配置内容与宿主机一致
HOST_CONTENT=$($SSH "cat /home/deploy/nginx/conf.d/publish_apps.conf")
CONTAINER_CONTENT=$($SSH "docker exec publish-gateway cat /usr/local/nginx/conf.d/publish_apps.conf")

if [ "$HOST_CONTENT" != "$CONTAINER_CONTENT" ]; then
    echo "WARN: bind mount 内容不一致，执行容器重启修复..."
    $SSH "docker stop publish-gateway && docker start publish-gateway && sleep 2"
    # 重新验证
    CONTAINER_CONTENT=$($SSH "docker exec publish-gateway cat /usr/local/nginx/conf.d/publish_apps.conf")
    if [ "$HOST_CONTENT" != "$CONTAINER_CONTENT" ]; then
        echo "ERROR: 容器重启后仍不一致，需人工排查"
        exit 1
    fi
fi
echo "✅ 步骤 1: 配置内容一致性验证通过"

# 步骤 2: 验证 Nginx 配置语法
NGINX_TEST=$($SSH "docker exec publish-gateway nginx -t 2>&1")
if echo "$NGINX_TEST" | grep -q "test is successful"; then
    echo "✅ 步骤 2: Nginx 配置语法验证通过"
else
    echo "❌ 步骤 2: Nginx 配置语法错误，回滚配置文件"
    $SSH "cp /home/deploy/nginx/conf.d/publish_apps.conf.bak /home/deploy/nginx/conf.d/publish_apps.conf"
    $SSH "docker exec -i publish-gateway tee /usr/local/nginx/conf.d/publish_apps.conf < /home/deploy/nginx/conf.d/publish_apps.conf > /dev/null"
    $SSH "docker exec publish-gateway nginx -s reload"
    exit 1
fi

# 步骤 3: 验证容器间 DNS 解析
DNS_RESULT=$($SSH "docker exec publish-gateway getent hosts {app_id}")
if [ -n "$DNS_RESULT" ]; then
    echo "✅ 步骤 3: DNS 解析验证通过 - $DNS_RESULT"
else
    echo "⚠ 步骤 3: DNS 解析失败，检查网络连接..."
    $SSH "docker network connect publish-net {app_id} 2>/dev/null || true"
    sleep 2
    DNS_RESULT=$($SSH "docker exec publish-gateway getent hosts {app_id}")
    if [ -n "$DNS_RESULT" ]; then
        echo "✅ 步骤 3: DNS 解析修复成功 - $DNS_RESULT"
    else
        echo "❌ 步骤 3: DNS 解析仍然失败，请检查容器状态和网络"
        exit 1
    fi
fi

# 步骤 4: 验证容器间连通性
HTTP_CODE=$($SSH "docker exec publish-gateway curl -s -o /dev/null -w '%{http_code}' http://{app_id}:{inner_port}/ 2>/dev/null")
if [ "$HTTP_CODE" = "200" ] || [ "$HTTP_CODE" = "301" ] || [ "$HTTP_CODE" = "302" ]; then
    echo "✅ 步骤 4: 容器间连通性验证通过 - HTTP $HTTP_CODE"
else
    echo "❌ 步骤 4: 容器间连通性失败 - HTTP $HTTP_CODE"
    $SSH "docker inspect --format '{{.State.Running}}' {app_id}"
    $SSH "docker logs --tail 20 {app_id}"
    exit 1
fi

# 步骤 5: 通过网关路径健康检查
GATEWAY_CODE=$($SSH "curl -s -o /dev/null -w '%{http_code}' http://localhost:8080/app/{app_id}/ 2>/dev/null")
if [ "$GATEWAY_CODE" = "200" ] || [ "$GATEWAY_CODE" = "301" ] || [ "$GATEWAY_CODE" = "302" ]; then
    echo "✅ 步骤 5: 网关路径健康检查通过 - HTTP $GATEWAY_CODE"
else
    echo "❌ 步骤 5: 网关路径访问失败 - HTTP $GATEWAY_CODE"
    echo "可能原因: Nginx reload 未生效，尝试重新 reload..."
    $SSH "docker exec publish-gateway nginx -s reload"
    sleep 2
    GATEWAY_CODE=$($SSH "curl -s -o /dev/null -w '%{http_code}' http://localhost:8080/app/{app_id}/ 2>/dev/null")
    if [ "$GATEWAY_CODE" = "200" ] || [ "$GATEWAY_CODE" = "301" ] || [ "$GATEWAY_CODE" = "302" ]; then
        echo "✅ 步骤 5: 网关路径健康检查重试通过 - HTTP $GATEWAY_CODE"
    else
        echo "❌ 步骤 5: 网关路径访问仍然失败"
        exit 1
    fi
fi

echo "🎉 全部 5 步验证通过"
```

### 8.2 验证失败处理流程

```
步骤 1 失败（配置不一致）
  → 自动重启网关容器
  → 重新验证

步骤 2 失败（语法错误）
  → 回滚配置文件（从 .bak 恢复）
  → 重新 tee 写入 + reload
  → 终止部署，提示用户

步骤 3 失败（DNS 解析失败）
  → 检查容器是否加入 publish-net
  → docker network connect 重试
  → 终止部署，提示用户

步骤 4 失败（容器间不通）
  → 检查应用容器状态
  → 读取容器日志
  → 终止部署，保留容器供排查

步骤 5 失败（网关路径不通）
  → 重新 nginx -s reload
  → 重试 1 次
  → 终止部署，提示用户
```

---

## 9. 健康检查策略

### 9.1 检查策略选择

V4.1 中健康检查通过 Nginx 路径访问（验证通过网关访问应用）：

| 应用类型 | 检查方式 | 命令 |
|---------|---------|------|
| HTTP 服务（Express/FastAPI/Next.js） | 通过 Nginx 路径 | `curl -s -o /dev/null -w '%{http_code}' http://localhost:8080/app/{app_id}/` |
| WebSocket / TCP 服务 | 通过容器名访问 | `docker exec publish-gateway curl -s http://{app_id}:{inner_port}/` |
| 无 HTTP 入口的后台任务 | 容器状态 | `docker inspect --format '{{.State.Running}}' {app_id}` |

### 9.2 健康检查命令（通过 Nginx）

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
# WebSocket / TCP 服务健康检查（通过容器名访问）
$SSH "
  for i in 1 2 3; do
    status=\$(docker exec publish-gateway curl -s -o /dev/null -w '%{http_code}' http://{app_id}:{inner_port}/ 2>/dev/null)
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
# 容器状态检查（无 HTTP 入口）
$SSH "docker inspect --format '{{.State.Running}}' {app_id}"
```

### 9.3 健康检查结果处理

```
健康检查通过
  ↓
AI: "✅ 部署成功！访问地址：http://{host}:8080/app/{app_id}/"

健康检查失败
  ↓
1. 获取容器日志：
   $SSH "docker logs --tail 50 {app_id}"
2. 检查 Nginx 路由是否正确：
   $SSH "docker exec publish-gateway cat /usr/local/nginx/conf.d/publish_apps.conf | grep {app_id}"
3. 检查容器是否正常运行：
   $SSH "docker inspect --format '{{.State.Running}}' {app_id}"
4. 检查 DNS 解析：
   $SSH "docker exec publish-gateway getent hosts {app_id}"
5. AI 分析日志，用自然语言解释问题
6. 保留容器供排查
7. 提示用户查看日志和修复建议
```

---

## 10. 应用管理命令

管理命令需区分单容器应用和 docker compose 多容器应用。Skill 在 apps.json 中通过 `deploy_mode` 字段记录部署模式。所有 SSH 命令使用完整格式。

### 10.1 单容器应用（deploy_mode: "single"）

```bash
# 停止应用
$SSH "docker stop {app_id}"

# 重启应用
$SSH "docker restart {app_id}"

# 删除应用（需用户确认）
$SSH "docker stop {app_id} && docker rm {app_id}"

# 断开网络连接（删除应用时同步执行）
$SSH "docker network disconnect publish-net {app_id} 2>/dev/null || true"

# 删除 Nginx 路由（删除应用时同步执行，使用 tee 方式）
# 见 7.4 节：生成完整配置文件 + SCP 上传 + tee 写入

# 查看日志（最近 100 行）
$SSH "docker logs --tail 100 {app_id}"

# 实时跟踪日志
$SSH "docker logs -f --tail 50 {app_id}"
```

### 10.2 docker compose 多容器应用（deploy_mode: "compose"）

```bash
# 停止应用（含数据库容器）
$SSH "cd /home/deploy/apps/{app_id} && docker compose -p {app_id} stop"

# 重启应用（含数据库容器）
$SSH "cd /home/deploy/apps/{app_id} && docker compose -p {app_id} restart"

# 删除应用（含数据库容器和数据卷 + Nginx 路由 + 断开网络）
$SSH "cd /home/deploy/apps/{app_id} && docker compose -p {app_id} down -v"
# 删除 Nginx 路由（见 7.4 节：tee 方式）

# 查看日志（应用容器）
$SSH "cd /home/deploy/apps/{app_id} && docker compose -p {app_id} logs --tail 100 app"

# 查看日志（数据库容器）
$SSH "cd /home/deploy/apps/{app_id} && docker compose -p {app_id} logs --tail 100 db"
```

### 10.3 通用命令

```bash
# 查看所有已部署应用（以服务器实际状态为准，校正本地 apps.json）
$SSH "docker ps --filter 'name=app-' --format '{{.Names}}\t{{.Status}}'"

# 查看网络中的容器
$SSH "docker network inspect publish-net --format '{{range .Containers}}{{.Name}} {{end}}'"

# 查看 Nginx 路由列表（宿主机文件）
$SSH "cat /home/deploy/nginx/conf.d/publish_apps.conf"

# 查看容器内实际加载的配置（验证一致性）
$SSH "docker exec publish-gateway cat /usr/local/nginx/conf.d/publish_apps.conf"
```

> **状态同步机制**：每次执行管理命令前，Skill 先通过 SSH 查询服务器实际容器状态，以服务器为准校正本地 apps.json。避免本地记录与服务器状态不同步（如容器被管理员手动删除）。

---

## 11. 重新部署流程（覆盖式更新）

当用户对已部署的项目再次执行 `/publish` 时，采用覆盖式更新。V4.1 中容器名不变，Nginx 路由无需修改（proxy_pass 通过容器名自动解析到新容器）。V5.0 新增容器安全限制参数（--pids-limit、--security-opt、--cap-drop）。

```
重新部署流程：
1. 查本地 apps.json → 获取原容器名、路径前缀、部署模式
2. SSH: docker stop {容器名}               ← 停止旧容器
3. SCP: 上传新代码
4. SSH: tar xzf + docker build -t {app_id}:latest  ← 构建新镜像
5. SSH: docker run -d --name {app_id} --network publish-net ...  ← 启动新容器（复用原容器名）
6. Nginx 路由无需修改（容器名不变，proxy_pass 自动解析）
7. 配置验证（见第 8 节）
8. 健康检查（通过 Nginx 路径）
   ├─ 通过 → docker rm {旧容器名}，更新 apps.json 版本号 (v1 → v2)
   └─ 失败 → 保留新容器供排查，提示用户查看日志
```

**具体命令：**

```bash
# 步骤 1: 停止旧容器
$SSH "docker stop {app_id}"

# 步骤 2: 上传新代码
$SCP /tmp/{app_id}.tar.gz deploy@{host}:/home/deploy/apps/{app_id}/

# 步骤 3: 解压并构建新镜像
$SSH "cd /home/deploy/apps/{app_id} && tar xzf {app_id}.tar.gz && docker build -t {app_id}:latest ."

# 步骤 4: 启动新容器（复用原容器名，加入 publish-net 网络）
$SSH "
  docker run -d \
    --name {app_id} \
    --network publish-net \
    --restart unless-stopped \
    --memory=512m --memory-swap=512m --cpus=1.0 \
    --pids-limit=100 \
    --security-opt no-new-privileges \
    --cap-drop ALL \
    --log-opt max-size=10m --log-opt max-file=3 \
    -e PORT={inner_port} \
    -e APP_PREFIX=/app/{app_id} \
    {app_id}:latest
"

# 步骤 5: Nginx 路由无需修改（容器名不变，proxy_pass 自动解析到新容器）
# 如需验证路由是否正确：
$SSH "docker exec publish-gateway cat /usr/local/nginx/conf.d/publish_apps.conf | grep {app_id}"

# 步骤 6: 配置验证（见第 8 节）
# 步骤 7: 健康检查（通过 Nginx 路径，见第 9 节）

# 步骤 8a: 健康检查通过 → 清理旧容器（如果旧容器名被占用，先 rm）
$SSH "docker rm {app_id}_old 2>/dev/null; true"

# 步骤 8b: 更新 apps.json 版本号
# Skill 在本地更新 apps.json 中该应用的 version 字段
```

> **MVP 不包含自动回滚**：如果新版本启动失败，容器保留供排查，用户可手动处理或重新部署。自动回滚能力留到 V2 版本。

> **部署幂等性**：重新执行 `/publish` 时，Skill 先通过 SSH 检查服务器当前状态，清理可能的残留（半解压文件、已停止但未删除的容器），然后从头开始部署。

---

## 12. apps.json 数据结构定义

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
| `port` | number | 内部端口（仅记录用，V4.1 不再使用端口映射） |
| `path` | string | Nginx 路径前缀，格式 `/app/{app_id}/` |
| `url` | string | 完整访问 URL，格式 `http://{host}:{nginx_port}/app/{app_id}/` |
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
| `needs_path_fix` | boolean | 是否需要路径前缀修复 |
| `path_fix_strategy` | string | 路径修复策略：`relative_path` / `basePath` / `router_base` / `vite_base` / `APP_PREFIX` / `none` |

> **状态同步**：apps.json 是本地记录，可能与服务器实际状态不同步。每次执行管理操作前，Skill 通过 SSH 查询 `docker ps` 和 Nginx 路由配置，以服务器实际状态为准进行校正。
