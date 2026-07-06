# 配置文件说明

> 本文档面向**平台管理员**，说明 `config/` 目录的作用及完整的服务器初始化流程。用户无需阅读此文档——安装 Skill 后所有配置自动生效。

---

## 1. config/ 目录的作用

`config/` 目录包含 Skill 连接服务器所需的全部预置配置，由平台管理员在打包 Skill 时生成。用户安装 Skill 后，首次运行 `/publish` 时这些配置会自动复制到本地标准位置，用户全程无感知。

```
config/
├── server.json       # 服务器连接信息（IP/端口/用户/部署目录/端口范围）
├── deploy_key        # SSH 私钥（平台管理员预生成，权限 600）
└── known_hosts       # 服务器主机公钥（防止中间人攻击）
```

| 文件 | 说明 | 复制到（首次运行时） |
|------|------|---------------------|
| `server.json` | 服务器连接配置 | `~/.publish/config.json` |
| `deploy_key` | SSH 私钥 | `~/.ssh/publish_deploy_key`（权限 600） |
| `known_hosts` | 服务器主机公钥 | `~/.publish/known_hosts` |

---

## 2. 如何生成 SSH 密钥对

在管理员本机执行：

```bash
# 1. 生成部署专用密钥对（ed25519 算法，更安全更快速）
ssh-keygen -t ed25519 -f ~/.ssh/publish_deploy_key -N "" -C "publish-skill-deploy"

# 生成后得到两个文件：
# ~/.ssh/publish_deploy_key       ← 私钥（放入 Skill 包）
# ~/.ssh/publish_deploy_key.pub   ← 公钥（配置到服务器）
```

> **注意**：私钥文件 `publish_deploy_key` 是 Skill 连接服务器的凭证，请妥善保管，不要提交到 Git 仓库或公开渠道。

---

## 3. 如何将公钥配置到服务器

### 3.1 使用 ssh-copy-id（推荐）

```bash
# 将公钥上传到服务器 deploy 账号
ssh-copy-id -i ~/.ssh/publish_deploy_key.pub deploy@<服务器IP>
```

### 3.2 手动配置

如果 `ssh-copy-id` 不可用：

```bash
# 在服务器上手动添加公钥
ssh deploy@<服务器IP> "
  mkdir -p ~/.ssh && \
  chmod 700 ~/.ssh && \
  echo '$(cat ~/.ssh/publish_deploy_key.pub)' >> ~/.ssh/authorized_keys && \
  chmod 600 ~/.ssh/authorized_keys
"
```

### 3.3 验证连接

```bash
# 验证密钥认证可用
ssh -i ~/.ssh/publish_deploy_key deploy@<服务器IP> "docker --version && echo '✅ 配置成功'"
```

预期输出：
```
Docker version 24.0.x, build xxx
✅ 配置成功
```

---

## 4. 如何导出服务器 known_hosts

`known_hosts` 文件包含服务器的主机公钥，用于 SSH 连接时验证服务器身份，防止中间人攻击。

```bash
# 导出服务器主机公钥（ed25519 类型）
ssh-keyscan -t ed25519 <服务器IP> > ~/.ssh/known_hosts_publish

# 验证内容（应包含一行以服务器 IP 开头的记录）
cat ~/.ssh/known_hosts_publish
```

预期输出：
```
<your-server-ip> ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAI...
```

> **重要**：必须在实际要部署的服务器上执行 `ssh-keyscan`，确保公钥与服务器匹配。

---

## 5. 如何填写 server.json

编辑 `config/server.json`，替换模板中的占位值：

```json
{
  "host": "YOUR_SERVER_IP",
  "port": 22,
  "user": "deploy",
  "ssh_key_name": "publish_deploy_key",
  "deploy_dir": "/home/deploy/apps",
  "port_range_start": 31001,
  "port_range_end": 39999
}
```

### 字段说明

| 字段 | 说明 | 示例值 |
|------|------|--------|
| `host` | 服务器 IP 地址 | `<your-server-ip>` |
| `port` | SSH 端口 | `22`（默认） |
| `user` | SSH 登录用户名 | `deploy`（固定，由服务器初始化创建） |
| `ssh_key_name` | SSH 私钥文件名（不含路径，Skill 会自动定位） | `publish_deploy_key` |
| `deploy_dir` | 服务器上应用部署目录 | `/home/deploy/apps` |
| `port_range_start` | 应用端口分配范围起始 | `31001` |
| `port_range_end` | 应用端口分配范围结束 | `39999` |

