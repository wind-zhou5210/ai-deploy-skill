# 插件开发指南

本文档说明如何为 Publish Skill 开发自定义插件，扩展项目识别、代码修复、Dockerfile 生成、部署钩子和部署策略能力。

---

## 1. 插件目录结构

Publish Skill 支持五类插件，按类型分目录放置在 `skills/publish/plugins/` 下：

```
skills/publish/plugins/
├── analyzers/              # 识别器插件 — 新增项目类型识别
│   ├── rust.md             # Rust 项目识别规则
│   └── go.md               # Go 项目识别规则
├── fixers/                 # 修复器插件 — 新增代码修复规则
├── dockerfiles/            # Dockerfile 插件 — 新增 Dockerfile 生成策略
├── hooks/                  # 钩子插件 — 部署后通知（Slack/CI/CD）
└── deploy-strategies/      # 部署策略插件 — 替代部署方式（PM2/K8s）
```

AI 在分析阶段自动扫描 `skills/publish/plugins/` 目录，加载已安装的插件。插件文件使用 Markdown 格式编写，AI 通过语义理解插件内容并在合适的时机应用。

---

## 2. Analyzer 插件开发（识别器）

### 2.1 用途

Analyzer 插件用于扩展项目类型识别能力。当内置的分析规则无法识别某种项目类型时（如 Rust、Go、Ruby），通过插件补充识别规则。

### 2.2 文件位置

```
plugins/analyzers/{language}.md
```

### 2.3 插件文件格式

每个 Analyzer 插件需包含以下内容：

1. **识别信号** — 通过哪些文件/依赖判断项目类型
2. **分析要点** — 需要读取哪些文件、检查哪些配置
3. **输出 JSON 格式** — 分析结果的结构化输出

### 2.4 输出 JSON 格式规范

Analyzer 插件的输出必须遵循以下 JSON 格式（与内置 Analyzer 一致）：

```json
{
  "app_type": "custom",
  "custom_type": "rust",
  "framework": "actix-web",
  "language": "rust",
  "entry_file": "src/main.rs",
  "listen_port": 8080,
  "build_required": true,
  "build_command": "cargo build --release",
  "start_command": "./target/release/myapp",
  "needs_database": false,
  "database_type": "none",
  "has_frontend": false,
  "has_dockerfile": false,
  "needs_path_fix": false,
  "path_fix_strategy": "none",
  "notes": "Rust Actix-Web 服务，监听 8080 端口"
}
```

**字段说明：**

| 字段 | 类型 | 必填 | 说明 |
|------|------|------|------|
| `app_type` | string | 是 | 固定为 `"custom"`（自定义类型） |
| `custom_type` | string | 是 | 自定义类型标识（如 `"rust"`、`"go"`） |
| `framework` | string | 是 | 框架名称 |
| `language` | string | 是 | 编程语言 |
| `entry_file` | string | 是 | 启动入口文件路径 |
| `listen_port` | number | 是 | 应用监听端口 |
| `build_required` | boolean | 是 | 是否需要构建步骤 |
| `build_command` | string\|null | 是 | 构建命令 |
| `start_command` | string | 是 | 启动命令 |
| `needs_database` | boolean | 是 | 是否需要数据库 |
| `database_type` | string | 是 | 数据库类型 |
| `has_frontend` | boolean | 是 | 是否包含前端资源 |
| `has_dockerfile` | boolean | 是 | 项目是否已有 Dockerfile |
| `needs_path_fix` | boolean | 是 | 是否需要路径前缀修复 |
| `path_fix_strategy` | string | 是 | 路径修复策略 |
| `notes` | string | 是 | AI 自然语言描述 |

### 2.5 示例

参见 `plugins/analyzers/rust.md` 和 `plugins/analyzers/go.md`。

---

## 3. Fixer 插件开发（修复器）

### 3.1 用途

Fixer 插件用于扩展代码修复能力。当内置修复规则无法处理某种代码模式时，通过插件补充修复规则。

### 3.2 文件位置

```
plugins/fixers/{rule-name}.md
```

### 3.3 插件文件格式

每个 Fixer 插件需包含：

1. **问题描述** — 什么代码模式需要修复
2. **检测方法** — 如何检测该问题
3. **修复示例** — 修复前后的代码对比
4. **风险分级** — 低风险/中风险/高风险

### 3.4 风险分级标准

Fixer 插件必须声明修复操作的风险等级，AI 按风险等级决定执行方式：

