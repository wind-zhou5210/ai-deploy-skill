# 代码修复详细规则

> 本文档定义 Code Fixer 模块的修复策略、风险分级和安全机制。AI 检测 vibecoding 产出代码中的常见部署障碍，按风险等级决定自动执行或暂停确认。V4.0 新增路径前缀注入修复能力。

---

## 1. 五类问题修复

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

// AI 修复为（同源访问 + 路径前缀，V4.0）：
const API_BASE = '/app/{app_id}'
fetch(`${API_BASE}/api/users`)
axios.defaults.baseURL = '/app/{app_id}'
axios.get(`${API_BASE}/api/data`)
const ws = new WebSocket(`ws://${window.location.host}/app/{app_id}`)
```

**修复原则：**
- 如果前后端部署在同一容器中（后端托管前端静态文件），改为同源 + 路径前缀访问
- 如果前后端分离部署在不同容器中，改为读取环境变量：`process.env.API_URL || ''`

**AI 优势：** 理解前端的 API 调用模式，知道哪些需要改、哪些不该改（如第三方 API 地址不应修改）。

---

### 1.3 HTML/CSS 绝对路径

**问题：** 静态站点的 HTML/CSS 文件中使用绝对路径（`/style.css`），在 Nginx 路径前缀模式下资源加载失败。

**检测方法：**
- AI 扫描所有 `.html` 和 `.css` 文件
- HTML：检查 `<link href="/...">` / `<script src="/...">` / `<img src="/...">` 标签
- CSS：检查 `url(/...)` 引用
- 排除以 `http://` / `https://` / `//` 开头的路径（这些是外部资源）

**HTML 修复示例：**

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

**CSS 修复示例：**

```css
/* AI 检测到的绝对路径 */
background: url(/images/bg.jpg);
background-image: url(/assets/hero.png);

/* AI 修复为相对路径 */
background: url(../images/bg.jpg);
background-image: url(../assets/hero.png);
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

### 1.5 路径前缀注入（V4.0 新增）

**问题：** V4.0 中所有应用通过 Nginx 按路径前缀 `/app/{app_id}/` 转发。即使 Nginx 自动剥离前缀，应用返回的 HTML 中绝对路径资源引用仍会断裂（浏览器按原始 URL 请求 `/style.css`，但正确路径是 `/app/{app_id}/style.css`）。

**前置条件：** Project Analyzer 输出 `needs_path_fix: true` 时执行。

**修复流程：**

```
1. 计算 app_path = /app/{app_id}/

2. 根据 app_type 选择修复策略：
   ├─ static → 修复 HTML/CSS 绝对路径（见 1.3）
   ├─ nextjs → 注入 next.config.js basePath
   ├─ nuxt → 注入 nuxt.config.js router.base
   ├─ vite/react → 注入 vite.config.js base
   ├─ express → 注入 APP_PREFIX 使用代码（中风险确认）
   └─ frontend-backend → 前端注入 base + 后端 API 路径修复（中风险确认）

3. 低风险自动执行，中风险暂停确认

4. 修复后验证：扫描代码中是否还有未处理的绝对路径
```

#### 1.5.1 纯静态站点

**策略**：HTML/CSS 绝对路径 → 相对路径（低风险，自动执行）

详见 1.3 节。修复后扫描验证无以 `/` 开头的资源引用（排除 CDN 和协议绝对路径）。

#### 1.5.2 Next.js

**策略**：注入 `basePath` 配置（低风险，自动执行）

**检测**：存在 `next.config.js` 或 `next.config.mjs`

**修复**：注入或合并 basePath 配置

```javascript
// next.config.js（Skill 自动注入或合并）
/** @type {import('next').NextConfig} */
const nextConfig = {
  basePath: '/app/app-001',  // 路径前缀
}

