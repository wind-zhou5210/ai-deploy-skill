# 识别器插件

> 自定义项目类型识别器插件目录。每个 `.md` 文件定义一种项目类型的识别规则，扩展核心 [analyzers.md](../../analyzers.md) 的识别能力。

---

## 用途

核心 `analyzers.md` 内置了对 Node.js、Python、静态站点、Next.js/Nuxt.js、前后端分离、TypeScript 等常见项目类型的识别。当需要部署 Rust、Go、Ruby、Java 等核心未覆盖的语言项目时，通过在本目录放置插件文件来扩展识别能力。

## 插件格式

每个 `.md` 文件定义一种项目类型的识别规则，需包含以下结构：

```markdown
# {语言/框架名称} 识别器

## 识别信号

- {文件名/依赖信号列表}

## 分析要点

- {分析步骤说明}

## 输出格式

需输出与核心 analyzers.md 一致的 JSON 结构：

{示例 JSON}
```

## 输出 JSON 结构

插件输出的 JSON 必须与核心 `analyzers.md` 第 3 节定义的字段保持一致：

| 字段 | 类型 | 必填 | 说明 |
|------|------|------|------|
| `app_type` | string | 是 | 应用类型 |
| `framework` | string | 是 | 框架名称 |
| `language` | string | 是 | 编程语言 |
| `entry_file` | string | 是 | 启动入口文件路径 |
| `listen_port` | number | 是 | 应用监听的内部端口 |
| `build_required` | boolean | 是 | 是否需要构建步骤 |
| `build_command` | string\|null | 是 | 构建命令 |
| `start_command` | string | 是 | 启动命令 |
| `needs_database` | boolean | 是 | 是否需要数据库容器 |
| `database_type` | string | 是 | 数据库类型 |
| `has_frontend` | boolean | 是 | 是否包含前端资源 |
| `has_dockerfile` | boolean | 是 | 项目是否已有 Dockerfile |
| `notes` | string | 是 | AI 自然语言描述 |
| `needs_path_fix` | boolean | 是 | 是否需要路径前缀修复 |
| `path_fix_strategy` | string | 是 | 路径修复策略 |

> `app_type` 可使用自定义值（如 `rust`、`go`、`ruby`），但需配合对应的 [dockerfiles 插件](../dockerfiles/) 生成 Dockerfile。

## 示例：rust.md

以下是一个 Rust 项目识别器插件示例（文件名 `rust.md`）：

```markdown
# Rust 识别器

## 识别信号

- 存在 `Cargo.toml`
- 入口文件为 `src/main.rs` 或 `src/lib.rs`
- 依赖含 `actix-web` / `axum` / `rocket` / `warp`

## 分析要点

- 读取 `Cargo.toml` 的 `[dependencies]` 判断 Web 框架
- 确定启动命令（`./target/release/{binary_name}`）
- 检查是否配置了 `[[bin]]` 段落确定二进制名称
- 确定监听端口（搜索 `bind()` / `listen()` 调用）
- Rust Web 服务通常不需要路径前缀修复（Nginx 自动剥离前缀）

## 输出格式

{
  "app_type": "rust",
  "framework": "actix-web",
  "language": "rust",
  "entry_file": "src/main.rs",
  "listen_port": 8080,
  "build_required": true,
  "build_command": "cargo build --release",
  "start_command": "./target/release/app",
  "needs_database": false,
  "database_type": "none",
  "has_frontend": false,
  "has_dockerfile": false,
  "needs_path_fix": false,
  "path_fix_strategy": "none",
  "notes": "Rust Actix-Web 服务，需 cargo build --release 编译后运行二进制文件"
}
```

## 插件加载机制

AI 在分析阶段（步骤 1：项目分析）自动扫描 `plugins/analyzers/` 目录下的所有 `.md` 文件。匹配流程：

```
1. 优先使用核心 analyzers.md 的识别规则
2. 核心规则未匹配 → 逐个加载 plugins/analyzers/*.md 插件
3. 插件识别信号匹配 → 使用插件的输出格式
4. 多个插件匹配 → AI 根据 notes 字段选择最匹配的
```

> 插件输出的 JSON 会与核心规则输出合并，后续模块（Fixer、Dockerfile Generator）统一消费。
