# Rust 项目识别规则

> 本插件扩展 Analyzer 模块，新增 Rust 项目类型的识别能力。当项目根目录存在 `Cargo.toml` 时触发此识别规则。

---

## 1. 识别信号

| 信号 | 说明 |
|------|------|
| 存在 `Cargo.toml` | Rust 项目的包管理文件，确定项目为 Rust 语言 |
| 存在 `src/main.rs` | 二进制项目入口（可执行程序） |
| 存在 `src/lib.rs` | 库项目入口（库文件） |
| `Cargo.toml` 含 `[dependencies]` 中的 Web 框架 | 判断具体框架（actix-web / axum / rocket 等） |

---

## 2. 分析要点

### 2.1 读取 Cargo.toml

```toml
[package]
name = "my-rust-app"
version = "0.1.0"
edition = "2021"

[dependencies]
actix-web = "4.0"
tokio = { version = "1.0", features = ["full"] }
```

- 从 `[package].name` 获取项目名（用于二进制文件名）
- 从 `[dependencies]` 判断使用的 Web 框架
- 检查 `[dependencies]` 中是否有数据库驱动（diesel / sqlx / sea-orm）

### 2.2 读取入口文件

```rust
// src/main.rs
use actix_web::{App, HttpServer};

#[actix_web::main]
async fn main() -> std::io::Result<()> {
    HttpServer::new(|| App::new()
        .route("/", web::get().to(handler)))
        .bind(("0.0.0.0", 8080))?  // 确定监听端口
        .run()
        .await
}
```

- 搜索 `bind()` / `listen()` 调用确定监听端口
- 检查是否使用 `std::env::var("PORT")` 读取环境变量端口

### 2.3 框架识别

| 依赖 | 框架 | 说明 |
|------|------|------|
| `actix-web` | Actix-Web | 高性能 Web 框架 |
| `axum` | Axum | 基于 Tokio 的模块化框架 |
| `rocket` | Rocket | 易用型 Web 框架 |
| `warp` | Warp | 轻量级 Web 框架 |
| `poem` | Poem | 现代 Web 框架 |

### 2.4 数据库依赖检测

| 依赖 | 数据库类型 |
|------|-----------|
| `diesel` | PostgreSQL / MySQL / SQLite |
| `sqlx` | PostgreSQL / MySQL / SQLite |
| `sea-orm` | PostgreSQL / MySQL / SQLite |
| `mongodb` | MongoDB |
| `redis` | Redis |

### 2.5 路径前缀策略

Rust 后端服务通常为纯 API 后端，Nginx 自动剥离路径前缀，不需要路径修复。

如果应用有静态文件托管（如 `actix-files`），则需要 `APP_PREFIX` 注入（中风险确认）。

---

## 3. 输出 JSON 格式

### 3.1 Actix-Web 服务（典型）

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
  "start_command": "./target/release/my-rust-app",
  "needs_database": false,
  "database_type": "none",
  "has_frontend": false,
  "has_dockerfile": false,
  "needs_path_fix": false,
  "path_fix_strategy": "none",
  "notes": "Rust Actix-Web 服务，监听 8080 端口，无数据库依赖，需 cargo build --release 编译"
}
```

### 3.2 Axum 服务 + 数据库

```json
{
  "app_type": "custom",
  "custom_type": "rust",
  "framework": "axum + sqlx",
  "language": "rust",
  "entry_file": "src/main.rs",
  "listen_port": 3000,
  "build_required": true,
  "build_command": "cargo build --release",
  "start_command": "./target/release/my-app",
  "needs_database": true,
  "database_type": "postgresql",
  "has_frontend": false,
  "has_dockerfile": false,
  "needs_path_fix": false,
  "path_fix_strategy": "none",
  "notes": "Rust Axum + PostgreSQL 服务，使用 sqlx ORM，需 docker compose 编排，监听 3000 端口"
}
```

### 3.3 Rust 库项目（不适用部署）

```json
{
  "app_type": "custom",
  "custom_type": "rust",
  "framework": "none",
  "language": "rust",
  "entry_file": "src/lib.rs",
  "listen_port": 0,
  "build_required": true,
  "build_command": "cargo build --release",
  "start_command": null,
  "needs_database": false,
  "database_type": "none",
  "has_frontend": false,
  "has_dockerfile": false,
  "needs_path_fix": false,
  "path_fix_strategy": "none",
  "notes": "Rust 库项目（无 main.rs），不可直接部署，需用户确认"
}
```

> **注意**：如果项目只有 `src/lib.rs` 而无 `src/main.rs`，说明是库项目而非可执行程序，AI 应提示用户该项目无法直接部署。

---

## 4. 端口检测规则

Rust 项目中端口检测的常见写法：

```rust
// 写法 1：直接绑定端口
HttpServer::new(|| App::new())
    .bind(("0.0.0.0", 8080))?

// 写法 2：从环境变量读取
let port = std::env::var("PORT").unwrap_or("8080".to_string());
HttpServer::new(|| App::new())
    .bind(("0.0.0.0", port.parse::<u16>().unwrap()))?

// 写法 3：Axum 风格
let listener = tokio::net::TcpListener::bind("0.0.0.0:3000").await?;
axum::serve(listener, app).await?;
```

AI 应识别所有绑定端口的写法，并确定监听端口。
