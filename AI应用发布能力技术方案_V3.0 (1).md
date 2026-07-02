# AI 应用发布能力技术方案 V3.0

**AI 驱动的智能部署 Skill**

**Version：V3.0 | Status：Design | Date：2026-06-30**

基于 vibecoding 场景的 AI 智能部署方案——Skill 做智能判断，服务端做执行

---

## 1. 文档概述

### 1.1 版本演进

| 版本 | 核心思路 | 问题 |
|------|---------|------|
| V1.0（初始想法） | Skill + SSH/SCP 直连服务器 | 思路正确但缺乏 AI 智能参与的设计 |
| V2.0 | 服务端 5 模块全量方案 | Skill 退化为 HTTP 客户端，AI 价值丧失 |
| **V3.0（本文档）** | **AI Skill 做智能判断 + SSH 直连轻量服务器** | **Skill 充分发挥 AI 能力，服务端极简** |

### 1.2 核心设计理念

**让 AI 做 AI 擅长的事，让 Docker 做 Docker 擅长的事。**

- Skill（AI 驱动）：项目语义分析、代码问题修复、Dockerfile 定制生成、部署编排、自然语言交互
- 服务端：仅需 Docker，接收文件、构建镜像、运行容器

### 1.3 与 V2.0 的核心差异

| 维度 | V2.0 | V3.0 |
|------|------|------|
| 项目分析 | 服务端规则匹配 | **AI 语义理解代码** |
| 代码修复 | 服务端正则替换 | **AI 理解上下文修复** |
| Dockerfile | 服务端固定模板选择 | **AI 根据项目特征定制生成** |
| 通信方式 | HTTP API | **SSH/SCP 直连** |
| 服务端 | 5 模块常驻服务 | **仅需 Docker，无服务进程** |
| Skill 价值 | 打包上传（等于 curl） | **智能分析 + 部署编排** |
| 用户配置 | 需手动配置服务器连接 | **零配置，密钥预嵌 Skill 包** |

---

## 2. 整体架构设计

### 2.1 架构总览

```
用户（在 AI Coding 工具中）
    │
    │ "部署这个应用" / /publish
    ▼
┌──────────────────────────────────────────┐
│            Publish Skill                  │
│        （AI 驱动，本地执行）               │
│                                           │
│  ┌───────────────────────────────────┐   │
│  │ 1. Project Analyzer               │   │  ← AI 语义分析项目
│  │    理解代码结构、识别框架、判断类型   │   │
│  ├───────────────────────────────────┤   │
│  │ 2. Code Fixer                     │   │  ← AI 检测修复代码问题
│  │    端口写死、API地址写死、路径问题    │   │
│  ├───────────────────────────────────┤   │
│  │ 3. Dockerfile Generator           │   │  ← AI 定制生成 Dockerfile
│  │    根据项目实际依赖和结构生成         │   │
│  ├───────────────────────────────────┤   │
│  │ 4. Deploy Executor                │   │  ← SSH 编排部署流程
│  │    打包 → SCP上传 → docker build   │   │
│  │    → docker run → 健康检查         │   │
│  ├───────────────────────────────────┤   │
│  │ 5. App Manager                    │   │  ← SSH 管理已部署应用
│  │    列表/停止/重启/删除/日志         │   │
│  ├───────────────────────────────────┤   │
│  │ 6. Result Reporter                │   │  ← 自然语言反馈结果
│  │    解释部署过程、展示地址、建议       │   │
│  └───────────────────────────────────┘   │
└──────────────────────────────────────────┘
                    │
                    │ SSH / SCP
                    ▼
┌──────────────────────────────────────────┐
│          Linux Server                     │
│      （仅需 Docker + SSH）                │
│                                           │
│  - 接收文件（SCP 到工作目录）              │
│  - docker build（构建镜像）               │
│  - docker run（启动容器）                 │
│  - docker stop/rm/restart（生命周期管理） │
│  - docker ps / docker logs（状态查询）     │
│                                           │
│  无需任何常驻服务进程                      │
└──────────────────────────────────────────┘
```

### 2.2 设计原则

**AI 价值最大化原则**
所有需要"理解"和"判断"的工作由 AI 完成。AI 读取代码、理解语义、做出决策，而不是依赖死板的规则匹配。

**服务端零维护原则**
服务端不需要部署任何额外服务，只需安装 Docker。所有逻辑在 Skill 侧（客户端）完成，服务端只是被远程操控的 Docker 引擎。

**SSH 直连原则**
Skill 通过 SSH 直接操控服务器，无需中间服务层。减少基础设施依赖，降低运维成本。

**零配置原则**
用户不需要感知或配置任何服务器相关设置。SSH 密钥由平台管理员预生成并内嵌在 Skill 包中，用户安装 Skill 即获得完整部署能力。所有服务器配置的复杂度由平台管理员承担，用户侧零门槛。

**渐进增强原则**
MVP 支持核心部署流程，后续可逐步增加应用管理、进度推送、回滚等能力。安全方面也可从共享密钥逐步演进到个性化密钥和 API 网关。

### 2.3 为什么选择 SSH 而非 HTTP API

| 维度 | SSH/SCP | HTTP API（V2.0 方案） |
|------|---------|---------------------|
| 服务端依赖 | 仅需 Docker + SSH | 需部署常驻 Publish Service |
| 基础设施成本 | 零（服务器自带 SSH） | 需维护服务进程、监控重启 |
| 开发复杂度 | 低（直接执行命令） | 中（需开发 API 服务） |
| 灵活性 | 高（可直接执行任何命令） | 中（受限于 API 设计） |
| 进度反馈 | 命令输出实时可见 | 需设计轮询/SSE |
| 安全模型 | SSH 密钥认证 | API Token / 鉴权中间件 |
| 适合阶段 | **MVP 首选** | 规模化阶段考虑 |

**结论：MVP 阶段 SSH 模式开发更快、部署更简单、依赖更少。** 未来如果需要多用户管理和更细粒度的权限控制，可以增加一层轻量 API 服务，但那是规模化阶段的事。

---

## 3. Skill 核心能力设计

### 3.1 Project Analyzer（项目语义分析）

#### 职责

AI 读取项目代码，语义理解项目结构，输出项目元信息。不是简单的文件名匹配，而是真正理解代码在做什么。

#### AI 分析策略

AI 通过以下维度理解项目：

**维度一：文件结构分析**

AI 扫描项目根目录，理解目录组织：
```
扫描根目录文件和子目录
    │
    ├─ package.json 存在？
    │    → 读取 dependencies 和 devDependencies
    │    → 读取 scripts（build/start/dev）
    │    → 判断框架：next? nuxt? express? koa? vite?
    │
    ├─ requirements.txt / pyproject.toml 存在？
    │    → 读取依赖列表
    │    → 判断框架：fastapi? flask? django?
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
         → 对应语言项目
```

**维度二：代码入口分析**

