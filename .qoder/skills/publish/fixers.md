# 代码修复详细规则

> 本文档定义 Code Fixer 模块的修复策略、风险分级和安全机制。AI 检测 vibecoding 产出代码中的常见部署障碍，按风险等级决定自动执行或暂停确认。

---

## 1. 四类问题修复

### 1.1 端口写死

**问题：** 代码中硬编码监听端口，无法通过环境变量动态指定。

**检测方法：**
- AI 搜索代码中所有 `listen()` 调用
- 检查 `app.listen(port)` / `uvicorn.run(..., port=...)` 等写法
- 判断端口值是否为字面量（非 `process.env.PORT`）

**修复示例：**

```javascript
// === Node.js / Express ===

// AI 检测到的各种写法：
app.listen(3000)                              // Express 标准写法
app.listen(3000, () => console.log('started')) // Express 带回调
const server = app.listen(3000)               // 赋值给变量
http.createServer(app).listen(3000)           // http 模块

// AI 修复为：
app.listen(process.env.PORT || 3000)
app.listen(process.env.PORT || 3000, () => console.log('started'))
const server = app.listen(process.env.PORT || 3000)
http.createServer(app).listen(process.env.PORT || 3000)
```

```python
# === Python / FastAPI ===

# AI 检测到的写法：
uvicorn.run(app, host="0.0.0.0", port=8000)
uvicorn.run("main:app", host="0.0.0.0", port=8000)

# AI 修复为：
import os
uvicorn.run(app, host="0.0.0.0", port=int(os.environ.get("PORT", 8000)))
uvicorn.run("main:app", host="0.0.0.0", port=int(os.environ.get("PORT", 8000)))
```

```python
# === Python / Flask ===

# AI 检测到的写法：
app.run(host="0.0.0.0", port=5000)

# AI 修复为：
import os
app.run(host="0.0.0.0", port=int(os.environ.get("PORT", 5000)))
```

**AI 优势：** 能理解不同框架的端口写法差异，而非依赖固定正则表达式。

---

### 1.2 API 地址写死

**问题：** 前后端分离项目中，前端代码硬编码后端 API 地址（如 `localhost:3001`），部署后无法访问。

**检测方法：**
- AI 搜索前端代码中的 `fetch()` / `axios` / `XMLHttpRequest` 调用
- 检查 `baseURL` / `API_BASE` / `API_URL` 等变量定义
- 识别 `http://localhost:PORT` 或 `http://127.0.0.1:PORT` 模式

**修复示例：**

```javascript
// AI 检测到的写死地址：
const API_BASE = 'http://localhost:3001'
fetch('http://localhost:3001/api/users')
axios.defaults.baseURL = 'http://localhost:3001'
axios.get('http://localhost:3001/api/data')
const ws = new WebSocket('ws://localhost:3001')

// AI 修复为（同源访问，前后端在同一容器内）：
const API_BASE = ''
fetch('/api/users')
axios.defaults.baseURL = ''
axios.get('/api/data')
const ws = new WebSocket(`ws://${window.location.host}`)
```

**修复原则：**
- 如果前后端部署在同一容器中（后端托管前端静态文件），改为同源访问
- 如果前后端分离部署在不同容器中，改为读取环境变量：`process.env.API_URL || ''`

**AI 优势：** 理解前端的 API 调用模式，知道哪些需要改、哪些不该改（如第三方 API 地址不应修改）。

---

### 1.3 HTML 绝对路径

**问题：** 静态站点的 HTML 文件中使用绝对路径（`/style.css`），在非根路径部署时资源加载失败。

**检测方法：**
- AI 扫描所有 `.html` 文件
- 检查 `<link href="/...">` / `<script src="/...">` / `<img src="/...">` 标签
- 排除以 `http://` / `https://` / `//` 开头的路径（这些是外部资源）

**修复示例：**

```html
<!-- AI 检测到的绝对路径 -->
<link href="/style.css" />
<link href="/css/main.css" />
<img src="/images/logo.png" />
<script src="/js/app.js"></script>
<link href="/favicon.ico" />

<!-- AI 修复为相对路径 -->
<link href="./style.css" />
<link href="./css/main.css" />
<img src="./images/logo.png" />
<script src="./js/app.js"></script>
<link href="./favicon.ico" />
```

**不修改的情况：**
- `http://` / `https://` 开头 → 外部资源
- `//` 开头 → 协议相对 URL
- `data:` 开头 → 内联资源
- `#` 开头 → 锚点

---

### 1.4 数据库连接写死

**问题：** 代码中硬编码数据库连接信息（主机、端口、用户名、密码），部署到容器后无法连接数据库。

**检测方法：**
- AI 搜索代码中的数据库连接调用
- 检查 `Sequelize()` / `mongoose.connect()` / `createEngine()` / `PrismaClient()` 等
- 识别硬编码的 `host: 'localhost'` / `password: 'xxx'` 等模式
- 检查 `DATABASE_URL` 环境变量的使用情况

**修复示例：**