| 风险等级 | 处理方式 | 适用场景 |
|---------|---------|---------|
| **低风险** | 自动执行，事后告知 | 不影响业务逻辑的配置修改（端口环境变量、路径修复等） |
| **中风险** | 暂停确认，用户选择是否执行 | 改变请求路径、路由挂载方式等可能影响功能的修改 |
| **高风险** | 暂停确认，用户选择是否执行 | 改变通信方式、数据库连接、构建逻辑等重大修改 |

### 3.5 插件示例

```markdown
# Go 端口修复规则

## 问题描述
Go 项目中硬编码监听端口，无法通过环境变量动态指定。

## 检测方法
- 搜索代码中 `http.ListenAndServe()` 调用
- 检查端口值是否为字面量

## 修复示例

### 修复前
```go
http.ListenAndServe(":8080", nil)
```

### 修复后
```go
port := os.Getenv("PORT")
if port == "" {
    port = "8080"
}
http.ListenAndServe(":"+port, nil)
```

## 风险分级
低风险 — 不影响业务逻辑，纯配置修改
```

---

## 4. Dockerfile 插件开发

### 4.1 用途

Dockerfile 插件用于扩展 Dockerfile 生成策略。当内置模板无法满足某种项目类型时，通过插件提供 Dockerfile 生成策略。

### 4.2 文件位置

```
plugins/dockerfiles/{language}.md
```

### 4.3 插件文件格式

每个 Dockerfile 插件需包含：

1. **适用条件** — 什么项目类型使用此 Dockerfile 策略
2. **决策树** — 生成 Dockerfile 的决策逻辑
3. **Dockerfile 模板** — 模板代码（使用 `{images.*.image}` 等变量占位）

### 4.4 决策树遵循

Dockerfile 插件的决策逻辑必须遵循内置决策树的结构：

```
输入：Analyzer 的分析结果
    │
    ├─ 1. 基础镜像选什么？
    ├─ 2. 需要构建步骤吗？
    ├─ 3. 依赖安装策略？
    ├─ 4. 端口暴露？
    ├─ 5. 启动命令？
    ├─ 6. 路径前缀注入？
    └─ 7. 特殊依赖？
```

### 4.5 插件示例

```markdown
# Rust 项目 Dockerfile 生成策略

## 适用条件
Analyzer 输出 `custom_type: "rust"` 时使用。

## 决策树
1. 基础镜像 → rust:1.75-slim（构建）+ debian:bookworm-slim（运行）
2. 构建步骤 → cargo build --release
3. 依赖安装 → cargo install --path .
4. 端口暴露 → 使用 Analyzer 识别的 listen_port
5. 启动命令 → ./target/release/{binary_name}
6. 路径前缀 → 不需要（纯 API 后端）
7. 特殊依赖 → 如需 OpenSSL，安装 libssl-dev

## Dockerfile 模板
```dockerfile
FROM rust:1.75-slim AS builder
WORKDIR /app
COPY Cargo.toml Cargo.lock ./
RUN cargo build --release || true
COPY . .
RUN cargo build --release