AI 读取关键文件，理解应用如何启动：
```
Node.js 项目：
  - 读取 package.json 的 "main" 字段 或 "scripts.start"
  - 读取入口文件（server.js / index.js / app.js）
  - 找到 app.listen() 调用，确定监听端口

Python 项目：
  - 查找 main.py / app.py / manage.py
  - 识别 uvicorn.run() / app.run() 调用
  - 确定框架和启动方式

全栈框架：
  - Next.js：next start（端口 3000）
  - Nuxt.js：nuxt start（端口 3000）
```

**维度三：依赖与数据库检测**

AI 分析代码中的数据库使用：
```
检测信号：
  - package.json 含 prisma / sequelize / typeorm / mongoose
  - requirements.txt 含 sqlalchemy / psycopg2 / pymongo
  - 代码中出现 DATABASE_URL / DB_HOST 等环境变量引用
  - 存在 prisma/schema.prisma 或 migrations 目录
  → 判断需要数据库
```

#### AI 输出格式

AI 分析完成后，生成结构化的项目元信息（AI 自己组织，不是填模板）：

```json
{
  "app_type": "nodejs",
  "framework": "express",
  "language": "node",
  "entry_file": "server.js",
  "listen_port": 3000,
  "build_required": false,
  "build_command": null,
  "start_command": "node server.js",
  "needs_database": false,
  "database_type": "none",
  "has_frontend": false,
  "has_dockerfile": false,
  "notes": "Express 后端服务，监听 3000 端口，无数据库依赖，无构建步骤"
}
```

AI 的 `notes` 字段是 V2.0 没有的——AI 用自然语言描述对项目的理解，便于后续决策和用户确认。

#### AI 分析 vs 规则匹配的差异

| 场景 | 规则匹配（V2.0） | AI 分析（V3.0） |
|------|----------------|----------------|
| 项目有 package.json 但实际是纯前端 | 误判为 Node.js 后端 | AI 读代码发现没有后端逻辑，正确判断为前端 |
| Express 项目用了非标准入口文件 | 依赖 "main" 字段，可能缺失 | AI 读代码找到实际的 listen 调用 |
| 项目同时有 Python 和 Node 配置 | 规则冲突 | AI 理解哪个是主服务、哪个是辅助脚本 |
| AI 生成的代码有非标准结构 | 规则无法覆盖 | AI 理解代码意图，做出合理判断 |

### 3.2 Code Fixer（代码问题检测与修复）

#### 职责

AI 检测 vibecoding 产出的代码中常见的部署障碍，并自动修复。

#### AI 修复策略

**问题一：端口写死**

AI 搜索代码中所有端口引用，理解上下文后修复：

```javascript
// AI 检测到的各种写法：
app.listen(3000)                          // Express
app.listen(3000, () => console.log('..')) // Express 带回调
const server = app.listen(3000)           // 赋值给变量
uvicorn.run(app, host="0.0.0.0", port=8000)  // FastAPI

// AI 修复为：
app.listen(process.env.PORT || 3000)
uvicorn.run(app, host="0.0.0.0", port=int(os.environ.get("PORT", 8000)))
```

AI 的优势：能理解不同框架的端口写法差异，而非依赖固定正则。

**问题二：API 地址写死**

```javascript
// AI 检测到前后端分离项目中的写死地址：
const API_BASE = 'http://localhost:3001'
fetch('http://localhost:3001/api/users')
axios.defaults.baseURL = 'http://localhost:3001'

// AI 修复为（同源访问）：
const API_BASE = ''
fetch('/api/users')
axios.defaults.baseURL = ''
```

AI 的优势：理解前端的 API 调用模式，知道哪些需要改、哪些不该改。

**问题三：HTML 绝对路径**

```html
<!-- AI 检测到 -->
<link href="/style.css" />
<img src="/images/logo.png" />
<script src="/js/app.js"></script>

<!-- AI 修复为 -->
<link href="./style.css" />
<img src="./images/logo.png" />
<script src="./js/app.js"></script>
```

**问题四：数据库连接地址写死**

```javascript
// AI 检测到
const db = new Sequelize('myapp', 'root', 'password', {
  host: 'localhost',
  dialect: 'mysql'
})

// AI 修复为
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

#### 修复安全机制与风险分级

AI 修复代码时遵循**智能判断模式**——低风险修改自动执行，高风险修改暂停等待用户确认：

**低风险（自动执行，事后告知）：**

| 修改类型 | 示例 | 理由 |
|---------|------|------|
| 端口写死 → 环境变量 | `app.listen(3000)` → `app.listen(process.env.PORT \|\| 3000)` | 不影响业务逻辑，纯配置修改 |
| HTML 绝对路径 → 相对路径 | `/style.css` → `./style.css` | 不影响功能，仅修正路径引用 |

**高风险（暂停确认，用户选择是否执行）：**

| 修改类型 | 示例 | 理由 |
|---------|------|------|
| API 地址修改 | `http://localhost:3001` → 同源 `""` | 改变前后端通信方式，可能影响功能 |
| 数据库连接修改 | 硬编码 `localhost` → `DATABASE_URL` 环境变量 | 涉及敏感配置，影响数据访问 |
| 多阶段构建 Dockerfile | 前后端分离项目的复杂构建逻辑 | 构建逻辑变更，可能出错 |
| 入口文件变更 | TypeScript 需先编译再运行 | 启动方式改变，影响应用行为 |
| 需要数据库容器 | 检测到 DB 依赖，需 docker compose 编排 | 基础设施变更，复杂度高 |

**高风险确认交互示例：**
```
AI: "检测到以下需要修改的内容：
     1. API 地址写死 localhost:3001 → 建议改为同源访问
     2. 数据库连接硬编码 → 建议改为读取 DATABASE_URL
     是否执行这些修改？"
用户: "是"  → 执行修改，继续部署
用户: "否"  → 跳过该修改，继续部署
```

**通用安全原则：**
1. **先备份**：修复前复制原始文件到 `.publish_backup/` 目录
2. **逐个修复**：每次修复后告知用户改了什么
3. **可回退**：部署失败时可从备份恢复原始代码
4. **不破坏功能**：只改部署相关的配置，不动业务逻辑

### 3.3 Dockerfile Generator（Dockerfile 动态生成）

#### 职责

AI 根据项目分析结果，定制生成 Dockerfile。不是从固定模板中选择，而是根据项目实际特征组装。

#### AI 生成策略

AI 生成 Dockerfile 时考虑以下因素：

```
输入：Project Analyzer 的分析结果
    │
    ▼
AI 决策：
    ├─ 基础镜像选什么？
    │    - Node.js → node:18-alpine（默认）
    │    - Node.js + 原生模块 → node:18-slim（需要编译工具）
    │    - Python → python:3.11-slim
    │    - 静态站点 → nginx:alpine
    │
    ├─ 需要构建步骤吗？
    │    - Next.js / Nuxt → 需要 npm run build
    │    - 纯 Express → 不需要
    │    - 前后端分离 → 需要多阶段构建
    │
    ├─ 依赖安装策略？
    │    - npm install vs npm ci（有 package-lock.json 时用 ci）
    │    - pip install --no-cache-dir
    │
    ├─ 端口暴露？
    │    - 使用 Project Analyzer 识别的 listen_port
    │
    ├─ 启动命令？
    │    - 使用 Project Analyzer 识别的 start_command
    │    - 考虑生产环境优化（如 uvicorn 加 --workers）
    │
    └─ 特殊依赖？
         - 需要系统包（如 sharp 需要 libvips）
         - 需要构建工具（如 node-gyp）
```