### 端口范围说明

- 端口范围 `[port_range_start, port_range_end]` 用于为每个应用分配唯一的外部访问端口
- 需确保服务器防火墙放行该端口范围：`sudo ufw allow 31001:39999/tcp`
- 端口 31001-39999 为高位端口，避免与常用服务端口冲突
- 每个应用占用一个端口，范围越大可部署的应用越多

---

## 6. 完整的服务器初始化流程

服务器初始化是**平台管理员的一次性操作**，建议使用项目根目录的 `setup_server.sh` 脚本自动完成：

### 6.1 使用 setup_server.sh 脚本（推荐）

```bash
# 在管理员本机执行
chmod +x setup_server.sh

# 基本用法（必需指定公钥）
sudo ./setup_server.sh --pubkey-file ~/.ssh/id_ed25519.pub

# 启用 Docker Rootless 模式（可选，更安全）
sudo ./setup_server.sh --pubkey-file ~/.ssh/id_ed25519.pub --rootless
```

该脚本自动完成以下操作：

1. **创建 deploy 用户** — 创建专用部署账号，配置 bash shell
2. **配置 Docker 权限** — 将 deploy 用户加入 docker 组（无需 sudo 即可操作 Docker）
3. **禁止密码登录** — 锁定 deploy 用户密码，仅允许密钥认证
4. **创建部署目录** — 创建 `/home/deploy/apps` 并设置权限
5. **SSH 安全加固** — 禁止 root 登录、禁止密码认证、限制最大尝试次数
6. **Docker 日志限制** — 配置 Docker daemon 日志轮转，防止日志撑满磁盘
7. **定时清理镜像** — 配置 cron 定时清理无引用镜像
8. **防火墙配置** — 开放应用端口范围和 SSH 端口
9. **容器安全限制** — 默认启用 pids-limit、no-new-privileges、cap-drop ALL（在容器启动命令中配置）
10. **Docker Rootless 模式**（可选） — 使用 `--rootless` 参数启用，更安全的 Docker 运行模式

### 6.2 手动初始化（如不使用脚本）

详细的手动步骤参见技术方案文档的「6.2 服务器初始化」章节。核心步骤：

```bash
# 1. 创建 deploy 账号
sudo useradd -m -s /bin/bash deploy
sudo usermod -aG docker deploy
sudo passwd -l deploy
sudo mkdir -p /home/deploy/apps
sudo chown -R deploy:deploy /home/deploy/apps

# 2. SSH 安全配置
sudo tee -a /etc/ssh/sshd_config << 'EOF'
AllowUsers deploy
PermitRootLogin no
PasswordAuthentication no
PubkeyAuthentication yes
MaxAuthTries 3
EOF
sudo systemctl restart sshd

# 3. Docker 日志限制
sudo tee /etc/docker/daemon.json << 'EOF'
{
  "log-driver": "json-file",
  "log-opts": {
    "max-size": "10m",
    "max-file": "3"
  }
}
EOF
sudo systemctl restart docker

# 4. 防火墙
sudo ufw allow 31001:39999/tcp
sudo ufw allow 22/tcp
```

### 6.3 生成 Skill 配置包

服务器初始化完成后，生成 Skill 配置包：

```bash
SKILL_DIR="~/.qoder/skills/publish/config"
mkdir -p $SKILL_DIR

# 1. 复制私钥到 Skill 包
cp ~/.ssh/publish_deploy_key $SKILL_DIR/deploy_key
chmod 600 $SKILL_DIR/deploy_key

# 2. 导出服务器主机公钥
ssh-keyscan -t ed25519 <服务器IP> > $SKILL_DIR/known_hosts

# 3. 填写服务器配置（编辑 server.json，替换 YOUR_SERVER_IP）
# ... 编辑 $SKILL_DIR/server.json ...

# 4. 验证完整性
ls -la $SKILL_DIR/
# 应包含三个文件：deploy_key, known_hosts, server.json

echo "✅ Skill 配置包已生成"
```

---

## 7. 安全注意事项

### 7.1 密钥安全

