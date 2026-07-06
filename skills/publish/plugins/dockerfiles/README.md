# Dockerfile 生成策略插件

> 自定义 Dockerfile 生成策略插件目录。每个 `.md` 文件定义一种项目类型的 Dockerfile 生成策略，扩展核心 [dockerfiles.md](../../dockerfiles.md) 的生成能力。

---

## 用途

核心 `dockerfiles.md` 内置了静态站点、Node.js Express、Python FastAPI、Next.js、前后端分离、全栈+数据库、TypeScript 等项目类型的 Dockerfile 模板。当需要为 Rust、Go、Java 等核心未覆盖的语言生成 Dockerfile 时，通过在本目录放置插件文件来扩展生成能力。

## 约束

所有插件必须遵循核心 `dockerfiles.md` 的决策树和规范：

1. **决策树一致**：基础镜像选型、构建步骤判断、依赖安装策略、端口暴露、启动命令等决策逻辑需与核心 dockerfiles.md 第 1 节的决策树保持一致
2. **镜像引用规范**：所有基础镜像从 config 的 `images` 字段读取，不得硬编码镜像名
3. **路径前缀注入**：`needs_path_fix=true` 时需注入 `ENV APP_PREFIX=/app/{app_id}`
4. **多阶段构建**：需要编译的项目（如 Rust、Go、Java）应使用多阶段构建减小镜像体积
5. **.dockerignore**：需配合生成 `.dockerignore` 文件

## 镜像引用规范

插件中引用基础镜像时，必须从 config 的 `images` 字段读取：

```dockerfile
# 正确：从 config 读取
FROM {images.rust.image}

# 错误：硬编码镜像名
FROM rust:1.75-alpine
```

如需使用新的镜像类型（如 Rust、Go），需在 config 的 `images` 字段中添加对应配置：

```json
{
  "images": {
    "rust": { "image": "rust:1.75-alpine" },
    "go": { "image": "golang:1.21-alpine" }
  }
}
```

> 如设置了 `registry.prefix`，镜像引用自动加上前缀。

## 插件格式

每个 `.md` 文件定义一种 Dockerfile 生成策略，需包含以下结构：

```markdown
# {项目类型} Dockerfile 生成策略

## 适用条件

{项目类型判断条件}

## Dockerfile 模板

{Dockerfile 模板，镜像引用使用 {images.xxx.image} 格式}

## 关键说明

{模板说明和注意事项}
```

## 示例：rust-dockerfile.md

以下是一个 Rust 项目的 Dockerfile 生成策略插件示例（文件名 `rust-dockerfile.md`）：

```markdown
# Rust Dockerfile 生成策略

## 适用条件

Project Analyzer 输出 `app_type: "rust"` 时适用。

## Dockerfile 模板

# 阶段一：编译
FROM {images.rust.image} AS builder
WORKDIR /app
COPY Cargo.toml Cargo.lock ./
RUN mkdir src && echo 'fn main() {}' > src/main.rs && cargo build --release
COPY . .
RUN cargo build --release

# 阶段二：运行
FROM {images.rust.image}
WORKDIR /app
COPY --from=builder /app/target/release/{binary_name} ./
EXPOSE 8080
CMD ["./{binary_name}"]

## 关键说明

- 多阶段构建：编译阶段使用完整 Rust 镜像，运行阶段仅复制二进制
- 先 COPY Cargo.toml 再构建依赖，利用 Docker 层缓存
- {binary_name} 由 Project Analyzer 从 Cargo.toml 的 [[bin]] 段落识别
- Rust Web 服务通常不需要 APP_PREFIX（Nginx 自动剥离前缀）
```

## 插件加载机制

AI 在 Dockerfile 生成阶段（步骤 3）自动扫描 `plugins/dockerfiles/` 目录下的所有 `.md` 文件。匹配流程：

```
1. 优先使用核心 dockerfiles.md 的模板
2. 核心模板未覆盖的 app_type → 逐个加载 plugins/dockerfiles/*.md 插件
3. 插件适用条件匹配 → 使用插件的 Dockerfile 模板
4. AI 在模板基础上根据项目分析结果微调（端口、启动命令等）
```
