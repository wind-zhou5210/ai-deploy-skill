# 项目分析详细规则

> 本文档定义 Project Analyzer 模块的分析策略、识别规则和输出格式。AI 通过语义理解项目代码，输出结构化元信息供后续模块使用。

---

## 1. 四维度分析策略

AI 通过四个维度递进式理解项目，而非简单的文件名匹配。

### 维度一：文件结构分析

扫描项目根目录，理解目录组织和技术栈：

```
扫描根目录文件和子目录
    │
    ├─ package.json 存在？
    │    → 读取 dependencies 和 devDependencies
    │    → 读取 scripts（build / start / dev）
    │    → 判断框架：next / nuxt / express / koa / vite / fastify
    │
    ├─ requirements.txt / pyproject.toml 存在？
    │    → 读取依赖列表
    │    → 判断框架：fastapi / flask / django
    │
    ├─ client/ + server/ 目录同时存在？
    │    → 判断为前后端分离项目
    │    → 分别分析 client 和 server 的技术栈
    │
    ├─ 只有 .html 文件，无构建配置？
    │    → 判断为纯静态站点
    │
    ├─ 已有 Dockerfile？
    │    → 用户可能已自定义，AI 读取并评估是否需要修改
    │
    └─ 其他文件（go.mod / pom.xml / Cargo.toml）
         → 对应语言项目（MVP 后支持）
```

### 维度二：代码入口分析

读取关键文件，理解应用如何启动：

```
Node.js 项目：
  - 读取 package.json 的 "main" 字段或 "scripts.start"
  - 读取入口文件（server.js / index.js / app.js）
  - 找到 app.listen() 调用，确定监听端口

Python 项目：
  - 查找 main.py / app.py / manage.py
  - 识别 uvicorn.run() / app.run() 调用
  - 确定框架和启动方式

全栈框架：
  - Next.js：next start（端口 3000）
  - Nuxt.js：nuxt start（端口 3000）
  - SvelteKit：node build/index.js（端口 3000）
```

### 维度三：依赖与数据库检测

分析代码中的数据库使用和外部依赖：

```
检测信号：
  - package.json 含 prisma / sequelize / typeorm / mongoose
  - requirements.txt 含 sqlalchemy / psycopg2 / pymongo
  - 代码中出现 DATABASE_URL / DB_HOST 等环境变量引用
  - 存在 prisma/schema.prisma 或 migrations 目录
  → 判断需要数据库
```

### 维度四：路径修复策略分析（V4.0 新增）

根据应用类型判断是否需要路径前缀注入，以及具体的修复策略。这是 V4.0 新增的分析维度，用于支持 Nginx 路径前缀转发模式。

```
路径修复策略判断：
  ├─ 纯静态站点（HTML/CSS/JS）
  │    → 需要相对路径修复（HTML/CSS 绝对路径 → 相对路径）
  │    → needs_path_fix: true, path_fix_strategy: "relative_path"
  │
  ├─ Next.js 全栈
  │    → 需要 basePath 注入（next.config.js）
  │    → needs_path_fix: true, path_fix_strategy: "basePath"
  │
  ├─ Nuxt.js 全栈
  │    → 需要 router base 注入（nuxt.config.js）
  │    → needs_path_fix: true, path_fix_strategy: "router_base"
  │
  ├─ React + Vite 前端
  │    → 需要 base 注入（vite.config.js）
  │    → needs_path_fix: true, path_fix_strategy: "vite_base"
  │
  ├─ 前后端分离（client + server）
  │    → 需要前端 base + API 路径修复
  │    → needs_path_fix: true, path_fix_strategy: "vite_base"
  │
  ├─ Express/Koa/Fastify（有静态文件托管或路由）
  │    → 需要 APP_PREFIX 环境变量注入
  │    → needs_path_fix: true, path_fix_strategy: "APP_PREFIX"
  │
  ├─ 纯 API 后端（无 HTML 页面）
  │    → 不需要路径修复（Nginx 自动剥离前缀）
  │    → needs_path_fix: false, path_fix_strategy: "none"
  │
  └─ 已有 Dockerfile
       → AI 评估现有路径处理逻辑
       → needs_path_fix: 待评估, path_fix_strategy: "evaluate"
```

