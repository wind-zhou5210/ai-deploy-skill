# 多 AI 工具适配说明

Publish Skill 设计为跨 AI 工具兼容。本文档说明如何在不同 AI 工具和环境下使用 Publish Skill。

---

## 1. Qoder 安装方式

Qoder 是 Publish Skill 的首选 AI 工具平台。

### 安装路径

```
~/.qoder/skills/publish/
```

### 安装方法

```bash
# 从项目目录安装
cp -r skills/publish ~/.qoder/skills/publish

# 或从 Git 仓库克隆后安装
git clone https://github.com/your-org/publish-skill.git
cp -r publish-skill/skills/publish ~/.qoder/skills/publish
```

### 使用方式

在 Qoder 中输入 `/publish` 即可触发部署技能。支持自然语言触发（如"帮我部署"、"发布应用"）。

### 配置文件位置

| 文件 | 路径 |
|------|------|
| 用户配置 | `~/.publish/config.json` |
| 应用记录 | `~/.publish/apps.json` |
| SSH 私钥 | `~/.ssh/publish_deploy_key` |
| known_hosts | `~/.publish/known_hosts` |

---

## 2. Claude Code 安装方式

Claude Code 的 Skill 格式与 Qoder 兼容，可直接复制使用。

### 安装路径

```
~/.claude/skills/publish/
```

### 安装方法

```bash
# 直接复制（格式兼容）
cp -r skills/publish ~/.claude/skills/publish
```

### 使用方式

在 Claude Code 中输入 `/publish` 触发部署技能。Claude Code 会读取 `SKILL.md` 中的指令并执行完整的部署流程。

### 兼容性说明

- `SKILL.md` 的 frontmatter（`name`、`description`）格式兼容
- `analyzers.md`、`deploy.md`、`dockerfiles.md`、`fixers.md` 等引用文件正常加载
- `config/` 目录的配置文件机制一致
- 插件系统（`plugins/` 目录）同样支持

> **注意**：Claude Code 的 Skill 触发机制可能与 Qoder 略有差异，建议首次使用时测试 `/publish` 命令是否正确触发。

---

## 3. Cursor 适配

Cursor 使用 `.cursorrules` 文件作为 AI 规则配置，格式与 SKILL.md 不同，需要转换。

### 适配方法

将 `SKILL.md` 的核心内容转换为 `.cursorrules` 文件：

```bash
# 1. 创建 .cursorrules 文件
cp skills/publish/SKILL.md .cursorrules

# 2. 删除 frontmatter（前 4 行）
# 手动编辑 .cursorrules，删除 --- 之间的 YAML frontmatter

# 3. 将引用文件内容内联或保持引用
# Cursor 支持 @file 语法引用文件
```

### .cursorrules 格式

Cursor 的 `.cursorrules` 文件是纯文本规则文件，不含 YAML frontmatter。将 SKILL.md 的内容（去掉 frontmatter）直接放入即可：

```
# Publish - AI 驱动的智能部署技能

## 概述
当用户通过 vibecoding 完成应用开发后，使用本技能将应用一键部署到远程服务器的 Docker 容器中。

## 触发方式
用户输入"帮我部署"、"发布应用"、"部署到服务器"等。

## 部署流程
...（SKILL.md 的正文内容）
```

### 限制说明

- Cursor 不支持 Skill 包级别的目录引用，需确保 `analyzers.md`、`deploy.md` 等文件可通过 `@file` 语法访问
- 配置文件机制（`~/.publish/config.json`）与 Qoder 一致，可共用
- 插件系统需手动将插件内容内联到 `.cursorrules` 中

---

## 4. 通用 CLI 入口

对于不使用 AI 工具的用户，项目提供了 `publish.sh` 通用 CLI 脚本，支持基本的应用管理功能。

### 安装方法

```bash
# 赋予执行权限
chmod +x publish.sh

# 可选：加入 PATH
sudo cp publish.sh /usr/local/bin/publish
```

### 使用方式

```bash
# 列出所有已部署应用
./publish.sh list

# 停止应用
./publish.sh stop app-001

# 重启应用
./publish.sh restart app-001

# 查看日志
./publish.sh logs app-001

# 删除应用
./publish.sh remove app-001
```

### 前置条件

通用 CLI 脚本依赖 `~/.publish/config.json` 配置文件（需先通过 AI 工具首次配置生成）：

```bash
# 如果没有配置文件，脚本会提示：
# Error: 配置文件不存在: ~/.publish/config.json
# 请先在 AI 工具中运行 /publish 进行首次配置
```

### 功能限制

通用 CLI 脚本**不包含**以下 AI 智能功能：

- 项目分析和类型识别
- 代码修复（端口、路径前缀、API 地址等）
- Dockerfile 自动生成
- 构建策略选择
- 智能错误诊断

这些功能需要配合 Qoder 或 Claude Code 使用。CLI 脚本仅提供部署后的应用管理操作。

### 配置文件位置

可通过环境变量 `PUBLISH_CONFIG` 指定自定义配置文件路径：

```bash
PUBLISH_CONFIG=/path/to/config.json ./publish.sh list
```

---

## 5. 各工具功能对比

| 功能 | Qoder | Claude Code | Cursor | 通用 CLI |
|------|-------|-------------|--------|---------|
| 项目分析 | ✅ | ✅ | ✅ | ❌ |
| 代码修复 | ✅ | ✅ | ✅ | ❌ |
| Dockerfile 生成 | ✅ | ✅ | ✅ | ❌ |
| 部署执行 | ✅ | ✅ | ✅ | ❌ |
| 应用管理（list/stop/restart） | ✅ | ✅ | ✅ | ✅ |
| 日志查看 | ✅ | ✅ | ✅ | ✅ |
| 智能错误诊断 | ✅ | ✅ | ✅ | ❌ |
| 插件系统 | ✅ | ✅ | ⚠️ 需手动内联 | ❌ |
| 配置向导 | ✅ | ✅ | ❌ | ❌ |
| 自然语言交互 | ✅ | ✅ | ✅ | ❌ |

---

## 6. 配置共享

所有 AI 工具和 CLI 脚本共享同一套配置文件，无需重复配置：

```
~/.publish/
├── config.json    # 用户配置（首次向导生成）
├── apps.json      # 已部署应用记录
└── known_hosts    # SSH 主机公钥

~/.ssh/
└── publish_deploy_key  # SSH 私钥
```

切换 AI 工具时无需重新配置，直接安装 Skill 即可使用。

---

## 7. 从内网版迁移

如果之前使用内网版 Publish Skill，迁移到开源版请参考 [migration/v4-to-v5.md](migration/v4-to-v5.md)。

核心步骤：
1. 备份旧配置
2. 更新 Skill 包
3. 手动转换配置格式（扁平 → 分层）
4. 测试连接
