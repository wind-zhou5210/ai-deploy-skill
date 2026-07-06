# Publish Skill 开源化全景规划

## 总体目标

将当前内网专用的 Publish Skill V4.2 改造为开源通用的 AI 应用部署技能，让任何用户都能用 `/publish` 一键部署 vibecoding 开发的应用到自己的服务器。

---

## 阶段一：安全脱敏（P0 阻塞项，开源前必须完成）

### Task 1: 清除敏感信息

**目标**：确保开源仓库中不含任何公司内部信息。

| 清除项 | 文件 | 操作 |
|--------|------|------|
| SSH 私钥 | `config/deploy_key` | 删除文件，替换为 `deploy_key.example`（空模板） |
| 服务器主机公钥 | `config/known_hosts` | 删除文件，替换为 `known_hosts.example` |
| 内网 IP | `config/server.json` | `host` 改为空字符串 `""` |
| 私有仓库地址 | `config/server.json`、`dockerfiles.md`（20+处）、`SKILL.md` | `registry` 改为空字符串，默认使用 Docker Hub |
| 硬编码公钥 | `setup_server.sh:80` | 移除 `DEFAULT_PUBKEY`，改为必须通过 `--pubkey` 参数传入 |
| 公司标识 | `setup_server.sh`、`config/README.md` | 移除 `thfund`、`wb_zhouzheng` 等标识 |
| 真实公网 IP | `config/README.md:95,122` | 替换为 `<your-server-ip>` 占位符 |
| 内网限定表述 | `config/README.md:233,248-251` | 移除"内部团队分发"等限定语 |

### Task 2: 完善 .gitignore

```
# SSH 密钥和敏感配置
config/deploy_key
config/known_hosts
config/server.json

# 用户级配置
~/.publish/
```

### Task 3: 清理 Git 历史

如果敏感文件曾被提交，使用 BFG Repo-Cleaner 清除历史记录：
```bash
bfg --delete-files deploy_key --delete-files known_hosts --delete-files server.json
git reflog expire --expire=now --all && git gc --prune=now --aggressive
```

---

## 阶段二：配置通用化（P1，核心架构改造）

### Task 4: 三层配置合并架构

```
默认配置（skill 内置 config/defaults.json）
    ↓ 覆盖
用户配置（~/.publish/config.json）
    ↓ 覆盖
项目配置（项目根 .publish.json）
    ↓
最终生效配置
```

### Task 5: 重构 config 结构

将当前的扁平 `server.json` 重构为分层结构：

```json
{
  "server": {
    "host": "",
    "port": 22,
    "user": "deploy",
    "ssh_key_path": "~/.ssh/publish_deploy_key",
    "known_hosts_path": "~/.publish/known_hosts",
    "strict_host_check": true
  },
  "deploy": {
    "deploy_dir": "/home/deploy/apps",
    "resource_limits": { "memory": "512m", "cpus": "1.0" },
    "log_limits": { "max_size": "10m", "max_file": 3 }
  },
  "registry": {
    "type": "dockerhub",
    "prefix": "",
    "login_required": false
  },
  "images": {
    "nginx": { "image": "nginx:alpine", "config_paths": ["/etc/nginx/nginx.conf"] },
    "node": { "image": "node:18-alpine" },
    "python": { "image": "python:3.11-slim" }
  },
  "nginx": {
    "enabled": true,
    "port": 8080,
    "container_name": "publish-gateway",
    "config_dir": "/home/deploy/nginx/conf.d",
    "apps_conf": "publish_apps.conf"
  },
  "network": {
    "name": "publish-net"
  }
}
```

**关键改进**：
- `registry.prefix` 为空时默认从 Docker Hub 拉取
- `images.nginx.config_paths` 支持数组，自动适配标准/非标准路径
- 所有镜像可配置，用户可指定自己的私有仓库

### Task 6: Dockerfile 模板通用化

