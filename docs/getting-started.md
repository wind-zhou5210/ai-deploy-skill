# 5 分钟快速开始

本指南帮助你在 5 分钟内完成 Publish Skill 的安装和首次部署。

---

## 前置条件

| 条件 | 说明 | 验证命令 |
|------|------|---------|
| 服务器 | 一台已安装 Docker 的 Linux 服务器（CentOS 7+ / Ubuntu 18.04+） | `docker --version` |
| Docker | Docker 20.10+ 已安装并运行 | `docker info` |
| SSH 密钥 | 本地有一对 SSH 密钥（ed25519 推荐） | `ls ~/.ssh/id_ed25519` |
| AI 工具 | 已安装 Qoder 或 Claude Code | — |

> 如果服务器尚未安装 Docker，请先执行：`curl -fsSL https://get.docker.com | sh`

---

## 3 步安装

### 第 1 步：克隆项目

```bash
git clone https://github.com/your-org/publish-skill.git
cd publish-skill
```

### 第 2 步：初始化服务器

在服务器上以 root 身份运行 `setup_server.sh`，将你的公钥配置到服务器：

```bash
# 1. 如果还没有 SSH 密钥，先生成一个
ssh-keygen -t ed25519 -f ~/.ssh/publish_deploy_key -N "" -C "publish-skill-deploy"

# 2. 将公钥传到服务器并执行初始化脚本
scp setup_server.sh root@<服务器IP>:/tmp/
ssh root@<服务器IP> "bash /tmp/setup_server.sh --pubkey '$(cat ~/.ssh/publish_deploy_key.pub)'"
```

脚本将自动完成：
- 创建 `deploy` 专用部署用户
- 配置 SSH 密钥认证（禁用密码登录）
- 设置 Docker 权限（deploy 用户加入 docker 组）
- 配置防火墙、日志限制、定时清理等

### 第 3 步：安装 Skill 到 AI 工具

```bash
# Qoder 用户（推荐）
cp -r skills/publish ~/.qoder/skills/publish

# Claude Code 用户
cp -r skills/publish ~/.claude/skills/publish
```

安装完成后，在 AI 工具中输入 `/publish`，首次运行会进入配置向导，引导你填写服务器 IP、SSH 端口等信息并测试连接。

---

## 首次部署示例

以一个 Express 应用为例，在项目目录中输入：

```
/publish
```

AI 将自动完成以下操作：

1. **分析项目** — 识别为 Node.js Express 应用，监听 3000 端口
2. **修复代码** — 将 `app.listen(3000)` 修改为 `app.listen(process.env.PORT || 3000)`（低风险自动执行）
3. **生成 Dockerfile** — 基于 `node:18-alpine` 镜像，注入 `APP_PREFIX` 环境变量
4. **打包上传** — 打包源码（排除 node_modules），SCP 上传到服务器
5. **构建启动** — 在服务器上 `docker build` + `docker run`，容器加入 `publish-net` 网络
6. **配置路由** — 自动写入 Nginx location 块，通过网关统一入口访问
7. **健康检查** — 验证应用通过 `http://<服务器IP>:8080/app/<app-id>/` 可访问

部署成功后，你会看到：

```
✅ 部署成功！
应用名称：my-express-app
访问地址：http://10.0.0.1:8080/app/app-001/
容器状态：running
```

---

## 应用管理基础命令

部署完成后，可以使用以下命令管理应用：

| 命令 | 说明 | 示例 |
|------|------|------|
| `/publish list` | 列出所有已部署应用 | 查看服务器上运行的所有应用 |
| `/publish stop` | 停止应用 | `/publish stop app-001` 或 "停掉报表应用" |
| `/publish restart` | 重启应用 | `/publish restart app-001` |
| `/publish logs` | 查看最近 100 行日志 | `/publish logs app-001` |
| `/publish remove` | 删除应用（需确认） | `/publish remove app-001` |

> 你也可以用自然语言描述操作，如"帮我重启那个报表应用"，AI 会自动匹配。

---

## 下一步

- 完整配置说明见 [configuration.md](configuration.md)
- 自定义镜像仓库见 [custom-images.md](custom-images.md)
- 插件开发指南见 [plugin-development.md](plugin-development.md)
- 常见问题排查见 [troubleshooting.md](troubleshooting.md)
- 多 AI 工具适配见 [multi-tool-support.md](multi-tool-support.md)