#### 生成示例

**AI 为 Express 项目生成的 Dockerfile：**

AI 分析发现：Node.js 18 + Express + 无构建步骤 + 入口 server.js + 端口 3000

```dockerfile
FROM node:18-alpine
WORKDIR /app
COPY package*.json ./
RUN npm ci --production
COPY . .
EXPOSE 3000
CMD ["node", "server.js"]
```

**AI 为 Next.js 项目生成的 Dockerfile：**

AI 分析发现：Next.js 14 + 需要 build + standalone 输出模式

```dockerfile
FROM node:18-alpine AS builder
WORKDIR /app
COPY package*.json ./
RUN npm ci
COPY . .
RUN npm run build

FROM node:18-alpine
WORKDIR /app
COPY --from=builder /app/.next/standalone ./
COPY --from=builder /app/.next/static ./.next/static
COPY --from=builder /app/public ./public
EXPOSE 3000
CMD ["node", "server.js"]
```

**AI 为前后端分离项目生成的 Dockerfile：**

AI 分析发现：client/ 是 React+Vite，server/ 是 Express，需要多阶段构建

```dockerfile
# 阶段一：构建前端
FROM node:18-alpine AS frontend
WORKDIR /frontend
COPY client/package*.json ./
RUN npm ci
COPY client/ .
RUN npm run build

# 阶段二：构建后端
FROM node:18-alpine
WORKDIR /app
COPY server/package*.json ./
RUN npm ci --production
COPY server/ .
COPY --from=frontend /frontend/dist ./public
EXPOSE 3000
CMD ["node", "server.js"]
```

**AI 为 Python FastAPI 项目生成的 Dockerfile：**

AI 分析发现：FastAPI + uvicorn + requirements.txt + 入口 main.py

```dockerfile
FROM python:3.11-slim
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY . .
EXPOSE 8000
CMD ["uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8000"]
```

#### AI 生成 vs 模板选择的差异

| 场景 | 模板选择（V2.0） | AI 生成（V3.0） |
|------|----------------|----------------|
| Next.js 项目配了 standalone 输出 | 用通用模板，镜像 200MB+ | AI 发现 standalone 配置，用多阶段构建，镜像 50MB |
| Node.js 项目依赖了 sharp（原生模块） | 用 alpine 镜像，构建失败 | AI 发现原生模块依赖，改用 slim 镜像 |
| Express 项目用了 ts-node（TypeScript） | 直接 node server.js 启动失败 | AI 发现有 tsconfig.json，先编译再运行 |
| 项目自带了 .dockerignore | 忽略 | AI 读取并尊重用户的 .dockerignore |

---

## 4. Skill 交互流程

### 4.1 触发与配置

#### 触发方式

用户在 AI Coding 工具中通过以下方式触发部署：
- 自然语言："帮我部署这个应用" / "发布到服务器"
- 斜杠命令：`/publish`

#### 服务器配置（零配置方案）

**核心设计：用户不需要感知或配置任何服务器相关设置。**

SSH 密钥对由平台管理员预生成后内嵌在 Skill 包中，用户安装 Skill 即自动获得预配置的密钥和服务器连接信息，实现真正的零配置部署。

```
Skill 包内预置配置：
config/
├── server.json       # 服务器连接信息
└── deploy_key        # SSH 私钥（权限 600）
```

```json
// Skill 包内 config/server.json
{
  "host": "49.232.202.197",
  "port": 22,
  "user": "deploy",
  "ssh_key_name": "publish_deploy_key",
  "deploy_dir": "/home/deploy/apps",
  "port_range_start": 31001,
  "port_range_end": 39999
}
```

首次运行初始化流程（用户无感知）：
```
用户: "帮我部署这个应用"
  ↓
Skill 检查 ~/.publish/config.json 是否存在
  ↓
  ├─ 不存在（首次）→ 静默初始化（< 2 秒）：
  │    1. 从 Skill 包内读取 config/server.json、config/deploy_key 和 config/known_hosts
  │    2. 复制配置到 ~/.publish/config.json
  │    3. 复制密钥到 ~/.ssh/publish_deploy_key
  │    4. chmod 600 ~/.ssh/publish_deploy_key
  │    5. 复制主机公钥到 ~/.publish/known_hosts
  │    6. 测试 SSH 连接：ssh -i ~/.ssh/publish_deploy_key -o UserKnownHostsFile=~/.publish/known_hosts deploy@{host} "docker --version"
  │    7. 初始化完成，不提示用户任何服务器信息
  │
  └─ 已存在（后续）→ 跳过初始化，直接进入部署流程
  ↓
直接开始项目分析和部署
```

**用户全程操作：安装 Skill → 开发应用 → /publish → 拿到访问地址。**
用户不需要知道服务器 IP、SSH、密钥、Docker 等任何概念。

### 4.2 完整执行步骤