module.exports = nextConfig
```

Next.js 设置 basePath 后自动处理：
- 所有 `<Link>` 组件自动加前缀
- 所有 `<Image>`、`<Script>` 组件自动加前缀
- `/api/*` 路由自动适配
- `next/router` 的 push/replace 自动加前缀

**无需修改业务代码。**

#### 1.5.3 Nuxt.js

**策略**：注入 `router.base` 配置（低风险，自动执行）

**检测**：存在 `nuxt.config.js` 或 `nuxt.config.ts`

**修复**：

```javascript
// nuxt.config.js（Skill 自动注入）
export default {
  router: {
    base: '/app/app-001/'
  }
}
```

Nuxt.js 设置 router base 后自动处理所有路由和资源引用的前缀。

#### 1.5.4 React + Vite

**策略**：注入 `base` 配置（低风险，自动执行）

**检测**：存在 `vite.config.js` 或 `vite.config.ts`

**修复**：

```javascript
// vite.config.js（Skill 自动注入）
import { defineConfig } from 'vite'

export default defineConfig({
  base: '/app/app-001/',  // 所有静态资源自动加前缀
})
```

Vite 设置 base 后，构建产物的所有资源引用自动加前缀。

#### 1.5.5 前后端分离

**策略**：前端注入 base + API 调用路径修复（中风险，暂停确认）

**检测**：项目同时存在 `client/` 和 `server/` 目录

**修复**：

```javascript
// 1. 前端注入 Vite base（低风险，自动执行）
// vite.config.js
export default defineConfig({
  base: '/app/app-001/',
})

// 2. API 调用路径修复（中风险，暂停确认）
// 修复前：
const API_BASE = 'http://localhost:3001'
fetch('/api/users')
axios.defaults.baseURL = 'http://localhost:3001'

// 修复后：
const API_BASE = '/app/app-001'  // 同源 + 路径前缀
fetch(`${API_BASE}/api/users`)
axios.defaults.baseURL = '/app/app-001'
```

#### 1.5.6 Express 应用

**策略**：注入 `APP_PREFIX` 环境变量（中风险，暂停确认）

**检测**：Express/Koa/Fastify 后端服务，有静态文件托管或路由挂载

**修复**：

```javascript
// Skill 自动注入 APP_PREFIX 使用代码
// docker run 时注入 -e APP_PREFIX=/app/app-001

// 应用代码修改（Skill 自动注入）：
const APP_PREFIX = process.env.APP_PREFIX || ''

// 静态文件托管加前缀
app.use(APP_PREFIX, express.static('public'))

// 路由挂载加前缀
app.use(APP_PREFIX, router)

// API 路由
app.use(APP_PREFIX + '/api', apiRouter)
```

**同时**在 Dockerfile 中注入 `ENV APP_PREFIX=/app/{app_id}`，在 `docker run` 时注入 `-e APP_PREFIX=/app/{app_id}`。

#### 1.5.7 已有 Dockerfile 的路径处理

**策略**：评估现有构建逻辑（中风险，暂停确认）

**检测**：项目已有 `Dockerfile`

**处理**：
1. AI 读取现有 Dockerfile，理解构建逻辑
2. 检查是否已处理路径前缀（如已有 base 配置或 APP_PREFIX）
3. 如未处理，根据应用类型建议注入路径前缀修复
4. 展示修改内容 + 风险说明，等待用户确认

---

## 2. 风险分级标准

AI 修复代码时遵循**智能判断模式**——低风险修改自动执行，中风险修改暂停确认，高风险修改暂停等待用户确认。

### 2.1 低风险（自动执行，事后告知）

| 修改类型 | 示例 | 理由 |
|---------|------|------|
| 端口写死 → 环境变量 | `app.listen(3000)` → `app.listen(process.env.PORT \|\| 3000)` | 不影响业务逻辑，纯配置修改 |
| HTML 绝对路径 → 相对路径 | `/style.css` → `./style.css` | 不影响功能，仅修正路径引用 |
| CSS 绝对路径 → 相对路径 | `url(/images/x.jpg)` → `url(../images/x.jpg)` | 不影响功能，仅修正资源引用 |
| Next.js basePath 注入 | 注入 `basePath: '/app/app-001'` | 框架内置能力，自动处理所有前缀 |
| Nuxt.js router base 注入 | 注入 `router: { base: '/app/app-001/' }` | 框架内置能力，自动处理所有前缀 |
| Vite base 注入 | 注入 `base: '/app/app-001/'` | 构建工具内置能力，自动处理资源前缀 |

**处理方式：** AI 自动执行修改，完成后告知用户改了什么。

### 2.2 中风险（暂停确认，用户选择是否执行）

| 修改类型 | 示例 | 理由 |
|---------|------|------|
| API 调用路径修复 | `fetch('/api/x')` → `fetch('/app/app-001/api/x')` | 改变请求路径，可能影响功能 |
| Express APP_PREFIX 注入 | `app.use(express.static('public'))` → `app.use(APP_PREFIX, ...)` | 修改路由挂载方式，影响应用行为 |
| 已有 Dockerfile 路径处理 | 评估并修改现有构建逻辑 | 构建逻辑变更，可能出错 |

**处理方式：** AI 暂停，列出修改内容和风险说明，询问用户是否执行。

### 2.3 高风险（暂停确认，用户选择是否执行）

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
