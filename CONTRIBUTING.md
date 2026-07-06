# 贡献指南

感谢你对 Publish Skill 的关注！欢迎参与项目贡献。本文档说明如何参与开发、提交代码和报告问题。

---

## 如何贡献

### 基本流程

1. **Fork** 本仓库到你的 GitHub 账号
2. **Clone** Fork 仓库到本地：
   ```bash
   git clone https://github.com/your-username/publish.git
   cd publish
   ```
3. **创建分支**：
   ```bash
   git checkout -b feature/your-feature-name
   ```
4. **修改代码**，遵循本文档的代码风格规范
5. **提交变更**：
   ```bash
   git add .
   git commit -m "feat: 简要描述变更内容"
   ```
6. **推送到 Fork 仓库**：
   ```bash
   git push origin feature/your-feature-name
   ```
7. **创建 Pull Request**，填写 PR 模板（见 [PR 模板](.github/PULL_REQUEST_TEMPLATE.md)）

### 分支命名规范

| 前缀 | 用途 | 示例 |
|------|------|------|
| `feature/` | 新功能 | `feature/k8s-deploy-strategy` |
| `fix/` | Bug 修复 | `fix/nginx-config-reload` |
| `docs/` | 文档更新 | `docs/update-readme` |
| `plugin/` | 插件开发 | `plugin/rust-analyzer` |
| `refactor/` | 重构 | `refactor/config-merge` |

### Commit 消息规范

