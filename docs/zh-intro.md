# Publish Skill — 一键部署你的 AI 应用

> 让 vibecoding 开发的应用，30 秒内上线到服务器

---

## 这是什么？

**Publish Skill** 是一个 AI 驱动的部署技能。你在 Qoder 等 AI 编程工具中用自然语言开发完应用后，输入 `/publish`，它会自动：

1. 分析你的项目（前端？后端？全栈？自动识别）
2. 修复部署问题（端口写死、API 地址写死等）
3. 生成 Dockerfile（根据项目特征定制）
4. 打包上传到服务器
5. 构建 Docker 镜像并启动容器
6. 配置 Nginx 网关路由
7. 返回一个可直接访问的 URL

**你不需要懂 Docker、Nginx、SSH、Linux——这些 Skill 全帮你搞定。**

---

## 效果演示

```
你：帮我部署这个应用
    ↓
AI：正在分析项目... React + Vite 前端项目
    正在修复... HTML 绝对路径已改为相对路径
    正在生成 Dockerfile...（本地构建策略，使用 nginx 镜像）
    正在上传到服务器...（2.3MB）
    正在构建 Docker 镜像...（8 秒）
    正在配置 Nginx 路由...
    正在健康检查... ✅
    ↓
AI：✅ 部署成功！
     访问地址：http://<your-server-ip>:8080/app/my-app/
```

打开浏览器，应用已经在线了。分享链接给同事，他们也能访问。

---

## 支持的应用类型

| 类型 | 示例 | 自动识别方式 |
|------|------|------------|
| 纯 HTML 静态页面 | 单文件 HTML、简单网站 | 有 .html 文件，无构建配置 |
| React / Vue 前端 | Vite + React 项目 | package.json 含 react/vue + vite |
| Node.js 后端 | Express / Koa / Fastify | package.json 含 express/koa |
| Python 后端 | FastAPI / Flask | requirements.txt |
| 一体化全栈 | Next.js / Nuxt.js | package.json 含 next/nuxt |
| 前后端分离 | client/ + server/ 目录 | 检测到分离目录结构 |
| 全栈 + 数据库 | 分离项目 + DB 依赖 | 检测到 prisma/sqlalchemy 等 |
| TypeScript 项目 | TS + Node.js | 有 tsconfig.json |

---

## 核心特性

### 🧠 AI 智能分析，而非规则匹配

Skill 读取你的代码，语义理解项目结构。不是简单的"有 package.json 就是 Node.js 项目"——AI 会读代码，发现你用了 Express 但入口文件不叫 server.js，或者你的 Next.js 项目配了 standalone 输出模式，自动选择最优部署方案。

### 🔧 自动修复部署障碍

AI 自动检测并修复 vibecoding 代码中常见的部署问题：

| 问题 | 自动修复 | 风险等级 |
|------|---------|---------|
| 端口写死 `app.listen(3000)` | 改为 `process.env.PORT` | 低风险，自动执行 |
| HTML 绝对路径 `/style.css` | 改为相对路径 `./style.css` | 低风险，自动执行 |
| API 地址写死 `localhost:3001` | 改为同源路径 | 中风险，需确认 |
| 数据库连接写死 | 改为环境变量 | 中风险，需确认 |

### 🛡 智能确认机制

低风险修改自动执行不打扰你；高风险修改（如改 API 地址、需要数据库容器）会暂停展示修改内容，等你确认后再执行。

### 🌐 Nginx 网关统一入口

所有应用通过 Nginx 网关统一访问，解决公司网络端口限制问题：

```
你的应用 → http://<your-server-ip>:8080/app/my-app/
          → Nginx 网关
          → Docker 容器
```

### 📦 本地构建降级策略

当私有镜像仓库中缺少 Node.js 构建镜像时，自动降级为本地构建：

- 优先：容器内多阶段构建（镜像质量更高）
- 降级：本地 `npm run build` 后打包 dist（仅需 nginx 镜像）

### 🔄 应用管理

部署后可以管理已部署的应用：

| 操作 | 命令 |
|------|------|
| 查看所有应用 | `/publish list` |
| 停止应用 | "停掉我的报表应用" |
| 重启应用 | "重启 31001 上的应用" |
| 查看日志 | "查看报表应用日志" |
| 删除应用 | "删除报表应用" |
| 重新部署 | 再次 `/publish`（覆盖式更新） |

---

## 安装方式

### 方式一：从 GitHub 仓库安装（推荐）

```bash
# 克隆仓库
git clone https://github.com/publish-skill/publish.git
cd publish

# 复制 Skill 到 AI 工具的用户级目录
# Qoder:
cp -r skills/publish ~/.qoder/skills/publish
# Claude Code:
cp -r skills/publish ~/.claude/skills/publish
```

### 方式二：从压缩包安装

```bash
# 解压到用户级 Skill 目录
tar xzf publish-skill.tar.gz
cp -r publish-skill/skills/publish ~/.qoder/skills/publish   # 或 ~/.claude/skills/publish
```

安装后在任何 Qoder / Claude Code / Cursor 项目中输入 `/publish` 即可触发。

---

## 使用前提