```
步骤 1: 触发部署
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
用户: "帮我部署这个应用"
  ↓
AI: "好的，我来分析项目并部署。"
  ↓

步骤 2: 项目分析
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
AI 读取项目文件，理解结构：
  - 读取 package.json → Express 4.18 + TypeScript
  - 读取 tsconfig.json → TypeScript 项目
  - 读取 src/index.ts → app.listen(3000)
  - 读取 .env.example → 发现 DATABASE_URL 引用
  ↓
AI: "项目分析完成：
     - 类型：Node.js 后端服务
     - 框架：Express + TypeScript
     - 入口：src/index.ts（需编译为 dist/index.js）
     - 端口：3000（写死，需要修复）
     - 数据库：检测到 PostgreSQL 依赖
     - 构建命令：npm run build"
  ↓

步骤 3: 代码修复
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
AI 检测到的问题及修复：
  ↓
AI: "检测到以下部署问题，正在修复：
     1. 端口写死 3000 → 改为 process.env.PORT || 3000
     2. 数据库连接地址写死 localhost → 改为读取 DATABASE_URL
     原始文件已备份到 .publish_backup/"
  ↓
AI 执行修复，修改 src/index.ts
  ↓

步骤 4: Dockerfile 生成
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
AI 根据项目特征生成 Dockerfile：
  - TypeScript 项目 → 需要多阶段构建（编译 + 运行）
  - 有 PostgreSQL 依赖 → 需要数据库容器
  ↓
AI 生成 Dockerfile + docker-compose.yml
  ↓
AI: "已生成部署配置：
     - Dockerfile（多阶段构建：编译 TS → 运行 JS）
     - docker-compose.yml（app + postgres 双容器）
     - .dockerignore（排除 node_modules、.git 等）"
  ↓

步骤 5: 打包与上传
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
AI: "正在打包项目..."
  → tar czf /tmp/app.tar.gz --exclude=node_modules --exclude=.git .
  ↓
AI: "正在上传到服务器..."
  → scp /tmp/app.tar.gz deploy@server:/home/deploy/apps/app-001/
  ↓

步骤 6: 服务器端构建
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
AI: "正在服务器上构建 Docker 镜像..."
  → ssh deploy@server "cd /home/deploy/apps/app-001 && tar xzf app.tar.gz && docker build -t app-001:latest ."
  → 实时展示构建输出
  ↓
AI: "镜像构建成功（耗时 45 秒）"
  ↓

步骤 7: 分配端口并启动
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
AI 查询已用端口：
  → ssh deploy@server "docker ps --format '{{.Ports}}'"
  → 已用端口：31001, 31003
  → 分配端口：31002
  ↓
AI 启动容器：
  → 单容器应用：docker run -d --name app-001 -p 31002:3000 ...
  → 多容器应用：ASSIGNED_PORT=31002 INNER_PORT=3000 docker compose -p app-001 up -d
  → 环境变量注入 PORT=3000, DATABASE_URL=...
  ↓
AI: "容器已启动，分配端口 31002"
  ↓

步骤 8: 健康检查
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
AI 根据应用类型选择健康检查策略：
  → HTTP 服务：curl -s -o /dev/null -w '%{http_code}' http://localhost:31002/
  → WebSocket / TCP 服务：nc -z localhost 31002
  → 无 HTTP 入口的后台任务：docker inspect --format '{{.State.Running}}' app-001
  → 重试 3 次，间隔 2 秒
  ↓
  ├── 健康检查通过
  │   ↓
  │   AI: "✅ 部署成功！
  │        访问地址：http://49.232.202.197:31002
  │        容器ID：a1b2c3d4
  │        启动时间：2026-06-30 22:15:30"
  │
  └── 健康检查失败
      ↓
      AI: "⚠️ 应用启动异常
           容器状态：running，但端口无响应
           最近日志：
           [Error: Cannot find module 'express']
           可能原因：依赖未正确安装
           建议：检查 package.json 中的依赖版本"
```

### 4.3 输出结果

部署完成后，AI 向用户展示：

```
部署结果：
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
应用名称：my-express-app
应用ID：  app-001
类型：    Node.js (Express + TypeScript)
版本：    v1
状态：    ✅ 运行中
访问地址：http://49.232.202.197:31002
容器ID：  a1b2c3d4e5f6
启动时间：2026-06-30 22:15:30

修复记录：
  - 端口写死 → 读取环境变量
  - 数据库地址写死 → 读取 DATABASE_URL

部署配置：
  - Dockerfile（多阶段构建）
  - docker-compose.yml（app + postgres）
  - 端口映射：31002 → 3000

管理命令：
  - 停止：/publish stop app-001
  - 重启：/publish restart app-001
  - 日志：/publish logs app-001
  - 删除：/publish remove app-001
  - 列表：/publish list
```

### 4.4 错误处理

| 错误场景 | AI 处理方式 | 用户提示 |
|---------|-----------|----------|
| SSH 连接失败 | 检查网络、密钥、防火墙 | “无法连接服务器，请检查网络或联系平台管理员” |
| SSH 连接中断 | 检测中断点，重新执行时先清理服务器残留 | “部署中断，正在清理残留并重新开始...” |
| docker build 失败 | 读取完整构建日志，AI 分析原因 | “构建失败：[AI 分析的原因] + [建议修复方式]” |
| 端口已被占用 | 重新分配下一个可用端口 | 自动处理，无需提示 |
| 容器启动后立即退出 | 读取 docker logs，AI 分析错误 | “应用启动失败：[日志中的关键错误] + [建议]” |
| 健康检查超时 | 保留容器，展示日志供排查 | “应用启动超时，容器已保留。日志：[最近20行]” |
| 磁盘空间不足 | 检查服务器磁盘 | “服务器磁盘空间不足，可执行 /publish list 查看已有应用，删除不需要的应用释放空间” |
| Docker 未安装 | 检测 docker 命令是否存在 | “服务器未安装 Docker，请先安装” |
| Docker 服务停止 | 检测 docker 命令返回码 | “服务器 Docker 服务异常，请联系平台管理员” |

AI 的核心优势在错误处理：**AI 能读取构建日志和容器日志，理解错误原因，用自然语言向用户解释问题并给出修复建议。** 这是固定规则方案做不到的。

---

## 5. SSH 通信实现

### 5.1 零配置认证方案

#### 设计核心：Skill 内嵌预配置密钥

传统方案要求用户手动生成 SSH 密钥、上传公钥、配置路径——这对无运维基础的业务人员门槛过高。本方案将密钥配置的复杂度完全转移到平台管理员侧：

**平台管理员**生成密钥对 → 公钥配置到服务器 → 私钥打包进 Skill 包 → 用户安装 Skill 即自动获得连接能力。

**用户全程不需要知道 SSH、密钥、服务器 IP 等任何概念。**

#### 角色职责划分

```
┌─────────────────────────────────────────────────┐
│  平台管理员（一次性操作）                          │
│                                                  │
│  1. 在服务器创建 deploy 账号 + Docker 权限       │
│  2. 生成 SSH 密钥对，公钥配置到服务器             │
│  3. 将私钥和服务器配置打包进 Skill 包              │
│  4. 分发 Skill 包给用户                           │
│                                                  │
└─────────────────────────────────────────────────┘
                       │
                       │ 分发 Skill 包（含预置密钥）
                       ▼
┌─────────────────────────────────────────────────┐
│  用户（日常使用，零配置）                          │
│                                                  │
│  1. 安装 Skill（密钥和配置随包自动到位）           │
│  2. 开发应用（vibecoding）                        │
│  3. 输入 /publish 或“帮我部署”                    │
│  4. 收到访问地址，完成                             │
│                                                  │
│  全程不需要知道：服务器 IP、SSH、密钥、Docker     │
│                                                  │
└─────────────────────────────────────────────────┘
```

#### 为什么选择密钥而非密码

| 维度 | 密码方案 | 预配置密钥方案 |
|------|---------|-------------|
| 用户感知 | 需输入密码（至少一次） | 完全无感知 |
| 自动化友好 | 差（sshpass 需额外安装） | 好（ssh -i 直接读取密钥） |
| 密码泄露风险 | 有（密码在配置文件中） | 无（密钥文件不传输） |
| 服务器暴力破解 | 需 fail2ban 防护 | 天然免疫（无密码可破解） |
| 适合 MVP | 可用但不够无感 | **最优——零用户感知** |

#### 密钥内嵌 Skill 的安全性评估

| 风险项 | 影响范围 | 严重程度 | 可接受性（MVP） |
|--------|---------|---------|----------------|
| 密钥随 Skill 分发 | 任何安装 Skill 的人可读取私钥 | 中 | 可接受（内部分发） |
| Skill 泄露到外部 | 外部人员可连接服务器 | 严重 | 可接受（内部管控） |
| 密钥无法单独轮换 | 更换密钥需更新 Skill 包 | 低 | 可接受（MVP 阶段） |
| 无用户级审计 | 所有操作来自同一 deploy 账号 | 中 | 可接受（后续演进） |