- **私钥（deploy_key）等同于服务器 root 权限**：Docker 组成员权限等同于 root，拿到私钥可通过 `docker run -v /:/hostroot` 获取完整 root 权限
- Skill 包含敏感配置，请妥善保管，不要提交到公开仓库
- 私钥文件权限必须为 `600`（仅所有者可读写）
- 不要将 `config/` 目录提交到 Git 仓库（确保 `.gitignore` 中已排除）

### 7.2 服务器安全

- deploy 用户无 sudo 权限（需提权才能修改系统配置）
- SSH 禁止密码登录和 root 登录（仅密钥认证）
- 服务器仅部署用户应用，不存储其他敏感数据
- 定期检查 SSH 登录日志：`journalctl -u sshd --since "1 day ago"`

### 7.3 MVP 阶段安全风险容忍

| 风险项 | 严重程度 | MVP 可接受性 | 后续演进 |
|--------|---------|-------------|---------|
| 密钥随 Skill 分发 | 中 | 可接受（MVP 阶段） | V2: 用户独立密钥 |
| Skill 泄露到外部 | 严重 | 需妥善保管 | V2: 不内嵌密钥 |
| 所有用户共享同一密钥 | 中 | 可接受（MVP 阶段） | V2: 每用户独立账号 |
| 无用户级审计 | 中 | 可接受（后续演进） | V2: 独立账号审计 |

### 7.4 安全演进计划

- **V1（当前 MVP）**：密钥内嵌 Skill 包，所有用户共享 deploy 账号
- **V2**：用户首次部署时从 API 获取个性化配置，每用户独立账号
- **V3**：轻量 API 网关替代 SSH 直连，用户完全不接触 SSH

> 详见技术方案文档「5.3 安全加固演进计划」章节。

---

## 8. 安全配置指南

### 8.1 SSH 密钥安全最佳实践

- **使用密码短语保护私钥**：生成密钥时设置密码短语，即使私钥泄露也无法直接使用
  ```bash
  ssh-keygen -t ed25519 -f ~/.ssh/publish_deploy_key -C "publish-skill-deploy"
  # 提示输入密码短语时输入强密码（留空则无密码保护）
  ```
- **定期轮换密钥**：建议每 90 天轮换一次部署密钥
  1. 生成新密钥对
  2. 将新公钥添加到服务器 authorized_keys
  3. 验证新密钥可用后，删除旧公钥
  4. 更新 Skill 包中的 deploy_key 和 known_hosts
- **限制私钥分发范围**：私钥仅分发给需要部署权限的人员，离职或调岗时及时撤销
- **监控异常登录**：定期检查 SSH 登录日志
  ```bash
  journalctl -u sshd --since "1 day ago" | grep "Accepted"
  ```

### 8.2 Docker 安全选项

#### 容器安全限制（默认启用）

所有应用容器启动时已默认配置以下安全限制：

| 安全参数 | 值 | 说明 |
|---------|-----|------|
| --pids-limit | 100 | 限制容器内最大进程数，防止 fork bomb |
| --security-opt | no-new-privileges | 禁止容器内进程通过 setuid 提权 |
| --cap-drop | ALL | 移除所有 Linux capabilities，最小权限运行 |
| --memory / --memory-swap | 512m / 512m | 内存限制，禁用 swap |
| --cpus | 1.0 | CPU 限制 |

如应用需要特定 capability（如绑定 1024 以下端口），在 docker run 中按需添加 `--cap-add NET_BIND_SERVICE`。

#### Docker Rootless 模式（可选，更安全）

Rootless 模式让 Docker 守护进程以非 root 用户运行，即使容器被攻破，攻击者也无法获取宿主机 root 权限。

使用 setup_server.sh --rootless 参数启用：
```bash
sudo ./setup_server.sh --pubkey-file ~/.ssh/id_ed25519.pub --rootless
```

> **注意**：Rootless 模式安装后，deploy 用户需重新登录并执行 `dockerd-rootless-setuptool.sh install` 完成配置。

### 8.3 HTTPS 配置方法

如需为应用提供 HTTPS 访问，在 Nginx 网关中配置 SSL：

1. **获取 SSL 证书**：
   - Let's Encrypt（免费，推荐生产环境）：`certbot certonly --standalone -d your-domain.com`
   - 自签名（仅测试用）：`openssl req -x509 -newkey rsa:2048 -keyout key.pem -out cert.pem -days 365 -nodes`

2. **挂载证书到 Nginx 网关容器**：将证书文件通过 bind mount 挂载到 publish-gateway 容器的 `/etc/nginx/ssl/` 目录

