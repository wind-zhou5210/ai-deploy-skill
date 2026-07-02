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
49.232.202.197 ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAI...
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
| `host` | 服务器 IP 地址 | `49.232.202.197` |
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
sudo ./setup_server.sh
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
- Skill 包仅限**内部团队分发**，不对外公开发布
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
| 密钥随 Skill 分发 | 中 | 可接受（内部分发） | V2: 用户独立密钥 |
| Skill 泄露到外部 | 严重 | 可接受（内部管控） | V2: 不内嵌密钥 |
| 所有用户共享同一密钥 | 中 | 可接受（MVP 阶段） | V2: 每用户独立账号 |
| 无用户级审计 | 中 | 可接受（后续演进） | V2: 独立账号审计 |

### 7.4 安全演进计划

- **V1（当前 MVP）**：密钥内嵌 Skill 包，所有用户共享 deploy 账号
- **V2**：用户首次部署时从内网 API 获取个性化配置，每用户独立账号
- **V3**：轻量 API 网关替代 SSH 直连，用户完全不接触 SSH

> 详见技术方案文档「5.3 安全加固演进计划」章节。