使用 [Conventional Commits](https://www.conventionalcommits.org/) 格式：

```
<type>: <description>

[optional body]
```

| type | 说明 |
|------|------|
| `feat` | 新功能 |
| `fix` | Bug 修复 |
| `docs` | 文档变更 |
| `refactor` | 代码重构（不影响功能） |
| `plugin` | 新增或修改插件 |
| `chore` | 构建/工具变更 |

示例：
```
feat: 添加 Rust 项目分析器插件
fix: 修复 Nginx 配置写入时 bind mount inode 问题
docs: 更新插件开发规范文档
plugin: 新增 Go 语言 Dockerfile 模板
```

---

## 开发环境设置

### 前置条件

- Git
- 一个支持 Skill 的 AI 编程工具（Qoder / Claude Code / Cursor）
- 一台可访问的 Linux 服务器（已安装 Docker）
- SSH 密钥对（用于连接服务器）

### 安装开发版 Skill

```bash
# Clone 仓库
git clone https://github.com/your-username/publish.git
cd publish

# 复制到 AI 工具的 Skill 目录
# Qoder:
cp -r skills/publish ~/.qoder/skills/publish
# Claude Code:
cp -r skills/publish ~/.claude/skills/publish

# 运行配置向导
# 在 AI 编程工具中输入 /publish,首次运行会触发配置向导
```

### 项目结构

```
publish/
├── skills/
│   └── publish/             # publish Skill 核心
│       ├── SKILL.md         # Skill 入口定义（触发条件、部署流程）
│       ├── analyzers.md     # 项目分析规则
│       ├── fixers.md        # 代码修复规则
│       ├── dockerfiles.md   # Dockerfile 生成策略
│       ├── deploy.md        # 部署执行命令
│       ├── config/          # 配置文件目录
│       │   ├── README.md    # 配置说明
│       │   ├── defaults.json# 默认配置
│       │   └── *.example    # 配置模板
│       └── plugins/         # Skill 插件（V5.0 新增）
│           ├── analyzers/   # 项目分析插件
│           ├── fixers/      # 代码修复插件
│           ├── dockerfiles/ # Dockerfile 模板插件
│           ├── hooks/       # 生命周期钩子插件
│           └── deploy-strategies/   # 部署策略插件
├── docs/                    # 面向用户的文档
│   ├── getting-started.md
│   ├── configuration.md
│   ├── plugin-development.md
│   ├── multi-tool-support.md
│   ├── specs/               # 架构规划文档
│   └── history/             # 历史调研/方案/复盘
├── publish.sh               # 通用 CLI 入口（list/stop/restart/logs/remove）
├── setup_server.sh          # 服务器初始化脚本
├── LICENSE
├── README.md
├── CONTRIBUTING.md
├── CHANGELOG.md
└── SECURITY.md
```

### 测试部署

开发完成后，在一个测试项目中验证：

1. 创建一个简单的测试项目（如 Express 应用）
2. 运行 `/publish` 部署
3. 验证部署结果（访问 URL、容器状态、Nginx 路由）
4. 测试应用管理命令（list/stop/restart/logs/remove）

---

## 插件开发规范

Publish Skill V5.0 支持五类插件扩展。每个插件目录应包含：

```
plugins/<type>/<your-plugin>/
├── README.md          # 插件说明
├── plugin.json        # 插件元数据
└── <implementation>   # 插件实现（Markdown 规则 / Shell 脚本）
```

### plugin.json 结构

```json
{
  "name": "rust-analyzer",
  "type": "analyzers",
  "version": "1.0.0",
  "description": "Rust 项目分析支持",
  "author": "your-name",
  "entry": "analyzer.md",
  "triggers": ["Cargo.toml"]
}
```

### 各类插件开发指南

| 插件类型 | 开发文档 | 接口定义 |
|---------|---------|---------|
| analyzers | `plugins/analyzers/README.md` | 输出项目元信息 JSON |
| fixers | `plugins/fixers/README.md` | 输入分析结果，输出修复操作列表 |
| dockerfiles | `plugins/dockerfiles/README.md` | 输入项目元信息，输出 Dockerfile 内容 |
| hooks | `plugins/hooks/README.md` | 部署生命周期钩子（pre-deploy/post-deploy 等） |
| deploy-strategies | `plugins/deploy-strategies/README.md` | 输入部署计划，执行部署流程 |

### 插件开发原则

1. **单一职责** — 每个插件只做一件事
2. **幂等性** — 重复执行不产生副作用
3. **可回退** — 修改操作提供回退机制
4. **安全优先** — 高风险操作必须暂停确认

---

## 代码风格

### Markdown 文档风格

- 使用 ATX 标题风格（`#` 而非下划线）
- 代码块标注语言（```bash / ```json / ```yaml 等）
- 表格使用标准 Markdown 语法
- 命令示例中的占位符使用 `{占位符}` 格式（如 `{host}`、`{app_id}`）
- 文档中文编写，代码注释中英文均可
- 每个 `.md` 文件以一级标题 `#` 开头

### Shell 脚本风格

- 使用 `bash` shebang：`#!/bin/bash`
- 变量使用 `${var}` 格式（带花括号）
- 错误处理：`set -euo pipefail`
- 函数命名使用小写 + 下划线：`create_network()`
- 常量使用大写：`DEPLOY_DIR="/home/deploy/apps"`
- 注释使用 `#`，说明"为什么"而非"做什么"

### Skill 规则文件风格（.md）

- 规则文件是 AI 阅读的指令文档，应结构清晰
- 使用决策树（ASCII art）展示判断逻辑
- 用表格汇总规则
- 提供输入/输出 JSON 示例
- 标注版本变更（如"V4.0 新增"、"V4.1 变更"）

---

## PR 提交规范

每个 Pull Request 必须包含以下信息（参见 [PR 模板](.github/PULL_REQUEST_TEMPLATE.md)）：

### 必填项

1. **变更说明** — 本次 PR 做了什么、为什么做
2. **测试方式** — 如何验证本次变更
3. **影响范围** — 涉及哪些模块/功能

### 示例

```markdown
## 变更说明

新增 Rust 项目分析器插件，支持识别 Cargo.toml 和 Rust 项目结构。

## 测试方式

1. 安装插件到 plugins/analyzers/rust/
2. 创建一个 Rust + Actix-web 测试项目
3. 运行 /publish，验证分析结果正确识别为 rust/actix 类型
4. 验证生成的 Dockerfile 使用 rust:slim 镜像

## 影响范围

- 新增 plugins/analyzers/rust/ 目录
- 不影响现有分析器逻辑
- 新增 Cargo.toml 作为分析触发文件
```

### PR 审查标准

- [ ] 代码符合风格规范
- [ ] 变更有明确的测试验证
- [ ] 不破坏现有功能
- [ ] 新增功能有文档说明
- [ ] 安全相关变更有风险评估
- [ ] commit 消息符合规范

---

## Issue 报告规范

### Bug 报告

使用 [Bug 报告模板](.github/ISSUE_TEMPLATE/bug_report.md)，包含：

- 环境信息（操作系统、AI 工具、服务器系统）
- 复现步骤
- 预期行为 vs 实际行为
- 错误日志/截图

### 功能请求

使用 [功能请求模板](.github/ISSUE_TEMPLATE/feature_request.md)，包含：

- 功能描述
- 使用场景
- 期望的行为

### 安全漏洞

**不要在公开 Issue 中报告安全漏洞！** 请阅读 [安全策略](SECURITY.md) 了解报告流程。

---

## 版本发布

版本号遵循 [语义化版本](https://semver.org/lang/zh-CN/) 规范：`MAJOR.MINOR.PATCH`

- **MAJOR** — 不兼容的 API 变更
- **MINOR** — 向下兼容的新功能
- **PATCH** — 向下兼容的 Bug 修复

每次发布更新 [CHANGELOG.md](CHANGELOG.md)，遵循 [Keep a Changelog](https://keepachangelog.com/zh-CN/) 格式。

---

## 行为准则

参与本项目的所有贡献者应保持友好、尊重的交流态度。不接受任何形式的骚扰或人身攻击。

---

感谢你的贡献！
