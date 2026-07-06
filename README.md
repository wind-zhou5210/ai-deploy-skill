# Publish Skill

> AI 驱动的一键部署技能，让 vibecoding 开发的应用 30 秒内上线

Publish Skill 是一个 AI 驱动的部署技能。在 AI 编程工具（Qoder、Claude Code、Cursor 等）中用自然语言开发完应用后，输入 `/publish`，它会自动分析项目、修复部署障碍、生成 Dockerfile、构建容器、配置 Nginx 网关，最终返回一个可直接访问的 URL。

**你不需要懂 Docker、Nginx、SSH、Linux——这些 Skill 全帮你搞定。**

---

## 特性

- **AI 智能分析** — 语义理解项目代码，而非简单文件名匹配。识别框架、入口、端口、数据库依赖，自动选择最优部署方案
- **自动修复** — 检测并修复部署障碍（端口写死、API 地址硬编码、HTML 绝对路径、路径前缀注入），按风险分级处理
- **Docker 隔离** — 每个应用独立容器，资源限制（512MB/1CPU），自定义网络通信，日志轮转
- **Nginx 网关** — 统一入口端口，路径前缀转发，解决多端口管理难题
- **本地构建降级** — 当构建镜像不可用时，自动降级为本地构建策略
- **插件扩展** — analyzers/fixers/dockerfiles/hooks/deploy-strategies 五类插件，支持自定义扩展

---

## 快速开始

### 1. 安装 Skill

```bash
# Qoder
cp -r skills/publish ~/.qoder/skills/publish

# Claude Code
cp -r skills/publish ~/.claude/skills/publish
```

首次运行 `/publish` 时，交互式配置向导会引导你完成服务器配置（SSH 连接、Docker 路径、Nginx 端口等）。

### 2. 开发你的应用

用 AI 编程工具开发应用，例如：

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

部署完成后：

```
✅ 部署成功！
访问地址：http://your-server:8080/app/my-app/
```

打开浏览器，分享链接给同事，应用已在线了。

---

## 支持的应用类型

| 类型 | 示例 | 运行时镜像 | 路径修复策略 |
|------|------|-----------|------------|
| 纯静态站点 | HTML/CSS/JS | nginx:alpine | HTML/CSS 绝对路径 → 相对路径 |
| Node.js 后端 | Express/Koa/Fastify | node:18-alpine | APP_PREFIX 注入 |
| Python 后端 | FastAPI/Flask | python:3.11-slim | 不需要路径修复 |
| 一体化全栈 | Next.js | node:18-alpine | basePath 注入 |
| 一体化全栈 | Nuxt.js | node:18-alpine | router base 注入 |
| 前后端分离 | client/ + server/ | 多阶段构建 | 前端 base + API 路径修复 |
| 全栈+数据库 | 分离 + DB | docker compose | 同前后端分离 |
| TypeScript | TS + Node.js | 多阶段（编译+运行） | 同对应框架 |
| 已有 Dockerfile | 任意 | AI 评估优化 | 评估现有路径处理 |

> 镜像地址从配置读取，默认使用 Docker Hub。可在 `config/defaults.json` 中配置私有仓库地址。

---

## 配置说明

### 三层配置合并架构

Publish Skill 采用三层配置合并，优先级从低到高：

```
config/defaults.json   ← Skill 内置默认配置
        ↓ 覆盖
~/.publish/config.json ← 用户级配置（交互式向导生成）
        ↓ 覆盖
项目目录/.publish.json  ← 项目级配置（可选）
```

### 交互式配置向导

首次运行 `/publish` 时，配置向导会引导你完成：

1. **服务器连接** — SSH 主机、端口、用户名、私钥路径
2. **Docker 配置** — 部署目录、网络名称、安全选项
3. **Nginx 网关** — 监听端口、HTTPS、Basic Auth、限流
4. **镜像仓库** — 基础镜像前缀（默认 Docker Hub，可配置私有仓库）
5. **安全选项** — rootless 模式、容器资源限制

配置完成后保存在 `~/.publish/config.json`，后续部署无需重复配置。

### 配置文件示例

```json
{
  "host": "your-server-ip",
  "port": 22,
  "user": "deploy",
  "ssh_key_path": "~/.ssh/publish_deploy_key",
  "deploy_dir": "/home/deploy/apps",
  "registry": "",
  "nginx_port": 8080,
  "nginx_container": "publish-gateway",
  "docker_network": "publish-net",
  "docker_rootless": false,
  "container_memory": "512m",
  "container_cpus": "1.0"
}
```

---

## 插件系统

Publish Skill V5.0 引入插件化架构，支持五类插件扩展：

| 插件类型 | 目录 | 作用 |
|---------|------|------|
| analyzers | `plugins/analyzers/` | 项目分析规则扩展（新增语言/框架识别） |
| fixers | `plugins/fixers/` | 代码修复规则扩展（新增修复策略） |
| dockerfiles | `plugins/dockerfiles/` | Dockerfile 模板扩展（新增运行时支持） |
| hooks | `plugins/hooks/` | 部署生命周期钩子（pre-deploy/post-deploy 等） |
| deploy-strategies | `plugins/deploy-strategies/` | 部署策略扩展（K8s、Nomad 等） |

每个插件目录包含独立的 README，说明插件开发规范和接口定义。

### 内置模块文档

- [项目分析规则](skills/publish/analyzers.md)
- [代码修复规则](skills/publish/fixers.md)
- [Dockerfile 生成策略](skills/publish/dockerfiles.md)
- [部署执行命令](skills/publish/deploy.md)
- [Skill 完整定义](skills/publish/SKILL.md)

---

## 应用管理

部署后可以用自然语言管理已部署的应用：

| 操作 | 命令 |
|------|------|
| 查看所有应用 | `/publish list` |
| 停止应用 | `/publish stop` 或 "停掉我的报表应用" |
| 重启应用 | `/publish restart` |
| 查看日志 | `/publish logs` |
| 删除应用 | `/publish remove` |
| 重新部署 | 再次 `/publish`（覆盖式更新） |

---

## 贡献

欢迎贡献代码！请阅读 [贡献指南](CONTRIBUTING.md) 了解如何参与。

## 安全

如果你发现了安全漏洞，请阅读 [安全策略](SECURITY.md) 了解报告流程，**不要在公开 Issue 中提交安全漏洞**。

## License

[Apache License 2.0](LICENSE)

Copyright 2026 Publish Skill Contributors