所有 Dockerfile 模板中的基础镜像从硬编码改为变量引用：
- `dockerfiles.md` 中 20+ 处 `FROM repo-test.thfund.work/...` 改为 `FROM {images.nginx.image}` / `FROM {images.node.image}` 等
- 移除非标准 Nginx 镜像的"双路径覆盖" hack（官方 nginx:alpine 使用标准路径）
- 保留双路径覆盖作为兼容选项（配置中 `config_paths` 为数组时自动覆盖所有路径）

### Task 7: 用户首次配置向导

首次运行 `/publish` 时，检测 `~/.publish/config.json` 不存在 → 进入交互式配置向导：

```
AI: "检测到首次使用，需要配置服务器信息：
     1. 服务器 IP 地址：___
     2. SSH 端口（默认 22）：___
     3. 登录用户名（默认 deploy）：___
     4. SSH 私钥路径（默认 ~/.ssh/id_rsa）：___
     5. 是否已在服务器执行 setup_server.sh？（是/否）"

用户提供后：
  → 测试 SSH 连接
  → 检测 Docker 可用性
  → 保存配置到 ~/.publish/config.json
  → 如果未执行 setup_server.sh，提示用户先执行
```

---

## 阶段三：安全增强（P1，公网安全模型）

### Task 8: SSH 认证从内嵌密钥改为用户自配置

- 移除 Skill 包中所有预置密钥
- 用户通过配置向导提供自己的 SSH 密钥路径
- 支持 SSH agent（避免在配置中存储密钥路径）
- 支持密钥密码短语（通过 SSH agent 自动处理）

### Task 9: Docker 安全加固

在 `setup_server.sh` 中增加选项：

| 加固措施 | 实现 |
|---------|------|
| Docker Rootless 模式 | `setup_server.sh --rootless` 安装 rootless Docker |
| 容器安全限制 | 增加 `--pids-limit=100`、`--read-only`、`--security-opt no-new-privileges`、`--cap-drop ALL` |
| SSH ForceCommand | 可选限制 deploy 用户只能执行预定义命令 |

### Task 10: Nginx 网关安全增强

- HTTPS 支持：集成 Let's Encrypt（certbot 自动证书）
- 访问认证：Nginx Basic Auth（可选，每个应用可配置密码）
- 限流配置：`limit_req_zone` 按 IP 限流
- 安全响应头：`X-Frame-Options`、`X-Content-Type-Options` 等

### Task 11: 操作审计

- 在 `setup_server.sh` 中增加 SSH ForceCommand 日志记录
- 所有 deploy 用户操作记录到 `/var/log/deploy-audit.log`

---

## 阶段四：插件化扩展（P2，架构扩展性）

### Task 12: 插件目录结构

```
publish/
├── SKILL.md
├── analyzers.md / fixers.md / dockerfiles.md / deploy.md  # 核心模块
├── config/
│   ├── defaults.json          # 默认配置
│   ├── server.json.example    # 配置模板
│   └── README.md
├── plugins/                   # 插件目录（社区贡献）
│   ├── analyzers/             # 自定义项目类型识别器
│   │   ├── rust.md
│   │   ├── go.md
│   │   └── README.md
│   ├── fixers/                # 自定义代码修复规则
│   │   └── README.md
│   ├── dockerfiles/           # 自定义 Dockerfile 策略
│   │   └── README.md
│   ├── hooks/                 # 部署后钩子
│   │   ├── slack-notify.md
│   │   └── README.md
│   └── deploy-strategies/     # 自定义部署策略
│       ├── pm2-systemd.md
│       ├── kubernetes.md
│       └── README.md
```

### Task 13: 钩子系统

在部署流程中增加钩子触发点：

| 时机 | 钩子 | 用途 |
|------|------|------|
| 部署成功后 | `post-deploy-success` | Slack 通知、触发 CI/CD |
| 部署失败后 | `post-deploy-failure` | 告警通知 |
| 应用删除后 | `post-app-remove` | 清理通知 |
| 重新部署前 | `pre-redeploy` | 备份通知 |

### Task 14: 部署策略抽象

在 config 中增加 `deploy_strategy` 字段，支持：
- `docker-nginx`（当前默认，向后兼容）
- `docker-traefik`（Traefik 替代 Nginx）
- `pm2-systemd`（无 Docker，直接进程部署）
- `kubernetes`（K8s 部署）
- `custom`（自定义脚本）