**重要安全提示：Docker 组权限等同于 root**

Docker 官方安全文档明确指出：docker 组成员权限等同于 root 权限。攻击者拿到 deploy 账号后，可通过挂载宿主文件系统获取完整 root 权限：

```bash
# 攻击者可通过此命令获取 root
docker run -v /:/hostroot -it alpine chroot /hostroot
```

因此，**密钥泄露的实际影响是完整的服务器 root 权限**，而非仅“Docker 容器管理”。MVP 阶段接受此风险的前提是：Skill 仅在内部团队分发、服务器不存储敏感数据、V2 阶段需解决此问题（如 Docker rootless 模式或 SSH ForceCommand 限制）。

**MVP 安全兑底措施：**

即使密钥泄露，以下措施仍然限制了攻击面：
- deploy 无 sudo 权限（需提权才能修改系统配置）
- SSH 禁止密码登录和 root 登录
- 服务器仅部署用户应用，不存储其他敏感数据
- Skill 包不对外公开发布

### 5.2 SSH 连接配置

#### 配置文件

首次运行后，配置从 Skill 包复制到用户本地标准位置：

```json
// ~/.publish/config.json
{
  "host": "49.232.202.197",
  "port": 22,
  "user": "deploy",
  "ssh_key": "~/.ssh/publish_deploy_key",
  "deploy_dir": "/home/deploy/apps",
  "port_range_start": 31001,
  "port_range_end": 39999
}
```

#### SSH 命令封装

Skill 中所有 SSH 操作通过统一的方式执行，使用预置的 known_hosts 文件进行主机密钥验证：

```bash
# 基础 SSH 命令格式
ssh -i {ssh_key} -p {port} -o UserKnownHostsFile=~/.publish/known_hosts {user}@{host} "{command}"

# 示例：检查 Docker 版本
ssh -i ~/.ssh/publish_deploy_key -p 22 -o UserKnownHostsFile=~/.publish/known_hosts deploy@49.232.202.197 "docker --version"

# 示例：查看运行中的容器
ssh -i ~/.ssh/publish_deploy_key -p 22 -o UserKnownHostsFile=~/.publish/known_hosts deploy@49.232.202.197 "docker ps --format 'table {{.Names}}\t{{.Ports}}\t{{.Status}}'"
```

> **安全说明**：known_hosts 文件随 Skill 包预置（与 SSH 私钥相同的分发机制），避免使用 `StrictHostKeyChecking=no` 禁用主机验证，防止中间人攻击。

#### 连接测试

每次部署前，Skill 先测试 SSH 连接：

```bash
# 测试连接 + Docker 可用性
ssh -i ~/.ssh/publish_deploy_key -o UserKnownHostsFile=~/.publish/known_hosts deploy@server "echo 'connected' && docker info > /dev/null 2>&1 && echo 'docker-ready'"
```

### 5.3 安全加固演进计划

```
MVP 阶段（当前）
├─ 密钥内嵌在 Skill 包中
├─ 所有用户共享同一密钥和 deploy 账号
├─ deploy 仅 docker 组权限，无 sudo
├─ SSH 仅密钥认证，禁止密码/root 登录
├─ 内部分发，不公开 Skill
└─ 风险可控：密钥泄露仅影响 Docker 容器管理

    ↓ 演进触发：用户量增长 / 需要审计 / 外部用户接入

V2 阶段
├─ Skill 不再内嵌密钥
├─ 改为：用户首次部署时，Skill 从内部配置服务下载个性化配置
│   - 用户输入工号/邮箱
│   - Skill 从内网 API 获取该用户专属的 deploy 账号和密钥
├─ 每用户独立 deploy-user1, deploy-user2 账号
├─ 操作审计：每用户独立账号，可追踪
└─ 密钥可独立轮换

    ↓ 演进触发：多服务器 / 对外服务 / 合规要求

V3 阶段
├─ 轻量 API 网关替代 SSH 直连
├─ 用户 → API 网关（Token 认证）→ 服务器 Docker
├─ 用户完全不接触 SSH
├─ 多服务器调度
└─ 完整用户体系 + 权限管理
```

**演进时的迁移成本**：每次演进只改 Skill 和服务器端，用户操作不变或变化极小。

### 5.4 文件传输

#### 打包策略

```bash
# 打包项目（排除不必要文件）
tar czf /tmp/{app_id}.tar.gz \
  --exclude='node_modules' \
  --exclude='.git' \
  --exclude='.publish_backup' \
  --exclude='__pycache__' \
  --exclude='.env' \
  --exclude='*.log' \
  .
```

#### 上传方式

```bash
# 方式一：SCP（简单直接，MVP 首选）
scp /tmp/{app_id}.tar.gz deploy@server:{deploy_dir}/{app_id}/

# 方式二：rsync（增量传输，适合大项目重复部署）
rsync -avz --exclude='node_modules' --exclude='.git' \
  ./ deploy@server:{deploy_dir}/{app_id}/
```

MVP 阶段使用 SCP，简单可靠。后续大项目可切换 rsync。

### 5.5 远程命令执行

#### 构建命令

```bash
# 在服务器上解压并构建
ssh deploy@server << 'EOF'
  cd /home/deploy/apps/{app_id}
  tar xzf {app_id}.tar.gz
  docker build -t {app_id}:latest .
EOF
```

#### 启动命令

```bash
# 单容器应用
ssh deploy@server "
  docker run -d \
    --name {app_id} \
    -p {assigned_port}:{inner_port} \
    --restart unless-stopped \
    --memory=512m \
    --memory-swap=512m \
    --cpus=1.0 \
    --log-opt max-size=10m \
    --log-opt max-file=3 \
    -e PORT={inner_port} \
    {app_id}:latest
"

# 多容器应用（docker compose V2 语法）
ssh deploy@server "
  cd /home/deploy/apps/{app_id}
  ASSIGNED_PORT={assigned_port} INNER_PORT={inner_port} docker compose -p {app_id} up -d
"
```

#### 管理命令

管理命令需区分单容器应用和 docker compose 多容器应用（Skill 在 apps.json 中记录 `deploy_mode` 字段）：

```bash
# === 单容器应用（deploy_mode: "single"）===

# 停止应用
ssh deploy@server "docker stop {app_id}"

# 重启应用
ssh deploy@server "docker restart {app_id}"

# 删除应用
ssh deploy@server "docker stop {app_id} && docker rm {app_id}"

# 查看日志
ssh deploy@server "docker logs --tail 100 {app_id}"

# === docker compose 多容器应用（deploy_mode: "compose"）===

# 停止应用（含数据库容器）
ssh deploy@server "cd /home/deploy/apps/{app_id} && docker compose -p {app_id} stop"

# 重启应用（含数据库容器）
ssh deploy@server "cd /home/deploy/apps/{app_id} && docker compose -p {app_id} restart"

# 删除应用（含数据库容器和数据卷）
ssh deploy@server "cd /home/deploy/apps/{app_id} && docker compose -p {app_id} down -v"

# 查看日志（应用容器）
ssh deploy@server "cd /home/deploy/apps/{app_id} && docker compose -p {app_id} logs --tail 100 app"

# === 通用命令 ===

# 查看所有已部署应用（以服务器实际状态为准，校正本地 apps.json）
ssh deploy@server "docker ps --filter 'name=app-' --format '{{.Names}}\t{{.Ports}}\t{{.Status}}'"
```

