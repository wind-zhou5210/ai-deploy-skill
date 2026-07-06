# 常见问题排查

本文档汇总 Publish Skill 使用过程中常见问题的排查方法和解决方案。

---

## 1. SSH 连接失败排查

### 症状

部署时报错 `SSH connection failed` 或 `Permission denied (publickey)`。

### 排查步骤

### 1.1 检查网络连通性

```bash
# 测试服务器是否可达
ping <服务器IP>

# 测试 SSH 端口是否开放
telnet <服务器IP> 22
# 或
nc -zv <服务器IP> 22
```

### 1.2 检查 SSH 密钥

```bash
# 确认私钥文件存在且权限正确
ls -la ~/.ssh/publish_deploy_key
# 权限应为 -rw------- (600)

# 手动测试 SSH 连接
ssh -i ~/.ssh/publish_deploy_key deploy@<服务器IP> "echo connected"
```

### 1.3 检查服务器端 SSH 配置

```bash
# 在服务器上检查 authorized_keys
ssh root@<服务器IP> "cat /home/deploy/.ssh/authorized_keys"

# 检查 sshd 配置
ssh root@<服务器IP> "grep -E '^(AllowUsers|PermitRootLogin|PasswordAuthentication|PubkeyAuthentication)' /etc/ssh/sshd_config"

# 检查 sshd 服务状态
ssh root@<服务器IP> "systemctl status sshd"
```

### 1.4 常见原因

| 原因 | 解决方案 |
|------|---------|
| 私钥权限不正确 | `chmod 600 ~/.ssh/publish_deploy_key` |
| 公钥未配置到服务器 | 重新运行 `setup_server.sh --pubkey-file ~/.ssh/publish_deploy_key.pub` |
| deploy 用户不在 AllowUsers 中 | 使用 `--keep-users` 参数重新运行 setup_server.sh |
| SSH 端口被防火墙拦截 | `firewall-cmd --add-port=22/tcp --permanent && firewall-cmd --reload` |
| known_hosts 不匹配 | 重新执行 `ssh-keyscan -t ed25519 <IP> > ~/.publish/known_hosts` |
| fail2ban 封禁了 IP | 在服务器上执行 `fail2ban-client set sshd unbanip <你的IP>` |

### 1.5 fail2ban 封禁排查

如果 SSH 连接频繁被重置，可能是 fail2ban 封禁了你的 IP：

```bash
# 在服务器上检查封禁列表
ssh root@<服务器IP> "fail2ban-client status sshd"

# 解封 IP
ssh root@<服务器IP> "fail2ban-client set sshd unbanip <你的IP>"
```

> **注意**：`ssh-keyscan` 等批量探测操作可能触发 fail2ban，建议在配置 known_hosts 后将本地 IP 加入白名单。

---

## 2. Docker 构建失败排查

### 症状

部署时报错 `docker build failed` 或构建过程中出现错误。

### 排查步骤

### 2.1 获取完整构建日志

```bash
# SSH 到服务器手动构建，获取完整日志
ssh -i ~/.ssh/publish_deploy_key deploy@<服务器IP> \
  "cd /home/deploy/apps/{app_id} && docker build -t {app_id}:latest . 2>&1"
```

### 2.2 常见构建失败原因

| 错误信息 | 原因 | 解决方案 |
|---------|------|---------|
| `npm ERR: command not found` | Node.js 镜像不可用 | 检查 `images.node.image` 配置或使用本地构建降级策略 |
| `error: could not find Cargo.toml` | 项目结构不正确 | 确认打包时包含了项目根目录文件 |
| `pip install failed` | Python 依赖安装失败 | 检查 requirements.txt 中的依赖版本兼容性 |
| `COPY failed: file not found` | 文件路径不正确 | 检查 .dockerignore 是否排除了必要文件 |
| `network timed out` | 镜像拉取超时 | 检查网络或配置私有镜像仓库 |
| `no space left on device` | 磁盘空间不足 | 清理旧镜像：`docker system prune -a` |

### 2.3 镜像拉取失败

