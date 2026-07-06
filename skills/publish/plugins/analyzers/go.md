# Go 项目识别规则

> 本插件扩展 Analyzer 模块，新增 Go 项目类型的识别能力。当项目根目录存在 `go.mod` 时触发此识别规则。

---

## 1. 识别信号

| 信号 | 说明 |
|------|------|
| 存在 `go.mod` | Go 模块文件，确定项目为 Go 语言 |
| 存在 `main.go` 或 `cmd/` 目录 | 二进制项目入口 |
| `go.mod` 含 Web 框架依赖 | 判断具体框架（gin / echo / fiber / chi 等） |
| 存在 `Dockerfile` | 用户可能已自定义构建方式 |

---

## 2. 分析要点

### 2.1 读取 go.mod

```go
module github.com/user/my-go-app

go 1.21

require (
    github.com/gin-gonic/gin v1.9.1
    github.com/jackc/pgx/v5 v5.5.0
)
```

- 从 `module` 行获取模块路径和项目名
- 从 `require` 块判断使用的 Web 框架
- 检查 `require` 中是否有数据库驱动（pgx / gorm / mongo-driver 等）

### 2.2 读取入口文件

```go
// main.go
package main

import (
    "github.com/gin-gonic/gin"
    "os"
)

func main() {
    r := gin.Default()
    r.GET("/", func(c *gin.Context) {
        c.JSON(200, gin.H{"message": "hello"})
    })
    
    port := os.Getenv("PORT")
    if port == "" {
        port = "8080"  // 确定监听端口
    }
    r.Run(":" + port)
}
```

- 搜索 `r.Run()` / `http.ListenAndServe()` / `http.Server{}` 调用确定监听端口
- 检查是否使用 `os.Getenv("PORT")` 读取环境变量端口

### 2.3 框架识别

| 依赖 | 框架 | 说明 |
|------|------|------|
| `github.com/gin-gonic/gin` | Gin | 最流行的 Go Web 框架 |
| `github.com/labstack/echo` | Echo | 高性能极简框架 |
| `github.com/gofiber/fiber` | Fiber | Express 风格框架 |
| `github.com/go-chi/chi` | Chi | 轻量级路由框架 |
| `github.com/gorilla/mux` | Gorilla Mux | 传统路由库 |
| `net/http`（标准库） | 标准库 HTTP | Go 内置 HTTP 服务器 |

### 2.4 数据库依赖检测

| 依赖 | 数据库类型 |
|------|-----------|
| `github.com/jackc/pgx` | PostgreSQL |
| `github.com/jmoiron/sqlx` + `lib/pq` | PostgreSQL |
| `gorm.io/gorm` + `gorm.io/driver/postgres` | PostgreSQL |
| `gorm.io/gorm` + `gorm.io/driver/mysql` | MySQL |
| `github.com/go-sql-driver/mysql` | MySQL |
| `go.mongodb.org/mongo-driver` | MongoDB |
| `github.com/redis/go-redis` | Redis |
| `github.com/mattn/go-sqlite3` | SQLite |

### 2.5 路径前缀策略

Go 后端服务通常为纯 API 后端，Nginx 自动剥离路径前缀，不需要路径修复。

如果应用有静态文件托管（如 `r.Static()` / `http.FileServer()`），则需要 `APP_PREFIX` 注入（中风险确认）。

---

## 3. 输出 JSON 格式

### 3.1 Gin 服务（典型）

```json
{
  "app_type": "custom",
  "custom_type": "go",
  "framework": "gin",
  "language": "go",
  "entry_file": "main.go",
  "listen_port": 8080,
  "build_required": true,
  "build_command": "go build -o my-go-app",
  "start_command": "./my-go-app",
  "needs_database": false,
  "database_type": "none",
  "has_frontend": false,
  "has_dockerfile": false,
  "needs_path_fix": false,
  "path_fix_strategy": "none",
  "notes": "Go Gin Web 服务，监听 8080 端口，无数据库依赖，需 go build 编译为二进制"
}
```

### 3.2 Echo 服务 + 数据库

```json
{
  "app_type": "custom",
  "custom_type": "go",
  "framework": "echo + gorm",
  "language": "go",
  "entry_file": "main.go",
  "listen_port": 3000,
  "build_required": true,
  "build_command": "go build -o my-app",
  "start_command": "./my-app",
  "needs_database": true,
  "database_type": "postgresql",
  "has_frontend": false,
  "has_dockerfile": false,
  "needs_path_fix": false,
  "path_fix_strategy": "none",
  "notes": "Go Echo + PostgreSQL 服务，使用 GORM ORM，需 docker compose 编排，监听 3000 端口"
}
```

### 3.3 标准库 HTTP 服务

```json
{
  "app_type": "custom",
  "custom_type": "go",
  "framework": "net/http",
  "language": "go",
  "entry_file": "main.go",
  "listen_port": 8080,
  "build_required": true,
  "build_command": "go build -o my-app",
  "start_command": "./my-app",
  "needs_database": false,
  "database_type": "none",
  "has_frontend": false,
  "has_dockerfile": false,
  "needs_path_fix": false,
  "path_fix_strategy": "none",
  "notes": "Go 标准库 HTTP 服务，监听 8080 端口，使用 net/http 内置路由"
}
```

### 3.4 Go 库项目（不适用部署）

```json
{
  "app_type": "custom",
  "custom_type": "go",
  "framework": "none",
  "language": "go",
  "entry_file": "",
  "listen_port": 0,
  "build_required": true,
  "build_command": "go build ./...",
  "start_command": null,
  "needs_database": false,
  "database_type": "none",
  "has_frontend": false,
  "has_dockerfile": false,
  "needs_path_fix": false,
  "path_fix_strategy": "none",
  "notes": "Go 库项目（无 main 包），不可直接部署，需用户确认"
}
```

> **注意**：如果项目中没有 `package main` 的 `.go` 文件，说明是库项目而非可执行程序，AI 应提示用户该项目无法直接部署。

---

## 4. 端口检测规则

Go 项目中端口检测的常见写法：

```go
// 写法 1：Gin 框架
r := gin.Default()
r.Run(":8080")  // 或 r.Run(":" + port)

// 写法 2：Echo 框架
e := echo.New()
e.Start(":8080")  // 或 e.Start(":" + port)

// 写法 3：标准库 http
http.ListenAndServe(":8080", nil)
// 或
srv := &http.Server{Addr: ":8080", Handler: mux}
srv.ListenAndServe()

// 写法 4：从环境变量读取
port := os.Getenv("PORT")
if port == "" {
    port = "8080"
}
http.ListenAndServe(":"+port, nil)
```

AI 应识别所有绑定端口的写法，并确定监听端口。

---

## 5. CGO 依赖检测

Go 项目可能依赖 CGO（如使用 `go-sqlite3` 或 `mattn/go-sqlite3`），构建时需要 C 编译器：

```go
// go.mod 中有以下依赖时需要 CGO
require (
    github.com/mattn/go-sqlite3 v1.14.18  // 需要 CGO
)
```

**影响**：
- Dockerfile 构建阶段需安装 `gcc` / `musl-dev`（alpine）或 `gcc` / `libc6-dev`（debian）
- 交叉编译时需设置 `CGO_ENABLED=1` 和对应的目标平台编译器

AI 在检测到 CGO 依赖时，应在 `notes` 字段中标注，以便 Dockerfile 生成阶段正确配置编译环境。