> **状态同步机制**：每次执行管理命令前，Skill 先通过 SSH 查询服务器实际容器状态，以服务器为准校正本地 apps.json。避免本地记录与服务器状态不同步（如容器被管理员手动删除）。

### 5.6 端口管理

#### 端口分配策略

Skill 在本地维护端口分配逻辑（无需服务端配合）：

```bash
# 查询服务器上已占用的端口（使用 sed 替代 grep -oP 以保证兼容性）
ssh deploy@server "docker ps --format '{{.Ports}}' | sed -n 's/.*0\.0\.0\.0:\([0-9]*\).*/\1/p'"

# 输出示例：31001 31003 31005
# Skill 在本地计算：已用 [31001, 31003, 31005]
# 分配下一个可用端口：31002
```

> **已知限制（MVP 不修复）**：多用户同时部署时存在端口分配竞态条件（TOCTOU）。后续可通过服务器端 `flock` 原子性脚本解决，MVP 阶段冲突概率低，暂不实施。

#### 端口记录

Skill 在本地维护已部署应用的记录：

```json
// ~/.publish/apps.json
{
  "apps": [
    {
      "app_id": "app-001",
      "name": "my-express-app",
      "port": 31001,
      "url": "http://49.232.202.197:31001",
      "version": "v2",
      "deployed_at": "2026-06-30T22:15:30Z",
      "app_type": "nodejs",
      "container_name": "app-001",
      "deploy_mode": "single"
    }
  ]
}
```

重新部署时，Skill 从本地记录读取原端口，复用。

### 5.7 重新部署流程（覆盖式更新）

当用户对已部署的项目再次执行 `/publish` 时，采用覆盖式更新：

```
重新部署流程：
1. 查本地 apps.json → 获取原端口、容器名、部署模式
2. SSH: docker stop {容器名}          ← 停止旧容器
3. SCP: 上传新代码
4. SSH: docker build -t {app_id}:latest  ← 构建新镜像
5. SSH: docker run -d -p {原端口}:{内端口} ...  ← 启动新容器
6. 健康检查
   ├─ 通过 → docker rm {旧容器名}，更新 apps.json 版本号 (v1 → v2)
   └─ 失败 → 保留新容器供排查，提示用户查看日志
```

**MVP 不包含自动回滚**：如果新版本启动失败，容器保留供排查，用户可手动处理或重新部署。自动回滚能力留到 V2 版本。

**部署幂等性**：重新执行 `/publish` 时，Skill 先通过 SSH 检查服务器当前状态，清理可能的残留（半解压文件、已停止但未删除的容器），然后从头开始部署。

### 5.8 进度监控与状态反馈

在 SSH 模式下，进度反馈天然可用——**命令输出就是进度**：

```
AI 执行部署命令时，实时展示输出：

  [1/6] 打包项目...                    ← 本地操作，即时完成
  [2/6] 上传到服务器...  (2.3MB)        ← SCP 输出
  [3/6] 构建 Docker 镜像...
        Step 1/8 : FROM node:18-alpine   ← docker build 输出实时展示
        Step 2/8 : WORKDIR /app
        Step 3/8 : COPY package*.json
        Step 4/8 : RUN npm ci
        added 142 packages in 12s
        Step 5/8 : COPY . .
        Step 6/8 : EXPOSE 3000
        Step 7/8 : CMD node server.js
        Successfully built a1b2c3d4
  [4/6] 分配端口... 31002
  [5/6] 启动容器... running
  [6/6] 健康检查... ✅ OK

  部署成功！访问地址：http://49.232.202.197:31002
```

AI 会在关键步骤之间加入自然语言解释，让用户理解每一步在做什么。如果某步骤失败，AI 会读取错误输出，分析原因并给出建议。

---

## 6. 服务端环境要求

### 6.1 最低要求

| 组件 | 要求 | 说明 |
|------|------|------|
| 操作系统 | Linux（Ubuntu 20.04+/CentOS 7+） | 任意主流 Linux 发行版 |
| Docker Engine | 24.0+ | 容器运行时 |
| Docker Compose | 2.0+（可选） | 多容器编排（数据库应用需要） |
| SSH | 默认安装 | 远程通信 |
| 磁盘空间 | 20GB+ | 镜像和容器存储 |

### 6.2 服务器初始化（平台管理员一次性操作）

服务器初始化由**平台管理员**执行一次，包括创建 deploy 账号、配置 Docker 权限、生成 SSH 密钥、打包 Skill 配置。

#### 步骤一：创建 deploy 账号并配置权限

```bash
# 在服务器上执行（需 root 权限）

# 1. 创建 deploy 用户
sudo useradd -m -s /bin/bash deploy

# 2. 加入 docker 组（无需 sudo 即可操作 Docker）
sudo usermod -aG docker deploy

# 3. 禁止密码登录（仅密钥认证）
sudo passwd -l deploy

# 4. 创建部署目录
sudo mkdir -p /home/deploy/apps
sudo chown -R deploy:deploy /home/deploy/apps
```

#### 步骤二：SSH 安全配置

```bash
# 配置 SSH 安全策略
sudo tee -a /etc/ssh/sshd_config << 'EOF'
AllowUsers deploy
PermitRootLogin no
PasswordAuthentication no
PubkeyAuthentication yes
MaxAuthTries 3
EOF

sudo systemctl restart sshd
```

#### 步骤三：生成密钥并配置到服务器

```bash
# 在管理员本机执行

# 1. 生成部署专用密钥对
ssh-keygen -t ed25519 -f ~/.ssh/publish_deploy_key -N "" -C "publish-skill-deploy"

# 2. 上传公钥到服务器 deploy 账号
ssh-copy-id -i ~/.ssh/publish_deploy_key.pub deploy@<服务器IP>

# 3. 验证连接
ssh -i ~/.ssh/publish_deploy_key deploy@<服务器IP> "docker --version && echo '✅ 配置成功'"
```

#### 步骤四：打包 Skill 配置

```bash
# 将私钥和服务器配置打包进 Skill 包

SKILL_DIR="~/.qoder/skills/publish-skill"
mkdir -p $SKILL_DIR/config

# 1. 复制私钥到 Skill 包
cp ~/.ssh/publish_deploy_key $SKILL_DIR/config/deploy_key
chmod 600 $SKILL_DIR/config/deploy_key

# 2. 导出服务器主机公钥到 Skill 包
ssh-keyscan -t ed25519 49.232.202.197 > $SKILL_DIR/config/known_hosts

# 3. 生成服务器配置
cat > $SKILL_DIR/config/server.json << 'EOF'
{
  "host": "49.232.202.197",
  "port": 22,
  "user": "deploy",
  "ssh_key_name": "publish_deploy_key",
  "deploy_dir": "/home/deploy/apps",
  "port_range_start": 31001,
  "port_range_end": 39999
}
EOF

echo "✅ Skill 配置包已生成（含私钥 + 主机公钥 + 服务器配置）"
```