```bash
# 检查镜像是否可拉取
ssh -i ~/.ssh/publish_deploy_key deploy@<服务器IP> \
  "docker pull {images.node.image}"

# 检查私有仓库登录状态
ssh -i ~/.ssh/publish_deploy_key deploy@<服务器IP> \
  "docker login {registry.prefix} 2>&1"
```

### 2.4 原生模块编译失败

如果项目依赖 `sharp`、`canvas`、`node-gyp` 等原生模块，alpine 镜像可能缺少编译工具：

```bash
# 错误信息示例
# npm ERR! gyp ERR! find Python Python is not set from command line
# npm ERR! gyp ERR! find Python checking for Python executable "python3"
```

**解决方案**：AI 会自动检测原生模块依赖并切换到 `slim_variant` 镜像（`node:18-slim`）。如果仍有问题，在 Dockerfile 中添加编译工具：

```dockerfile
RUN apt-get update && apt-get install -y python3 make g++ && rm -rf /var/lib/apt/lists/*
```

---

## 3. Nginx 502 排查

### 症状

部署成功但访问应用返回 `502 Bad Gateway`。

### 排查步骤

### 3.1 检查应用容器状态

```bash
# 检查容器是否在运行
ssh -i ~/.ssh/publish_deploy_key deploy@<服务器IP> \
  "docker ps --filter 'name={app_id}'"

# 检查容器日志
ssh -i ~/.ssh/publish_deploy_key deploy@<服务器IP> \
  "docker logs --tail 50 {app_id}"
```

### 3.2 检查容器间网络连通性

```bash
# 检查容器是否在 publish-net 网络中
ssh -i ~/.ssh/publish_deploy_key deploy@<服务器IP> \
  "docker network inspect publish-net --format '{{range .Containers}}{{.Name}} {{end}}'"

# 检查 DNS 解析
ssh -i ~/.ssh/publish_deploy_key deploy@<服务器IP> \
  "docker exec publish-gateway getent hosts {app_id}"

# 测试容器间连通性
ssh -i ~/.ssh/publish_deploy_key deploy@<服务器IP> \
  "docker exec publish-gateway curl -s -o /dev/null -w '%{http_code}' http://{app_id}:{inner_port}/"
```

### 3.3 检查 Nginx 配置

```bash
# 查看 Nginx 路由配置
ssh -i ~/.ssh/publish_deploy_key deploy@<服务器IP> \
  "docker exec publish-gateway cat /usr/local/nginx/conf.d/publish_apps.conf | grep -A 15 {app_id}"

# 验证 Nginx 配置语法
ssh -i ~/.ssh/publish_deploy_key deploy@<服务器IP> \
  "docker exec publish-gateway nginx -t"

# 重载 Nginx
ssh -i ~/.ssh/publish_deploy_key deploy@<服务器IP> \
  "docker exec publish-gateway nginx -s reload"
```

### 3.4 常见 502 原因

| 原因 | 排查方法 | 解决方案 |
|------|---------|---------|
| 应用容器未启动 | `docker ps` 查看容器状态 | 检查容器日志，修复启动错误 |
| 容器未加入 publish-net 网络 | `docker network inspect publish-net` | `docker network connect publish-net {app_id}` |
| 应用监听端口不正确 | `docker logs {app_id}` 查看实际端口 | 检查 PORT 环境变量是否注入 |
| 应用启动慢 | 等待几秒后重试 | 健康检查会自动重试 3 次 |
| Nginx 配置未重载 | `docker exec publish-gateway nginx -s reload` | 手动重载 Nginx |
| 容器内部崩溃 | `docker logs {app_id}` | 修复应用代码错误 |

### 3.5 502 快速修复

```bash
# 1. 确认容器在运行
ssh deploy@<host> "docker restart {app_id} && sleep 3"

# 2. 确认网络连接
ssh deploy@<host> "docker network connect publish-net {app_id} 2>/dev/null || true"

# 3. 重载 Nginx
ssh deploy@<host> "docker exec publish-gateway nginx -s reload"

# 4. 测试访问
ssh deploy@<host> "curl -s -o /dev/null -w '%{http_code}' http://localhost:8080/app/{app_id}/"
```

---

## 4. 镜像拉取失败排查

### 症状

