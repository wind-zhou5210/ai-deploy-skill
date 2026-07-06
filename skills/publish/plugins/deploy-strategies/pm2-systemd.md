# PM2 + systemd 部署策略

> 无 Docker 的 Node.js 应用部署策略。使用 PM2 进程管理器 + systemd 服务 + Nginx 反向代理，适用于不需要容器化的简单 Node.js 应用。

---

## 适用场景

- 服务器未安装 Docker 或无法使用 Docker
- 简单的 Node.js 应用，无需容器隔离
- 已有 PM2 管理经验的用户
- 需要更轻量级的部署方式

## 配置方式

在 `~/.publish/config.json` 中设置：

```json
{
  "deploy_strategy": "pm2-systemd"
}
```

## 前置条件

服务器需安装以下组件：

| 组件 | 用途 | 安装方式 |
|------|------|---------|
| Node.js | 运行时 | `nvm install 18` |
| PM2 | 进程管理 | `npm install -g pm2` |
| Nginx | 反向代理 | `sudo apt install nginx` |

> 与核心 Docker 策略不同，本策略直接在服务器宿主机上运行应用进程，不使用容器。

## 部署流程

```
步骤 1：项目分析（复用核心 analyzers.md）
    ↓
步骤 2：代码修复（复用核心 fixers.md）
    ↓
步骤 3：打包与上传
    ├─ 本地打包（排除 node_modules / .git / .publish_backup 等）
    └─ SCP 上传到 /home/deploy/apps/{app_id}/
    ↓
步骤 4：服务器端安装依赖
    ├─ cd /home/deploy/apps/{app_id}
    ├─ tar xzf {app_id}.tar.gz
    └─ npm install --production
    ↓
步骤 5：PM2 启动应用
    ├─ pm2 start {entry_file} --name {app_id}
    ├─ pm2 save（保存进程列表）
    └─ pm2 startup（设置开机自启）
    ↓
步骤 6：Nginx 反向代理配置
    ├─ 在 Nginx 配置中添加 location /app/{app_id}/
    ├─ proxy_pass 指向 127.0.0.1:{inner_port}
    └─ nginx -t && nginx -s reload
    ↓
步骤 7：健康检查
    └─ curl http://localhost:8080/app/{app_id}/
```

### 详细命令

**步骤 3-4：打包、上传、安装依赖：**

```bash
# 本地打包
tar czf /tmp/{app_id}.tar.gz \
  --exclude='node_modules' --exclude='.git' \
  --exclude='.publish_backup' --exclude='.env' --exclude='*.log' .

# 上传
scp -i ~/.ssh/publish_deploy_key -o UserKnownHostsFile=~/.publish/known_hosts \
  /tmp/{app_id}.tar.gz deploy@{host}:/home/deploy/apps/{app_id}/

# 服务器端解压并安装依赖
ssh -i ~/.ssh/publish_deploy_key -o UserKnownHostsFile=~/.publish/known_hosts \
  deploy@{host} "cd /home/deploy/apps/{app_id} && \
  tar xzf {app_id}.tar.gz && \
  npm install --production"
```

**步骤 5：PM2 启动：**

```bash
ssh -i ~/.ssh/publish_deploy_key -o UserKnownHostsFile=~/.publish/known_hosts \
  deploy@{host} "
    cd /home/deploy/apps/{app_id} && \
    PORT={inner_port} APP_PREFIX=/app/{app_id} \
    pm2 start {entry_file} --name {app_id} && \
    pm2 save
  "
```

**PM2 ecosystem 配置（可选，更规范）：**

```javascript
// ecosystem.config.js
module.exports = {
  apps: [{
    name: '{app_id}',
    script: '{entry_file}',
    env: {
      PORT: {inner_port},
      APP_PREFIX: '/app/{app_id}'
    },
    instances: 1,
    autorestart: true,
    max_memory_restart: '512M'
  }]
}
```

```bash
# 使用 ecosystem 配置启动
ssh deploy@{host} "cd /home/deploy/apps/{app_id} && pm2 start ecosystem.config.js && pm2 save"
```