**判断依据汇总：**

| 应用类型 | needs_path_fix | path_fix_strategy | 修复方式 |
|---------|---------------|-------------------|---------|
| 纯静态站点 | true | `relative_path` | HTML/CSS 绝对路径 → 相对路径 |
| Next.js | true | `basePath` | 注入 next.config.js basePath |
| Nuxt.js | true | `router_base` | 注入 nuxt.config.js router.base |
| React + Vite | true | `vite_base` | 注入 vite.config.js base |
| 前后端分离 | true | `vite_base` | 前端 base + API 路径修复 |
| Express（有静态托管） | true | `APP_PREFIX` | 注入 APP_PREFIX 环境变量 |
| 纯 API 后端 | false | `none` | 无需修复（Nginx 自动剥离前缀） |
| 已有 Dockerfile | 待评估 | `evaluate` | AI 评估现有路径处理 |

---

## 2. 各语言/框架识别规则

### 2.1 Node.js / Express

**识别信号：**
- 存在 `package.json`
- `dependencies` 含 `express` / `koa` / `fastify`
- 入口文件中有 `app.listen()` 调用

**分析要点：**
- 读取 `package.json` 的 `main` 或 `scripts.start` 确定入口文件
- 读取入口文件，找到 `listen()` 调用确定端口
- 检查是否有 `tsconfig.json`（TypeScript 项目需编译）
- 检查 `scripts.build` 是否存在（判断是否需要构建步骤）

**典型输出：**
```json
{
  "app_type": "nodejs",
  "framework": "express",
  "language": "javascript",
  "entry_file": "server.js",
  "listen_port": 3000,
  "build_required": false,
  "build_command": null,
  "start_command": "node server.js",
  "needs_database": false,
  "database_type": "none",
  "has_frontend": false,
  "has_dockerfile": false,
  "needs_path_fix": true,
  "path_fix_strategy": "APP_PREFIX",
  "notes": "Express 后端服务，监听 3000 端口，无数据库依赖"
}
```

### 2.2 Python / FastAPI

**识别信号：**
- 存在 `requirements.txt` 或 `pyproject.toml`
- 依赖含 `fastapi` / `flask` / `django`
- 入口文件中有 `uvicorn.run()` 或 `app.run()` 调用

**分析要点：**
- 确定框架类型（FastAPI / Flask / Django）
- 识别启动命令（`uvicorn main:app` / `flask run` / `python manage.py runserver`）
- 检查是否使用 `gunicorn`（生产环境推荐）
- 确定监听端口

**典型输出：**
```json
{
  "app_type": "python",
  "framework": "fastapi",
  "language": "python",
  "entry_file": "main.py",
  "listen_port": 8000,
  "build_required": false,
  "build_command": null,
  "start_command": "uvicorn main:app --host 0.0.0.0 --port 8000",
  "needs_database": false,
  "database_type": "none",
  "has_frontend": false,
  "has_dockerfile": false,
  "needs_path_fix": false,
  "path_fix_strategy": "none",
  "notes": "FastAPI 服务，uvicorn 启动，监听 8000 端口"
}
```

### 2.3 静态站点

**识别信号：**
- 项目根目录有 `.html` 文件
- 无 `package.json`（或 package.json 仅含 devDependencies 如 vite）
- 无后端入口文件（无 server.js / app.py 等）

**分析要点：**
- 确认是否为纯静态（HTML/CSS/JS 文件）
- 检查是否有构建步骤（如 Vite 构建）
- 如果有构建配置（vite.config.js），则需要先构建再部署 dist/

**典型输出：**
```json
{
  "app_type": "static",
  "framework": "none",
  "language": "html",
  "entry_file": "index.html",
  "listen_port": 80,
  "build_required": false,
  "build_command": null,
  "start_command": "nginx -g 'daemon off;'",
  "needs_database": false,
  "database_type": "none",
  "has_frontend": true,
  "has_dockerfile": false,
  "needs_path_fix": true,
  "path_fix_strategy": "relative_path",
  "notes": "纯静态站点，nginx 托管，无构建步骤"
}
```