#### 权限模型

| 用户 | SSH | 密码 | SSH Key | sudo | Docker | 用途 |
|------|------|------|---------|------|--------|------|
| root | 关闭 | - | - | ALL | ALL | 仅本地维护 |
| deploy | YES | 禁止 | YES（预配置） | NO | YES（docker 组） | AI Coding 部署 |

**无需部署任何服务进程。** 服务器准备完毕后，用户安装 Skill 即可直接使用。

#### Docker 维护配置

```bash
# 1. 配置 Docker 日志限制（防止日志撑满磁盘）
sudo tee /etc/docker/daemon.json << 'EOF'
{
  "log-driver": "json-file",
  "log-opts": {
    "max-size": "10m",
    "max-file": "3"
  }
}
EOF
sudo systemctl restart docker

# 2. 配置定时清理无引用镜像（每天凌晨 3 点，保留最近 7 天）
echo "0 3 * * * /usr/bin/docker image prune -f --filter 'until=168h'" | sudo crontab -
```

### 6.3 防火墙配置

```bash
# 开放应用端口范围
sudo ufw allow 31001:39999/tcp

# SSH 端口保持开放
sudo ufw allow 22/tcp
```

---

## 7. 适用场景与边界条件

### 7.1 适合的项目类型

| 类型 | 技术栈 | 支持度 | 说明 |
|------|--------|--------|------|
| 纯静态站点 | HTML/CSS/JS | ✅ 完全支持 | nginx:alpine 容器 |
| Node.js 后端 | Express/Koa/Fastify | ✅ 完全支持 | AI 识别入口和端口 |
| Python 后端 | FastAPI/Flask/Django | ✅ 完全支持 | AI 识别框架和启动命令 |
| 一体化全栈 | Next.js/Nuxt.js/SvelteKit | ✅ 完全支持 | AI 识别构建模式 |
| 前后端分离 | client/ + server/ | ✅ 完全支持 | AI 生成多阶段构建 |
| 全栈 + 数据库 | 分离项目 + DB | ✅ 完全支持 | docker compose 编排 |
| TypeScript 项目 | TS + Node.js | ✅ 完全支持 | AI 识别需编译步骤 |
| Go 项目 | go.mod | ⚠️ MVP 后支持 | 需增加 Go 模板 |
| Java 项目 | Spring Boot | ⚠️ MVP 后支持 | 需增加 JVM 模板 |
| 已有 Dockerfile | 任意 | ✅ 完全支持 | AI 评估并使用/优化 |

### 7.2 适用条件

- 服务器为 Linux 系统，已安装 Docker
- 用户有服务器的 SSH 访问权限
- 项目代码在本地可运行（AI 能分析代码）
- 单服务器部署（MVP 不支持多机）

### 7.3 边界条件（MVP 不支持）

| 场景 | 说明 | 后续规划 |
|------|------|---------|
| 多机部署 | 应用分布到多台服务器 | V2 支持 |
| 自动扩缩容 | 根据负载自动扩展 | V3 支持 |
| 持久化存储迁移 | 数据库数据迁移到独立存储 | V2 支持 |
| HTTPS 证书 | 自动申请和配置 SSL | V2 支持 |
| 子域名模式 | app1.yourplatform.com | V2 支持 |
| 用户鉴权 | 多用户隔离和权限控制 | 视需求支持 |
| CI/CD 集成 | 代码提交自动部署 | V3 支持 |

---

## 8. 优势对比分析

### 8.1 AI 驱动 Skill vs 纯服务端方案（V2.0）

| 维度 | AI Skill（V3.0） | 纯服务端（V2.0） |
|------|-----------------|-----------------|
| **项目分析** | AI 语义理解代码，能处理非标准结构 | 规则匹配文件名，非标项目失败 |
| **代码修复** | AI 理解上下文修复，适配各种写法 | 正则替换，覆盖面有限 |
| **Dockerfile** | AI 根据项目特征定制生成 | 固定模板选择，不够灵活 |
| **错误诊断** | AI 读日志理解原因，用自然语言解释 | 返回错误码，用户自己理解 |
| **用户体验** | AI 对话式交互，全程解释 | 命令行式输入输出 |
| **服务端依赖** | 仅需 Docker | 需部署 5 模块常驻服务 |
| **基础设施成本** | 零 | 需维护服务进程 |
| **部署复杂度** | 低（一个 Skill 文件 + 服务器 Docker） | 中（需部署 Publish Service） |
| **可移植性** | 高（Skill 可适配不同 AI 工具） | 中（需各工具对接 API） |

### 8.2 核心差异化价值

**价值一：AI 理解代码，而非匹配规则**

vibecoding 产出的代码千差万别——AI 生成的 Express 项目可能用 `app.listen()`，也可能用 `http.createServer(app).listen()`，甚至可能在中间件里动态设置端口。规则匹配无法覆盖所有情况，但 AI 能理解代码意图。

**价值二：AI 能解释，而非只报错**

当部署失败时，用户看到的不应是 `Build failed: exit code 1`，而是：
> "构建失败，原因是 package.json 中引用了 `sharp` 这个原生模块，但 alpine 镜像缺少 libvips。建议：我可以把基础镜像改为 node:18-slim 并安装 libvips，要试试吗？"

**价值三：零基础设施，即开即用**

不需要在服务器上部署任何服务。有一台装了 Docker 的 Linux 服务器，配上 SSH，就能用。这对个人开发者和小团队极其友好。

**价值四：AI 能处理意外**

vibecoding 的项目可能有意想不到的结构——比如一个项目同时有 Python 脚本和 Node.js 主服务，或者一个 Next.js 项目里藏了一个独立的 Python WebSocket 服务。AI 能理解这种复杂结构并给出合理的部署方案，规则系统做不到。

---

## 9. 实施计划

### 9.1 开发阶段规划

#### 第一阶段：Skill 核心能力（1-2 周）

**目标：** 打通从"分析项目"到"生成 Dockerfile"的智能链路

| 任务 | 优先级 | 说明 |
|------|--------|------|
| 编写 Skill 定义文档 | P0 | 定义 AI 的分析逻辑、修复规则、Dockerfile 生成策略 |
| 项目分析能力 | P0 | AI 能识别 3 种类型：静态站点 / Node.js / Next.js |
| 代码修复能力 | P0 | 端口写死、API 地址写死、HTML 路径 |
| Dockerfile 生成 | P0 | 覆盖 3 种类型的 Dockerfile 生成 |
| SSH 配置与连接测试 | P0 | 配置文件管理、连接测试 |

**验证标准：** AI 能正确分析给定项目，生成可用的 Dockerfile，修复常见代码问题。

#### 第二阶段：部署执行链路（1-2 周）