**步骤 6：Nginx 反向代理：**

与核心策略不同，Nginx 运行在宿主机上（非容器），直接修改 Nginx 配置文件：

```bash
# 添加 location 块到 Nginx 配置
ssh deploy@{host} "
  cat >> /etc/nginx/conf.d/publish_apps.conf << 'EOF'

# --- {app_id}: {app_name} ---
location /app/{app_id}/ {
    proxy_pass http://127.0.0.1:{inner_port}/;
    proxy_set_header Host \$host;
    proxy_set_header X-Real-IP \$remote_addr;
    proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto \$scheme;
    proxy_http_version 1.1;
    proxy_set_header Upgrade \$http_upgrade;
    proxy_set_header Connection \"upgrade\";
}
EOF
  nginx -t && nginx -s reload
"
```

> **注意**：PM2 策略下 `proxy_pass` 使用 `127.0.0.1:{inner_port}` 而非容器名，因为应用运行在宿主机进程上。

## 健康检查

| 检查项 | 命令 |
|--------|------|
| PM2 进程状态 | `pm2 list \| grep {app_id}` |
| 端口监听 | `ss -tlnp \| grep {inner_port}` |
| HTTP 可达 | `curl -s -o /dev/null -w '%{http_code}' http://localhost:8080/app/{app_id}/` |

```bash
# 健康检查（重试 3 次，间隔 2 秒）
ssh deploy@{host} "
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

## 应用管理

| 命令 | 说明 | 执行方式 |
|------|------|---------|
| `/publish stop` | 停止应用 | `pm2 stop {app_id}` |
| `/publish restart` | 重启应用 | `pm2 restart {app_id}` |
| `/publish logs` | 查看日志 | `pm2 logs {app_id} --lines 100` |
| `/publish remove` | 删除应用 | `pm2 delete {app_id}` + 移除 Nginx location + `pm2 save` |
| `/publish list` | 列出应用 | `pm2 list` |

**删除应用完整流程：**

```bash
# 1. 停止并删除 PM2 进程
ssh deploy@{host} "pm2 delete {app_id} && pm2 save"

# 2. 移除 Nginx location 块
ssh deploy@{host} "
  sed -i '/# --- {app_id}:/,/^}/d' /etc/nginx/conf.d/publish_apps.conf && \
  nginx -t && nginx -s reload
"

# 3. 删除应用目录
ssh deploy@{host} "rm -rf /home/deploy/apps/{app_id}"
```

## 重新部署

```bash
# 1. 停止旧进程
ssh deploy@{host} "pm2 stop {app_id}"

# 2. 上传新代码
scp /tmp/{app_id}.tar.gz deploy@{host}:/home/deploy/apps/{app_id}/

# 3. 解压并安装新依赖
ssh deploy@{host} "cd /home/deploy/apps/{app_id} && tar xzf {app_id}.tar.gz && npm install --production"

# 4. 重启 PM2 进程（复用进程名）
ssh deploy@{host} "pm2 restart {app_id}"

# 5. Nginx 路由无需修改（端口和路径不变）
# 6. 健康检查
```

## URL 格式

```
http://{host}:8080/app/{app_id}/
```

与核心 Docker 策略的 URL 格式一致，用户无感知差异。

## 与核心 Docker 策略对比

| 对比项 | Docker 容器策略（核心） | PM2 + systemd 策略 |
|--------|----------------------|-------------------|
| 隔离性 | 容器级隔离 | 进程级隔离（共享宿主机内核） |
| 资源限制 | Docker 资源限制 | PM2 max_memory_restart |
| 安全加固 | --cap-drop ALL, no-new-privileges | 无内置安全加固 |
| 应用启动 | docker run | pm2 start |
| 反向代理 | Nginx 容器（publish-gateway） | 宿主机 Nginx |
| proxy_pass | 容器名 DNS 解析 | 127.0.0.1:{port} |
| 日志管理 | Docker json-file 驱动 | PM2 日志轮转 |

> **安全提示**：PM2 策略安全性低于 Docker 策略（无容器隔离、无 capabilities 限制）。仅适用于内网环境或受信任的服务器。
