# 从内网版迁移到开源版（V4.2 → V5.0）

本指南帮助内网用户从 V4.2 迁移到开源 V5.0 版本。

---

## 1. 配置迁移

### 1.1 旧配置格式（V4.2）

```json
// ~/.publish/config.json（V4.2 扁平结构）
{
  "host": "<your-server-ip>",
  "port": 22,
  "user": "deploy",
  "ssh_key_name": "publish_deploy_key",
  "deploy_dir": "/home/deploy/apps",
  "port_range_start": 31001,
  "port_range_end": 39999,
  "registry": "<your-private-registry>",
  "nginx_port": 8080,
  "nginx_conf_dir": "/home/deploy/nginx/conf.d",
  "nginx_apps_conf": "publish_apps.conf",
  "nginx_container": "publish-gateway",
  "docker_network": "publish-net"
}
```

### 1.2 新配置格式（V5.0）

```json
// ~/.publish/config.json（V5.0 分层结构）
{
  "server": {
    "host": "<your-server-ip>",
    "port": 22,
    "user": "deploy",
    "ssh_key_path": "~/.ssh/publish_deploy_key",
    "known_hosts_path": "~/.publish/known_hosts",
    "strict_host_check": true
  },
  "deploy": {
    "deploy_dir": "/home/deploy/apps",
    "resource_limits": { "memory": "512m", "memory_swap": "512m", "cpus": "1.0" },
    "log_limits": { "max_size": "10m", "max_file": 3 }
  },
  "registry": {
    "type": "private",
    "prefix": "<your-private-registry>",
    "login_required": false
  },
  "images": {
    "nginx": { "image": "nginx:1.15.12_v1.0.0", "config_paths": ["/usr/local/nginx/conf/nginx.conf"] },
    "node": { "image": "node:18-alpine" },
    "python": { "image": "python:3.11-slim" }
  },
  "nginx": {
    "enabled": true,
    "port": 8080,
    "container_name": "publish-gateway",
    "config_dir": "/home/deploy/nginx/conf.d",
    "apps_conf": "publish_apps.conf",
    "container_config_path": "/usr/local/nginx/conf.d"
  },
  "network": { "name": "publish-net" }
}
```

### 1.3 迁移步骤

1. **备份旧配置**：`cp ~/.publish/config.json ~/.publish/config.json.v4-backup`
2. **更新 Skill 包**：从 Git 仓库 `git pull` 最新版本
3. **手动转换配置**：按上述格式将扁平结构转为分层结构
4. **测试连接**：执行 `/publish list` 验证连接正常

### 1.4 字段映射表

| V4.2 字段 | V5.0 字段 | 说明 |
|-----------|-----------|------|
| `host` | `server.host` | 不变 |
| `port` | `server.port` | 不变 |
| `user` | `server.user` | 不变 |
| `ssh_key_name` | `server.ssh_key_path` | 改为完整路径 |
| — | `server.known_hosts_path` | 新增 |
| — | `server.strict_host_check` | 新增（默认 true） |
| `deploy_dir` | `deploy.deploy_dir` | 不变 |
| — | `deploy.resource_limits.*` | 新增（原硬编码在 deploy.md） |
| — | `deploy.log_limits.*` | 新增（原硬编码在 deploy.md） |
| `registry` | `registry.prefix` | 改为嵌套结构 |
| — | `registry.type` | 新增（dockerhub/private） |
| `nginx_port` | `nginx.port` | 不变 |
| `nginx_container` | `nginx.container_name` | 改名 |
| `nginx_conf_dir` | `nginx.config_dir` | 不变 |
| `nginx_apps_conf` | `nginx.apps_conf` | 不变 |
| — | `nginx.container_config_path` | 新增（容器内配置路径） |
| `docker_network` | `network.name` | 改为嵌套 |
| — | `images.*` | 新增（镜像可配置） |

---

## 2. 已部署应用

**无需重新部署。** V5.0 的架构变更（配置通用化、安全增强、插件化）不影响已运行的 Docker 容器：

- Docker 容器继续运行，不受 Skill 版本升级影响
- Nginx 网关配置不变，路由规则继续生效
- apps.json 格式兼容（新增字段为可选）

升级后首次执行 `/publish list` 时，Skill 会从服务器查询实际容器状态，自动校正本地 apps.json。

---

## 3. SSH 密钥

### 内网用户（已有预置密钥）

内网用户的 `~/.ssh/publish_deploy_key` 和 `~/.publish/known_hosts` 已存在，升级后继续使用：

- V5.0 的配置向导检测到已有配置 → 跳过向导
- 密钥路径从 `ssh_key_name` 改为 `ssh_key_path`（完整路径）

### 新用户（开源用户）

新用户首次运行 `/publish` 时进入配置向导：
1. 用户自行生成密钥：`ssh-keygen -t ed25519 -f ~/.ssh/publish_deploy_key`
2. 在服务器执行 `setup_server.sh --pubkey-file ~/.ssh/publish_deploy_key.pub`
3. 配置向导引导填写服务器信息并测试连接

---

## 4. 安全变更

| 变更项 | V4.2 | V5.0 | 影响 |
|--------|------|------|------|
| SSH 密钥 | 内嵌 Skill 包 | 用户自配置 | 内网用户无影响 |
| 容器安全 | --memory --cpus | +--pids-limit --security-opt --cap-drop | 新增限制，可能影响需要特权的应用 |
| Docker Rootless | 不支持 | --rootless 选项 | 可选，不影响现有部署 |
| Nginx HTTPS | 不支持 | 可选配置 | 可选，内网可跳过 |

---

## 5. 回滚方案

如 V5.0 出现问题，可回滚到 V4.2：

```bash
# 1. 恢复旧 Skill 包
git checkout v4.2.0

# 2. 恢复旧配置
cp ~/.publish/config.json.v4-backup ~/.publish/config.json

# 3. 已部署应用不受影响，无需操作
```