### 2.4 全栈一体化（Next.js / Nuxt.js）

**识别信号：**
- `package.json` 的 `dependencies` 含 `next` / `nuxt` / `@sveltejs/kit`
- 有 `next.config.js` / `nuxt.config.ts` 等框架配置文件
- `scripts` 中有 `build` 和 `start` 命令

**分析要点：**
- 判断框架（Next.js / Nuxt / SvelteKit）
- 检查是否配置了 `standalone` 输出模式（Next.js 的 `output: 'standalone'`）
- 确认构建命令（`next build` / `nuxt build`）
- 确认启动命令（`next start` / `node .output/server/index.mjs`）
- 检查是否有 API 路由（Next.js 的 `app/api/` 或 `pages/api/`）

**典型输出：**
```json
{
  "app_type": "fullstack",
  "framework": "nextjs",
  "language": "javascript",
  "entry_file": ".next/standalone/server.js",
  "listen_port": 3000,
  "build_required": true,
  "build_command": "npm run build",
  "start_command": "node server.js",
  "needs_database": false,
  "database_type": "none",
  "has_frontend": true,
  "has_dockerfile": false,
  "needs_path_fix": true,
  "path_fix_strategy": "basePath",
  "notes": "Next.js 全栈应用，配置了 standalone 输出，需多阶段构建"
}
```

### 2.5 前后端分离

**识别信号：**
- 项目同时存在 `client/`（或 `frontend/`）和 `server/`（或 `backend/`）目录
- `client/` 有前端配置（package.json + vite/webpack）
- `server/` 有后端框架（express/fastapi 等）

**分析要点：**
- 分别分析 client 和 server 的技术栈
- 确定前端构建产物目录（dist/ / build/ / .output/）
- 确定后端入口和端口
- 检查后端是否有静态文件托管逻辑（如 `app.use(express.static('public'))`）
- 检查 API 地址是否写死（交给 Code Fixer 处理）

**典型输出：**
```json
{
  "app_type": "frontend-backend",
  "framework": "react-vite + express",
  "language": "javascript",
  "entry_file": "server/server.js",
  "listen_port": 3000,
  "build_required": true,
  "build_command": "cd client && npm ci && npm run build",
  "start_command": "node server.js",
  "needs_database": false,
  "database_type": "none",
  "has_frontend": true,
  "has_dockerfile": false,
  "needs_path_fix": true,
  "path_fix_strategy": "vite_base",
  "notes": "前后端分离项目，前端 React+Vite 构建到 dist/，后端 Express 托管静态文件"
}
```

### 2.6 全栈 + 数据库

**识别信号：**
- 满足全栈或前后端分离的条件
- 额外检测到数据库依赖信号

**分析要点：**
- 识别数据库类型（PostgreSQL / MySQL / MongoDB / SQLite）
- 检查 ORM/驱动（prisma / sequelize / sqlalchemy / pymongo）
- 检查是否有 migration 文件
- 确认数据库连接配置方式（环境变量 / 硬编码）

**典型输出：**
```json
{
  "app_type": "fullstack-db",
  "framework": "express + postgresql",
  "language": "javascript",
  "entry_file": "server.js",
  "listen_port": 3000,
  "build_required": false,
  "build_command": null,
  "start_command": "node server.js",
  "needs_database": true,
  "database_type": "postgresql",
  "has_frontend": false,
  "has_dockerfile": false,
  "needs_path_fix": true,
  "path_fix_strategy": "APP_PREFIX",
  "notes": "Express + PostgreSQL，使用 Prisma ORM，需 docker compose 编排"
}
```

### 2.7 TypeScript 项目

**识别信号：**
- 存在 `tsconfig.json`
- 入口文件为 `.ts` 扩展名
- `package.json` 的 devDependencies 含 `typescript` / `ts-node`

**分析要点：**
- 确定编译输出目录（`tsconfig.json` 的 `outDir`）
- 确定编译命令（`tsc` / `npm run build`）
- 确定运行入口（编译后的 `.js` 文件路径）
- 判断是否使用 `ts-node` 直接运行（生产环境不推荐）