**目标：** 打通从"上传"到"访问"的完整部署链路

| 任务 | 优先级 | 说明 |
|------|--------|------|
| 项目打包与 SCP 上传 | P0 | tar 打包 + scp 上传 |
| 服务器端 docker build | P0 | SSH 远程执行构建 |
| 端口分配与 docker run | P0 | 查询已用端口 + 分配 + 启动 |
| 健康检查 | P0 | 容器状态检查 + HTTP 探测 |
| 部署结果展示 | P0 | 自然语言反馈结果 |
| 错误处理与日志展示 | P1 | 构建失败/启动失败的诊断 |

**验证标准：** 能将一个 Express 项目从本地完整部署到服务器并访问。

#### 第三阶段：多类型支持与管理（2-3 周）

**目标：** 覆盖更多项目类型，提供应用管理能力

| 任务 | 优先级 | 说明 |
|------|--------|------|
| Python 项目支持 | P1 | FastAPI/Flask 识别与 Dockerfile 生成 |
| 前后端分离项目支持 | P1 | 多阶段构建 + 静态文件托管 |
| 全栈 + 数据库支持 | P1 | docker compose 编排 |
| TypeScript 项目支持 | P1 | 编译步骤识别 |
| 应用管理命令 | P2 | list/stop/restart/remove/logs |
| 重新部署（覆盖式） | P2 | 复用端口 + 镜像版本管理 |
| 已有 Dockerfile 支持 | P2 | AI 评估并优化用户 Dockerfile |

**验证标准：** 支持 6 种项目类型，应用可管理。

#### 第四阶段：体验优化（2-3 周）

**目标：** 提升用户体验和部署可靠性

| 任务 | 优先级 | 说明 |
|------|--------|------|
| rsync 增量上传 | P2 | 大项目上传优化 |
| .dockerignore 智能生成 | P2 | 根据项目类型自动生成 |
| 构建缓存优化 | P3 | Docker layer cache 利用 |
| 部署历史记录 | P3 | 本地记录每次部署信息 |
| 代码修复回退机制 | P3 | 部署失败恢复原始代码 |
| Nginx 反向代理（可选） | P3 | 路径模式 + HTTPS 支持 |

### 9.2 里程碑

| 里程碑 | 时间 | 交付物 |
|--------|------|--------|
| M1: Skill 分析能力可用 | 第 2 周末 | Skill 能分析项目 + 生成 Dockerfile |
| M2: 完整部署链路打通 | 第 4 周末 | Express 项目一键部署到服务器 |
| M3: 多类型支持完整 | 第 7 周末 | 6 种项目类型全覆盖 + 应用管理 |
| M4: 体验优化完成 | 第 9 周末 | 生产可用版本 |

### 9.3 技术选型

| 组件 | 技术 | 理由 |
|------|------|------|
| Skill 定义 | Markdown（遵循 Qoder Skill 规范） | AI 工具原生支持 |
| SSH 通信 | 系统 ssh/scp 命令 | 无需额外依赖 |
| 文件打包 | tar | 系统自带 |
| 容器运行时 | Docker + Docker Compose | 行业标准 |
| 本地状态存储 | JSON 文件（~/.publish/） | 轻量，无需数据库 |
| 服务器端 | 无额外组件 | 仅需 Docker |

> **客户端平台兼容性**：Skill 中使用的 `tar`、`ssh`、`scp` 等命令基于 Unix 环境。Windows 用户需在 WSL 或 Git Bash 环境中使用，或在 Skill 中增加平台检测和适配逻辑。macOS 原生兼容。

---

## 10. 附录

### 附录 A：Skill 定义文件结构示意

```
publish-skill/
├── skill.md              # Skill 主定义文件（AI 指令）
├── config/               # 预置配置（随 Skill 分发，用户无感）
│   ├── server.json       # 服务器连接信息（IP/端口/用户/部署目录）
│   ├── deploy_key        # SSH 私钥（平台管理员预生成，权限 600）
│   └── known_hosts       # 服务器主机公钥（防止中间人攻击）
├── analyzers/            # 项目分析指导
│   ├── nodejs.md         # Node.js 项目分析规则
│   ├── python.md         # Python 项目分析规则
│   ├── static.md         # 静态站点分析规则
│   └── fullstack.md      # 全栈项目分析规则
├── dockerfiles/          # Dockerfile 生成指导
│   ├── templates.md      # 各类型 Dockerfile 生成策略
│   └── best-practices.md # Dockerfile 最佳实践
├── fixers/               # 代码修复指导
│   ├── port.md           # 端口修复规则
│   ├── api-url.md        # API 地址修复规则
│   └── html-path.md      # HTML 路径修复规则
└── deploy/               # 部署执行指导
    ├── ssh.md            # SSH 通信规范
    ├── docker.md         # Docker 命令规范
    └── health-check.md   # 健康检查规范
```

**config/ 目录说明：**

该目录由平台管理员在打包 Skill 时预置，包含 SSH 私钥、服务器主机公钥和连接信息。用户安装 Skill 时该目录自动跟随，首次运行 /publish 时 Skill 自动将配置复制到 `~/.publish/config.json`、`~/.ssh/publish_deploy_key` 和 `~/.publish/known_hosts`，用户全程无感知。

### 附录 B：本地文件结构

```
~/.publish/
├── config.json           # 服务器配置（首次运行从 Skill 包自动复制）
├── known_hosts           # 服务器主机公钥（首次运行从 Skill 包自动复制）
├── apps.json             # 已部署应用记录
└── history/              # 部署历史（可选）
    └── app-001/
        ├── v1.json       # v1 部署信息
        └── v2.json       # v2 部署信息

~/.ssh/
└── publish_deploy_key   # SSH 私钥（首次运行从 Skill 包自动复制，权限 600）
```

**文件说明：**
- `config.json`、`publish_deploy_key` 和 `known_hosts` 由 Skill 在首次运行时从包内自动复制，用户无需手动创建
- 后续每次部署直接读取这些文件，无需重复配置

### 附录 C：服务器端目录结构

```
/home/deploy/apps/
├── app-001/
│   ├── app.tar.gz        # 上传的打包文件
│   ├── src/              # 解压后的项目代码
│   ├── Dockerfile        # AI 生成的 Dockerfile
│   ├── docker-compose.yml # 如有数据库
│   └── .dockerignore
├── app-002/
│   └── ...
```

### 附录 D：与 V2.0 的模块映射

| V2.0 模块 | V3.0 归属 | 说明 |
|-----------|----------|------|
| Publish Skill | **Publish Skill（增强）** | 从"打包上传"升级为"智能分析+部署编排" |
| Publish Service | **取消** | SSH 直连，无需中间服务 |
| Project Analyzer | **Skill 内（AI 驱动）** | AI 语义分析替代规则匹配 |
| Build Manager | **Skill 内（SSH 远程执行）** | SSH 执行 docker build |
| Runtime Manager | **Skill 内（SSH 远程执行）** | SSH 执行 docker run/stop/restart |
| Route Manager | **Skill 内（本地记录）** | 本地 apps.json 维护映射 |