FROM debian:bookworm-slim
RUN apt-get update && apt-get install -y libssl3 && rm -rf /var/lib/apt/lists/*
WORKDIR /app
COPY --from=builder /app/target/release/{binary} .
EXPOSE {listen_port}
CMD ["./{binary}"]
```
```

---

## 5. Hook 插件开发（钩子）

### 5.1 用途

Hook 插件用于在部署流程的特定时机执行自定义操作，如发送通知、触发 CI/CD 流水线等。

### 5.2 文件位置

```
plugins/hooks/{hook-name}.md
```

### 5.3 触发时机

Hook 插件可在以下时机触发：

| 时机 | 说明 | 典型用途 |
|------|------|---------|
| `pre-deploy` | 部署开始前 | 环境检查、备份 |
| `post-analyze` | 项目分析完成后 | 通知分析结果 |
| `post-fix` | 代码修复完成后 | 提交修复记录 |
| `post-build` | Docker 构建完成后 | 通知构建结果 |
| `post-deploy` | 部署成功后 | 发送 Slack 通知 |
| `on-failure` | 部署失败时 | 发送告警 |
| `on-remove` | 应用删除时 | 清理外部资源 |

### 5.4 插件文件格式

每个 Hook 插件需包含：

1. **触发时机** — 在哪个阶段触发
2. **触发条件** — 满足什么条件时执行
3. **执行操作** — 执行什么操作
4. **配置方式** — 需要哪些配置参数

### 5.5 配置方式

Hook 可通过项目配置 `.publish.json` 或用户配置 `~/.publish/config.json` 中的 `hooks` 字段配置：

```json
{
  "hooks": {
    "slack-notify": {
      "enabled": true,
      "webhook_url": "https://hooks.slack.com/services/xxx",
      "channel": "#deployments"
    }
  }
}
```

### 5.6 插件示例

```markdown
# Slack 部署通知钩子

## 触发时机
post-deploy（部署成功后）

## 触发条件
- 配置中 `hooks.slack-notify.enabled` 为 `true`
- 部署健康检查通过

## 执行操作
通过 curl 发送 Slack Webhook 通知：

```bash
curl -X POST -H 'Content-type: application/json' \
  --data "{\"text\":\"✅ 应用 {app_name} 部署成功！\\n访问地址：{url}\"}" \
  {webhook_url}
```

## 配置方式
在 `~/.publish/config.json` 中添加：
```json
{
  "hooks": {
    "slack-notify": {
      "enabled": true,
      "webhook_url": "https://hooks.slack.com/services/xxx",
      "channel": "#deployments"
    }
  }
}
```
```

---

## 6. Deploy Strategy 插件开发（部署策略）

### 6.1 用途

Deploy Strategy 插件用于提供替代的部署方式。默认使用 `docker-nginx` 策略（Docker 容器 + Nginx 网关），通过插件可扩展为 PM2、Kubernetes 等部署方式。

### 6.2 文件位置

```
plugins/deploy-strategies/{strategy-name}.md
```

### 6.3 接口规范

Deploy Strategy 插件必须实现以下接口（以 Markdown 描述，AI 理解并执行）：

| 接口方法 | 说明 | 必填 |
|---------|------|------|
| `init(config)` | 初始化部署环境（创建网络、目录等） | 是 |
| `deploy(app_meta, dockerfile)` | 部署应用（构建镜像、启动容器/进程） | 是 |
| `health_check(app_id)` | 健康检查 | 是 |
| `stop(app_id)` | 停止应用 | 是 |
| `restart(app_id)` | 重启应用 | 是 |
| `remove(app_id)` | 删除应用 | 是 |
| `logs(app_id, lines)` | 查看日志 | 是 |
| `list()` | 列出所有应用 | 是 |
| `route(app_id, inner_port)` | 配置访问路由 | 否（docker-nginx 需要） |

### 6.4 配置方式

在 `~/.publish/config.json` 或 `config/defaults.json` 中通过 `deploy_strategy` 字段选择策略：

```json
{
  "deploy_strategy": "pm2"
}
```

AI 读取 `deploy_strategy` 字段后，从 `plugins/deploy-strategies/` 目录加载对应的插件。

### 6.5 插件示例（PM2 策略）

```markdown
# PM2 部署策略

## 策略标识
`pm2`

## 适用场景
- 不使用 Docker 的环境
- Node.js 应用直接以 PM2 进程管理器运行
- 需要 SSH 直连服务器执行 Node.js 进程

## init(config)
- 确保服务器已安装 Node.js 和 PM2
- 创建部署目录 /home/deploy/apps/

## deploy(app_meta, dockerfile)
PM2 策略不使用 Dockerfile，直接部署 Node.js 应用：

```bash
# 上传代码
scp -r . deploy@{host}:/home/deploy/apps/{app_id}/

# 安装依赖并启动
ssh deploy@{host} "cd /home/deploy/apps/{app_id} && npm ci --production && PORT={inner_port} pm2 start server.js --name {app_id}"
```

## health_check(app_id)
```bash
ssh deploy@{host} "pm2 status {app_id} | grep online"
```

## stop(app_id)
```bash
ssh deploy@{host} "pm2 stop {app_id}"
```

## restart(app_id)
```bash
ssh deploy@{host} "pm2 restart {app_id}"
```

## remove(app_id)
```bash
ssh deploy@{host} "pm2 delete {app_id} && rm -rf /home/deploy/apps/{app_id}"
```

## logs(app_id, lines)
```bash
ssh deploy@{host} "pm2 logs {app_id} --lines {lines} --nostream"
```

## list()
```bash
ssh deploy@{host} "pm2 list"
```

## route(app_id, inner_port)
PM2 策略仍可通过 Nginx 网关路由，但 proxy_pass 使用 127.0.0.1:{inner_port}。
```

---

## 7. 插件开发最佳实践

1. **遵循内置规范** — 插件输出格式必须与内置模块一致（JSON 字段名、风险分级标准等）
2. **使用配置变量** — Dockerfile 模板中使用 `{images.*.image}` 等变量，而非硬编码镜像名
3. **声明风险等级** — Fixer 插件必须声明风险等级，AI 按等级决定执行方式
4. **幂等性** — 插件操作应支持幂等执行（重复运行不出错）
5. **错误处理** — 插件应描述失败时的处理方式和回退方案
6. **文档完善** — 每个插件应包含用途说明、适用条件、使用示例