| 条件 | 说明 |
|------|------|
| AI 编程工具 | Qoder / Claude Code / Cursor 等 |
| 网络环境 | 能访问内网服务器 <your-server-ip> |
| 本地环境 | Windows 用户需在 WSL 或 Git Bash 中使用（tar/ssh 命令依赖） |
| 服务器已初始化 | 服务器已执行 setup_server.sh，deploy 用户和 Docker 已配置 |

---

## 快速开始

### 1. 安装 Skill

```bash
# 克隆仓库
git clone https://github.com/publish-skill/publish.git
cd publish
cp -r skills/publish ~/.qoder/skills/publish   # 或 ~/.claude/skills/publish
```

### 2. 开发你的应用

用 AI 工具开发应用，例如：

```
帮我开发一个坦克大战游戏，用 HTML5 Canvas
```

### 3. 一键部署

```
/publish
```

或者用自然语言：

```
帮我部署这个应用
```

### 4. 获取访问地址

Skill 完成部署后会返回一个 URL：

```
✅ 部署成功！
访问地址：http://<your-server-ip>:8080/app/tank-battle/
```

打开浏览器，分享给同事。

---

## 工作原理

```
你的电脑（AI 编程工具）                     服务器（<your-server-ip>）
┌──────────────────────┐               ┌─────────────────────────┐
│  1. 项目分析          │               │                         │
│  2. 代码修复          │               │  ┌───────────────────┐  │
│  3. Dockerfile 生成   │               │  │ Nginx 网关 (8080) │  │
│  4. 打包 (tar)        │   SSH/SCP     │  │   ↓ 路径转发       │  │
│  5. 上传 ───────────────────────────→ │  │ Docker 容器 A     │  │
│  6. 远程构建 ───────────────────────→ │  │ Docker 容器 B     │  │
│  7. Nginx 配置 ─────────────────────→ │  │ Docker 容器 C     │  │
│  8. 健康检查 ───────────────────────→ │  └───────────────────┘  │
│  9. 返回访问地址       │               │                         │
└──────────────────────┘               └─────────────────────────┘
```

**首次运行会引导你完成服务器配置**——Skill 不再预置 SSH 密钥和服务器地址，所有信息由交互式配置向导在首次部署时收集并保存到 `~/.publish/config.json`。

---

## 常见问题

### Q: 部署后访问页面显示 404？

检查 Nginx 路由是否正确配置。执行 `/publish list` 查看已部署应用列表和访问地址。

### Q: 部署后页面样式丢失（CSS/图片加载失败）？

这是路径前缀冲突问题。Skill 会自动修复 HTML 中的绝对路径为相对路径。如果仍有问题，检查 HTML 中是否有动态 JS 生成的路径引用。

### Q: 前端项目构建失败（node 镜像拉不到）？

Skill 会自动检测镜像可用性，不可用时降级为本地构建策略（在本地执行 `npm run build`，然后只打包 dist 目录）。

### Q: 重新部署会怎样？

再次执行 `/publish` 会覆盖更新：停止旧容器 → 上传新代码 → 构建新镜像 → 启动新容器（复用原访问地址）。更新期间有短暂中断。

### Q: 如何部署到新服务器？

1. 在新服务器上执行 `setup_server.sh`（初始化环境）
2. 在 AI 工具中输入 `/publish`，交互式向导会让你填入新服务器的 SSH 信息
3. 配置会保存到 `~/.publish/config.json`，后续部署无需重复填写

---

## 技术架构

| 组件 | 技术 | 说明 |
|------|------|------|
| Skill 引擎 | AI 驱动 | AI 语义分析项目、修复代码、生成 Dockerfile |
| 通信方式 | SSH/SCP | Skill 通过 SSH 直连服务器，无需中间服务 |
| 容器隔离 | Docker | 每个应用独立容器，资源限制（512MB/1CPU） |
| 网络通信 | Docker 自定义网络 | 容器间通过容器名 DNS 解析 |
| 访问入口 | Nginx 网关（Docker 容器） | 统一 8080 端口，路径前缀转发 |
| 配置写入 | SCP + tee | 安全修改 bind mount 文件，不破坏 inode |
| 镜像仓库 | Docker Hub（默认） | 基础镜像从 Docker Hub 拉取；可在 `~/.publish/config.json` 中配置私有仓库前缀 |
| 认证方式 | SSH 密钥 + known_hosts | 密钥由用户自管理（默认路径 `~/.ssh/publish_deploy_key`），首次运行通过交互式向导配置 |

---

## 版本历程

| 版本 | 核心改进 |
|------|---------|
| V3.0 | AI Skill 做智能判断 + SSH 直连，零配置认证 |
| V4.0 | Nginx 统一入口，路径前缀转发，解决端口限制 |
| V4.1 | 自定义 Docker 网络，tee 安全写入，5 步配置验证 |
| V4.2 | 本地构建降级策略，镜像可用性预检查 |
| V5.0 | 开源化：移除内嵌凭据，三层配置合并架构，交互式配置向导，插件化扩展 |

---

## 联系方式

- 问题反馈：在 [GitHub Issues](https://github.com/publish-skill/publish/issues) 提交
- 安全漏洞：请通过 [SECURITY.md](../SECURITY.md) 中的私密渠道报告
- Skill 更新：`git pull` 获取最新版本

---

> **Publish Skill — 让 AI 帮你写代码，也帮你部署代码。**