3. **配置 Nginx SSL server 块**：
   ```nginx
   server {
       listen 443 ssl;
       server_name your-domain.com;
       ssl_certificate /etc/nginx/ssl/cert.pem;
       ssl_certificate_key /etc/nginx/ssl/key.pem;
       # ... 其他配置同 HTTP
   }
   ```

> 详见 deploy.md「7.7 Nginx 安全增强配置」章节。

### 8.4 访问认证配置方法

如需为应用添加访问认证（Basic Auth）：

1. **生成密码文件**：
   ```bash
   htpasswd -c /etc/nginx/.htpasswd username
   # 添加更多用户（不带 -c）：
   htpasswd /etc/nginx/.htpasswd anotheruser
   ```

2. **挂载密码文件到 Nginx 容器**：将 .htpasswd 文件通过 bind mount 挂载到 publish-gateway 容器的 `/etc/nginx/.htpasswd`

3. **在应用 location 中启用认证**：
   ```nginx
   location /app/{app_id}/ {
       auth_basic "Restricted";
       auth_basic_user_file /etc/nginx/.htpasswd;
       proxy_pass http://{app_id}:{inner_port}/;
       # ... 其他配置
   }
   ```

> 详见 deploy.md「7.7 Nginx 安全增强配置」章节。

### 7.5 公网安全建议

当服务器部署在公网环境（非内网）时，除上述 MVP 阶段安全措施外，还建议采取以下加固措施：

#### 1. SSH 密钥独立管理

- **不要使用共享密钥**：公网环境下，每个用户应自行生成和管理 SSH 密钥对，不使用 Skill 包内置的共享密钥
- **生成独立密钥**：
  ```bash
  ssh-keygen -t ed25519 -f ~/.ssh/my_deploy_key -N "" -C "my-name-deploy"
  ```
- **将公钥配置到服务器**：使用 `setup_server.sh --pubkey-file ~/.ssh/my_deploy_key.pub` 初始化时传入
- **禁用共享密钥**：公网环境部署后，从服务器 `authorized_keys` 中移除 Skill 内置密钥

#### 2. 必须配置 HTTPS

- 公网服务器**必须**为 Nginx 网关配置 HTTPS，防止流量被窃听或篡改
- 使用 Let's Encrypt 免费证书自动续期：
  ```bash
  sudo apt install certbot python3-certbot-nginx
  sudo certbot --nginx -d your-domain.com
  ```
- 配置 HTTP 自动跳转 HTTPS

#### 3. 建议使用 Docker Rootless 模式

- 公网服务器建议使用 `setup_server.sh --rootless` 安装 Docker Rootless 模式
- Rootless 模式下 Docker daemon 以非 root 用户运行，即使容器被攻破也无法直接获取宿主机 root 权限
- Rootless 模式比传统 Docker 组方式更安全（传统方式中 docker 组成员等同于 root）

#### 4. 防火墙仅开放必要端口

- 公网服务器应遵循最小暴露原则，仅开放必要端口：
  ```bash
  # 仅开放 SSH（建议改为非标准端口）和 Nginx 网关端口
  sudo ufw default deny incoming
  sudo ufw default allow outgoing
  sudo ufw allow 22/tcp       # SSH（建议改为非标准端口）
  sudo ufw allow 8080/tcp     # Nginx 网关（或 80/443 配置 HTTPS 后）
  sudo ufw enable
  ```
- **不要开放应用端口范围**（31001-39999）：公网环境下应用通过 Nginx 网关统一入口访问，无需直接暴露容器端口
- 建议将 SSH 端口改为非标准端口（如 2222 或 8022），减少自动化扫描攻击

#### 5. 公网 vs 内网安全对比

| 安全措施 | 内网环境 | 公网环境 |
|---------|---------|----------|
| SSH 密钥管理 | 共享密钥可接受 | 必须独立管理 |
| HTTPS | 可选 | 必须配置 |
| Docker 模式 | docker 组（可接受） | Rootless（推荐） |
| 端口暴露 | 开放 31001-39999 | 仅开放 8080/443 |
| SSH 端口 | 22（默认） | 建议改为非标准端口 |
| 访问认证 | 不需要 | 建议配置 Basic Auth |
| 限流防护 | 不需要 | 建议配置 Nginx 限流 |