Docker 构建时报错 `manifest not found` 或 `pull access denied`。

### 排查步骤

### 4.1 检查镜像名和仓库配置

```bash
# 检查配置中的镜像名
cat ~/.publish/config.json | grep -A 5 "images"

# 手动拉取测试
ssh deploy@<服务器IP> "docker pull {registry.prefix}/{images.node.image}"
```

### 4.2 检查仓库登录状态

```bash
# 查看当前登录状态
ssh deploy@<服务器IP> "cat ~/.docker/config.json"

# 重新登录私有仓库
ssh deploy@<服务器IP> "docker login {registry.prefix}"
```

### 4.3 常见原因

| 原因 | 解决方案 |
|------|---------|
| 镜像名拼写错误 | 检查 `images.*.image` 配置 |
| 未登录私有仓库 | `docker login {registry.prefix}` |
| 仓库地址不可达 | 检查网络和 DNS 解析 |
| 镜像不存在于仓库 | 确认镜像已推送到仓库 |
| 仓库证书不受信任 | 配置 Docker insecure-registries 或添加 CA 证书 |

### 4.4 配置 insecure-registries（HTTP 仓库）

如果私有仓库使用 HTTP（无 TLS），需配置 Docker：

```bash
# 在服务器上编辑 /etc/docker/daemon.json
ssh root@<服务器IP> 'cat > /etc/docker/daemon.json << EOF
{
  "insecure-registries": ["harbor.example.com:5000"],
  "log-driver": "json-file",
  "log-opts": { "max-size": "10m", "max-file": "3" }
}
EOF
systemctl restart docker'
```

---

## 5. bind mount inode 问题

### 症状

Nginx 配置写入时报错 `device or resource busy`，或 Nginx 容器内配置不更新。

### 原因

Docker bind mount 文件的 inode 与写入方式不兼容：

| 操作方式 | 是否安全 | 原因 |
|---------|---------|------|
| `sed -i` | 危险 | 创建新文件 + 重命名，inode 变更，破坏 bind mount |
| `docker cp` | 失败 | 尝试 unlink bind mount 文件，报 `device or resource busy` |
| `tee`（docker exec -i） | 安全 | 打开现有文件描述符写入，不改变 inode |
| 停止容器→写入→启动 | 最可靠 | 重建 bind mount |

### 排查步骤

```bash
# 1. 检查宿主机和容器内配置是否一致
HOST_CONF=$(ssh deploy@<host> "cat /home/deploy/nginx/conf.d/publish_apps.conf")
CONTAINER_CONF=$(ssh deploy@<host> "docker exec publish-gateway cat /usr/local/nginx/conf.d/publish_apps.conf")

if [ "$HOST_CONF" != "$CONTAINER_CONF" ]; then
    echo "配置不一致！需要修复 bind mount"
fi

# 2. 修复方法：重启网关容器重建 bind mount
ssh deploy@<host> "docker stop publish-gateway && docker start publish-gateway && sleep 2"
```

### 预防措施

Publish Skill V4.1+ 默认使用 SCP + `docker exec tee` 方式写入 Nginx 配置，避免 inode 问题。如果仍遇到问题，使用回退方案：

```bash
# 回退方案：停止容器 → 直接写入 → 启动容器
ssh deploy@<host> "docker stop publish-gateway"
scp /tmp/publish_apps_new.conf deploy@<host>:/home/deploy/nginx/conf.d/publish_apps.conf
ssh deploy@<host> "docker start publish-gateway && sleep 2"
```

---

## 6. 路径前缀冲突排查

### 症状

部署成功但页面样式丢失、资源 404、API 请求失败。

### 原因

应用部署在 Nginx 路径前缀 `/app/{app_id}/` 下，但应用代码中使用了绝对路径引用资源。

### 排查步骤

### 6.1 检查浏览器控制台 404 错误

打开浏览器开发者工具（F12）→ Network 标签，查看哪些资源返回 404：

- 如果 404 路径为 `/style.css`（无前缀）→ 路径前缀未注入
- 如果 404 路径为 `/app/{app_id}/style.css` 但仍 404 → 资源文件不存在
- 如果 API 请求返回 404 → API 路径未加前缀