```javascript
// === Sequelize ===

// AI 检测到：
const db = new Sequelize('myapp', 'root', 'password', {
  host: 'localhost',
  dialect: 'mysql'
})

// AI 修复为：
const db = new Sequelize(
  process.env.DB_NAME || 'myapp',
  process.env.DB_USER || 'root',
  process.env.DB_PASSWORD || 'password',
  {
    host: process.env.DB_HOST || 'localhost',
    dialect: 'mysql'
  }
)
```

```javascript
// === Mongoose ===

// AI 检测到：
mongoose.connect('mongodb://localhost:27017/myapp')

// AI 修复为：
mongoose.connect(process.env.DATABASE_URL || 'mongodb://localhost:27017/myapp')
```

```javascript
// === Prisma ===

// AI 检测到 schema.prisma 中：
datasource db {
  provider = "postgresql"
  url      = "postgresql://user:pass@localhost:5432/mydb"
}

// AI 修复为：
datasource db {
  provider = "postgresql"
  url      = env("DATABASE_URL")
}
```

```python
# === SQLAlchemy ===

# AI 检测到：
engine = create_engine('postgresql://user:pass@localhost:5432/mydb')

# AI 修复为：
import os
engine = create_engine(os.environ.get('DATABASE_URL', 'postgresql://user:pass@localhost:5432/mydb'))
```

---

## 2. 风险分级标准

AI 修复代码时遵循**智能判断模式**——低风险修改自动执行，高风险修改暂停等待用户确认。

### 2.1 低风险（自动执行，事后告知）

| 修改类型 | 示例 | 理由 |
|---------|------|------|
| 端口写死 → 环境变量 | `app.listen(3000)` → `app.listen(process.env.PORT \|\| 3000)` | 不影响业务逻辑，纯配置修改 |
| HTML 绝对路径 → 相对路径 | `/style.css` → `./style.css` | 不影响功能，仅修正路径引用 |

**处理方式：** AI 自动执行修改，完成后告知用户改了什么。

### 2.2 高风险（暂停确认，用户选择是否执行）

| 修改类型 | 示例 | 理由 |
|---------|------|------|
| API 地址修改 | `http://localhost:3001` → 同源 `""` | 改变前后端通信方式，可能影响功能 |
| 数据库连接修改 | 硬编码 `localhost` → `DATABASE_URL` 环境变量 | 涉及敏感配置，影响数据访问 |
| 多阶段构建 Dockerfile | 前后端分离项目的复杂构建逻辑 | 构建逻辑变更，可能出错 |
| 入口文件变更 | TypeScript 需先编译再运行 | 启动方式改变，影响应用行为 |
| 需要数据库容器 | 检测到 DB 依赖，需 docker compose 编排 | 基础设施变更，复杂度高 |

**处理方式：** AI 暂停，列出所有高风险修改，询问用户是否执行。

**高风险确认交互示例：**

```
AI: "检测到以下需要修改的内容（需确认）：
     1. API 地址写死 localhost:3001 → 建议改为同源访问
     2. 数据库连接硬编码 → 建议改为读取 DATABASE_URL
     是否执行这些修改？"
用户: "是"  → 执行修改，继续部署
用户: "否"  → 跳过该修改，继续部署（可能导致部署后功能异常）
用户: "只改第1个" → 选择性执行
```

---

## 3. 备份和回退机制

### 3.1 备份策略

**先备份原则：** 任何修复前，先将原始文件复制到 `.publish_backup/` 目录。

```
项目根目录/
├── src/
│   └── index.ts          ← 修复后的文件
├── .publish_backup/       ← 自动创建的备份目录
│   └── src/
│       └── index.ts      ← 原始文件副本
├── package.json
└── ...
```

**备份操作：**
```bash
# 修复前备份（每个文件独立备份）
mkdir -p .publish_backup/$(dirname {file_path})
cp {file_path} .publish_backup/{file_path}
```

### 3.2 回退机制

**触发条件：** 部署失败（构建失败或容器启动后健康检查不通过）。

**回退流程：**
```
1. 部署失败
   ↓
2. AI 检查 .publish_backup/ 是否存在
   ↓
3. 恢复原始文件：
   cp .publish_backup/{file_path} {file_path}
   ↓
4. 告知用户：
   "部署失败，已恢复原始代码。
    备份目录 .publish_backup/ 可手动检查或删除。"
   ↓
5. 用户修复后可重新执行 /publish
```

### 3.3 通用安全原则

1. **先备份**：修复前复制原始文件到 `.publish_backup/` 目录
2. **逐个修复**：每次修复后告知用户改了什么
3. **可回退**：部署失败时可从备份恢复原始代码
4. **不破坏功能**：只改部署相关的配置，不动业务逻辑

### 3.4 .publish_backup 清理

- 备份目录在 `.dockerignore` 中排除，不会打包进 Docker 镜像
- 部署成功后，AI 可提示用户是否清理备份目录
- 用户也可手动删除 `.publish_backup/` 目录

```dockerignore
# .dockerignore 中自动添加
.publish_backup
```