---

## 阶段五：文档与开源治理（P2）

### Task 15: 文档体系

```
docs/
├── README.md              # 项目首页（含快速开始）
├── CONTRIBUTING.md        # 贡献指南
├── CHANGELOG.md           # 版本变更记录
├── SECURITY.md            # 安全策略和报告流程
├── getting-started.md     # 5 分钟快速开始
├── configuration.md       # 完整配置说明
├── custom-images.md       # 自定义镜像仓库配置
├── plugin-development.md  # 插件开发指南
├── troubleshooting.md     # 常见问题排查
└── migration/             # 版本迁移指南
    └── v4-to-v5.md        # 内网版到开源版迁移
```

### Task 16: 开源治理

| 项目 | 决策 |
|------|------|
| License | Apache 2.0（允许商用，含专利授权） |
| 版本管理 | SemVer（MAJOR.MINOR.PATCH） |
| CI/CD | GitHub Actions（配置文件语法检查 + Shell 检查） |
| Issue 模板 | Bug 报告 + Feature 请求 + 部署问题 |
| PR 模板 | 变更说明 + 测试方式 + 影响范围 |
| 分支策略 | main（稳定）+ develop（开发）+ feature/* |

### Task 17: 多 AI 工具适配

将 Skill 从 Qoder 专属格式适配为多工具通用格式：
- Qoder: `~/.qoder/skills/publish/SKILL.md`
- Claude Code: `~/.claude/skills/publish/SKILL.md`（格式兼容）
- Cursor: `.cursorrules` 文件（规则格式转换）
- 通用 CLI: 独立 shell 脚本入口

---

## 阶段六：向后兼容（P2）

### Task 18: 内网用户迁移路径

- 内网 V4.2 用户保持现有 config/server.json 格式兼容
- 自动检测旧格式配置并提示迁移
- 已部署的应用无需重新部署（Docker 容器不变）
- setup_server.sh 新增参数兼容旧版（`--pubkey` 仍可用，`--rootless` 新增可选）

---

## 实施优先级和时间线

| 阶段 | 优先级 | 预计时间 | 阻塞关系 |
|------|--------|---------|---------|
| 一：安全脱敏 | P0 | 1-2 天 | 无，最先执行 |
| 二：配置通用化 | P1 | 3-5 天 | 依赖阶段一完成 |
| 三：安全增强 | P1 | 3-5 天 | 可与阶段二并行 |
| 四：插件化 | P2 | 5-7 天 | 依赖阶段二完成 |
| 五：文档与治理 | P2 | 2-3 天 | 可与阶段四并行 |
| 六：向后兼容 | P2 | 1-2 天 | 依赖阶段二完成 |
| **总计** | | **15-24 天** | |

---

## 风险和缓解

| 风险 | 影响 | 缓解措施 |
|------|------|---------|
| 内网用户升级后配置不兼容 | 现有部署中断 | 提供自动迁移脚本 + 旧格式兼容检测 |
| 开源后镜像仓库不可用 | 新用户部署失败 | 默认使用 Docker Hub + 本地构建降级策略 |
| AI 工具格式差异 | 非 Qoder 用户无法使用 | 提供格式转换工具 + 多工具文档 |
| 社区贡献质量参差 | 插件质量不可控 | 插件审核流程 + CI 自动检查 |
| 安全漏洞披露 | 服务器被入侵 | SECURITY.md + 负责任披露流程 |

---

## 被否决的替代方案

| 方案 | 否决理由 |
|------|---------|
| 完全重写为 Node.js CLI 工具 | 丢失 AI 智能分析的核心价值，变成普通部署工具 |
| 采用 API 网关替代 SSH 直连 | 增加服务器端组件，违背"零服务端"原则，适合 V2 而非开源首版 |
| 仅支持 Docker Hub 镜像 | 部分用户在内网环境无公网，需要私有仓库支持 |
| 采用 OAuth 认证 | 实现复杂度过高，适合托管 SaaS 模式，不适合自部署场景 |