### 6.2 检查路径前缀是否注入

```bash
# 检查容器环境变量
ssh deploy@<host> "docker exec {app_id} env | grep APP_PREFIX"
# 应输出: APP_PREFIX=/app/{app_id}

# 检查 Next.js basePath 配置
ssh deploy@<host> "docker exec {app_id} cat /app/.next/required-server-files.json | grep basePath"
# 或检查 next.config.js
ssh deploy@<host> "docker exec {app_id} cat /app/next.config.js | grep basePath"

# 检查 Vite base 配置
ssh deploy@<host> "docker exec {app_id} cat /app/dist/assets/*.js | grep '/app/'"
```

### 6.3 各应用类型的路径前缀修复策略

| 应用类型 | 修复策略 | 检查方法 |
|---------|---------|---------|
| 纯静态站点 | HTML/CSS 绝对路径 → 相对路径 | 检查 HTML 中是否有 `href="/"` |
| Next.js | basePath 注入 | 检查 `next.config.js` 中 `basePath` |
| Nuxt.js | router base 注入 | 检查 `nuxt.config.js` 中 `router.base` |
| React + Vite | base 注入 | 检查 `vite.config.js` 中 `base` |
| Express | APP_PREFIX 环境变量 | 检查代码中是否使用 `process.env.APP_PREFIX` |
| 前后端分离 | 前端 base + API 路径修复 | 检查前端 API 调用路径 |

### 6.4 修复示例

**静态站点绝对路径修复：**

```html
<!-- 修复前 -->
<link href="/style.css" />
<img src="/images/logo.png" />

<!-- 修复后 -->
<link href="./style.css" />
<img src="./images/logo.png" />
```

**Express APP_PREFIX 注入：**

```javascript
// 修复前
app.use(express.static('public'))

// 修复后
const APP_PREFIX = process.env.APP_PREFIX || ''
app.use(APP_PREFIX, express.static('public'))
```

### 6.5 路径前缀冲突

如果两个应用使用了相同的 `app_id`（理论上不会发生，但手动操作可能导致），Nginx 路由会冲突：

```bash
# 检查是否有重复的 location 块
ssh deploy@<host> "docker exec publish-gateway cat /usr/local/nginx/conf.d/publish_apps.conf | grep 'location /app/'"
```

如果发现重复，删除多余的 location 块并重载 Nginx。

---

## 7. 其他常见问题

### 7.1 磁盘空间不足

```bash
# 检查磁盘空间
ssh deploy@<host> "df -h"

# 清理无引用镜像
ssh deploy@<host> "docker image prune -a -f"

# 清理停止的容器
ssh deploy@<host> "docker container prune -f"

# 清理未使用的网络
ssh deploy@<host> "docker network prune -f"
```

### 7.2 容器启动后立即退出

```bash
# 查看容器退出原因
ssh deploy@<host> "docker logs {app_id}"

# 检查退出码
ssh deploy@<host> "docker inspect {app_id} --format '{{.State.ExitCode}}'"

# 常见退出码
# 1: 应用错误（检查日志）
# 137: OOM 被杀（增加内存限制）
# 139: Segfault（检查原生模块兼容性）
```

### 7.3 配置向导无法连接

如果首次运行 `/publish` 时配置向导测试连接失败：

1. 确认服务器 IP 和端口正确
2. 确认 `setup_server.sh` 已在服务器上执行
3. 确认 SSH 密钥已配置到服务器 deploy 用户
4. 手动测试：`ssh -i ~/.ssh/publish_deploy_key deploy@<IP> "docker --version"`
5. 如果 `strict_host_check` 为 `true`，确认 `known_hosts` 文件已生成

### 7.4 Docker 组权限不生效

如果 deploy 用户无法执行 docker 命令（`permission denied`）：

```bash
# 检查用户组
ssh deploy@<host> "id"
# 应包含 docker 组

# 如果没有，手动添加
ssh root@<host> "usermod -aG docker deploy"

# 必须重新登录才能生效
ssh deploy@<host> "exit"  # 退出后重新连接
```

> setup_server.sh 执行后会提示"deploy 用户需重新登录后 docker 组权限才会生效"。