**典型输出：**
```json
{
  "app_type": "nodejs",
  "framework": "express",
  "language": "typescript",
  "entry_file": "dist/index.js",
  "listen_port": 3000,
  "build_required": true,
  "build_command": "npm run build",
  "start_command": "node dist/index.js",
  "needs_database": false,
  "database_type": "none",
  "has_frontend": false,
  "has_dockerfile": false,
  "needs_path_fix": true,
  "path_fix_strategy": "APP_PREFIX",
  "notes": "Express + TypeScript，需先编译到 dist/ 再运行"
}
```

---

## 3. AI 输出 JSON 格式定义

AI 分析完成后，输出以下结构化 JSON。各字段含义：

| 字段 | 类型 | 必填 | 说明 |
|------|------|------|------|
| `app_type` | string | 是 | 应用类型：`static` / `nodejs` / `python` / `fullstack` / `frontend-backend` / `fullstack-db` |
| `framework` | string | 是 | 框架名称：`express` / `fastapi` / `nextjs` / `react-vite + express` 等 |
| `language` | string | 是 | 编程语言：`javascript` / `typescript` / `python` / `html` |
| `entry_file` | string | 是 | 启动入口文件路径（构建后的路径，如 `dist/index.js`） |
| `listen_port` | number | 是 | 应用监听的内部端口 |
| `build_required` | boolean | 是 | 是否需要构建步骤 |
| `build_command` | string\|null | 是 | 构建命令（不需要时为 null） |
| `start_command` | string | 是 | 启动命令 |
| `needs_database` | boolean | 是 | 是否需要数据库容器 |
| `database_type` | string | 是 | 数据库类型：`postgresql` / `mysql` / `mongodb` / `sqlite` / `none` |
| `has_frontend` | boolean | 是 | 是否包含前端资源 |
| `has_dockerfile` | boolean | 是 | 项目是否已有 Dockerfile |
| `notes` | string | 是 | AI 自然语言描述对项目的理解 |
| `needs_path_fix` | boolean | 是 | 是否需要路径前缀修复（V4.0 新增） |
| `path_fix_strategy` | string | 是 | 路径修复策略：`relative_path` / `basePath` / `router_base` / `vite_base` / `APP_PREFIX` / `none` / `evaluate`（V4.0 新增） |

---

## 4. AI 分析 vs 规则匹配的对比示例

AI 语义理解相比固定规则匹配的核心优势：

| 场景 | 规则匹配（旧方案） | AI 分析（V3.0） |
|------|-------------------|----------------|
| 项目有 package.json 但实际是纯前端 | 误判为 Node.js 后端 | AI 读代码发现没有后端逻辑，正确判断为前端站点 |
| Express 项目用了非标准入口文件 | 依赖 "main" 字段，可能缺失 | AI 读代码找到实际的 `listen()` 调用 |
| 项目同时有 Python 和 Node 配置 | 规则冲突 | AI 理解哪个是主服务、哪个是辅助脚本 |
| AI 生成的代码有非标准结构 | 规则无法覆盖 | AI 理解代码意图，做出合理判断 |
| Next.js 项目配置了 standalone 输出 | 用通用模板，镜像 200MB+ | AI 发现 standalone 配置，用多阶段构建，镜像 50MB |
| Node.js 项目依赖了 sharp（原生模块） | 用 alpine 镜像，构建失败 | AI 发现原生模块依赖，改用 slim 镜像 |
| Express 项目用了 ts-node（TypeScript） | 直接 node server.js 启动失败 | AI 发现有 tsconfig.json，先编译再运行 |
| 静态站点部署到 Nginx 路径前缀下 | 资源 404，页面样式丢失 | AI 检测到 HTML 绝对路径，自动修复为相对路径 |
| Next.js 部署到路径前缀下 | 路由和资源全部 404 | AI 自动注入 basePath 配置，框架自动处理前缀 |

**AI 分析的核心原则：** 不依赖文件名和字段名做判断，而是真正读取代码内容，理解代码在做什么，然后做出合理的分析结论。`notes` 字段用于记录 AI 的理解过程，便于后续模块决策和用户确认。
