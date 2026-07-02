# AI 应用发布能力技术方案

> Version：V2.0
> Status：Design
> Date：2026-06-30
> 基于 vibecoding 场景的多类型应用快捷部署方案

---

# 1. 项目背景

## 1.1 建设背景

随着大语言模型的发展，AI Coding 工具（如龙虾、Qoder、Claude Code、Cursor 等）已经能够帮助业务人员快速完成应用开发。业务人员只需要通过自然语言描述需求，即可生成一个可运行的 Web 应用、管理后台或自动化工具。

然而，在应用开发完成之后，仍然存在一个明显的断层：

- AI 可以生成完整项目；
- 本地可以正常运行；
- 但业务人员通常缺乏服务器、Docker、Nginx、SSH 等运维知识；
- 导致大量 AI 开发出来的应用只能停留在本地，无法真正投入使用。

**应用发布（Publish）能力成为连接 AI Coding 与业务落地之间的最后一公里。**

## 1.2 当前痛点

业务人员完成 AI Coding 后，应用上线需要经历：申请服务器 → 登录服务器 → 安装运行环境 → 上传代码 → 启动服务 → 配置 Nginx → 配置访问地址。整个过程涉及 Linux、SSH、Docker、Nginx、HTTPS 等大量运维知识，对业务人员而言门槛过高。

## 1.3 建设目标

- 提供一键发布能力，降低应用上线门槛；
- 屏蔽服务器、部署、配置等运维细节；
- 支持多种应用类型（静态站点、Node.js、Python、全栈等）；
- 保持整体架构轻量化，不引入完整 PaaS；
- 为后续能力扩展预留架构演进空间。

## 1.4 MVP 范围

**包括：**

- 支持 AI Coding 项目一键发布
- 自动识别项目类型（静态/Node.js/Python/全栈等）
- 自动构建项目
- 自动部署到平台服务器
- 自动启动应用
- 自动生成访问地址
- 支持多个应用共存（Docker 容器隔离）

**暂不考虑：**

- Kubernetes / 多机调度
- 自动扩缩容
- CI/CD 流水线
- 应用市场 / 权限中心
- 日志中心 / 完整 PaaS

---

# 2. 关键设计决策

本方案在需求分析阶段经过多轮论证，确定了以下核心决策：

## 2.1 应用类型：多种混合

vibecoding 的产出类型不固定，包括但不限于：

- 纯 HTML 静态页面（单文件或简单站点）
- Node.js 后端服务（Express/NestJS/Koa）
- Python 后端服务（FastAPI/Flask/Django）
- 一体化全栈框架（Next.js/Nuxt.js/SvelteKit）
- 前后端分离项目（client/ + server/）
- 全栈 + 数据库项目

**方案必须能自适应识别和适配所有类型。**

## 2.2 服务器环境：平台统一托管

用户没有自己的服务器。由平台提供服务器，将用户应用部署在平台自有机器上。平台对服务器有完全控制权（root 权限，可自由安装 Docker 等软件）。

## 2.3 隔离方式：Docker 容器隔离

每个用户应用运行在独立 Docker 容器中，实现：

- **环境隔离**：不同应用可使用不同运行时版本（Node 16 / Node 20 / Python 3.11 等）
- **资源限制**：CPU/内存可配额控制
- **安全隔离**：一个应用被入侵不会影响其他应用
- **生命周期管理**：统一的 docker start/stop/rm 管理

### 为什么选择 Docker 而非 PM2？

| 维度 | PM2 | Docker |
|------|-----|--------|
| 支持语言 | 仅 Node.js | 所有语言（Node/Python/Java/Go/静态站点） |
| 环境隔离 | 无（共享宿主环境） | 完整隔离（不同版本运行时共存） |
| 资源限制 | 不支持 | 原生支持 CPU/内存限制 |
| 安全隔离 | 弱（进程级） | 强（容器级） |
| 静态站点支持 | 不支持（需额外 Nginx） | 支持（nginx:alpine 容器） |
| 生命周期管理 | pm2 start/stop | docker start/stop（统一） |

PM2 仅适用于 Node.js 单一场景，无法覆盖"多种混合应用类型"的核心需求。Docker 通过不同的基础镜像即可适配所有应用类型，上层管理逻辑完全一致。

## 2.4 访问方式：端口模式起步，预留路径升级

**MVP 阶段采用端口模式**：每个应用分配独立端口，如 `yourplatform.com:30001`。

### 端口模式 vs 路径模式对比

| 维度 | 端口模式 | 路径模式 |
|------|---------|---------|
| 实现复杂度 | 极低（Docker 原生端口映射） | 中等（需 Nginx 反向代理 + 路径重写） |
| 应用改造 | 零改造 | 需解决路径前缀冲突 |
| 防火墙兼容 | 差（非标准端口可能被拦） | 好（只走 80/443） |
| HTTPS | 基本不可用 | 天然支持 |
| vibecoding 适配性 | 完美（AI 代码直接能用） | 差（AI 代码默认不支持 base path） |
| URL 美观 | 一般（带端口号） | 好（路径清晰） |

### 选择端口模式的理由

1. **vibecoding 适配性**：AI 生成的代码默认假设运行在根路径，端口模式零改造即可部署
2. **MVP 快速验证**：Docker 原生端口映射，不需要 Nginx 反向代理层
3. **架构预留**：Docker 容器内部端口固定，未来加一层 Nginx 即可切换到路径模式或子域名模式

### 路径模式的核心障碍

路径模式存在**路径前缀冲突**问题——当应用挂载到 `/apps/app1/` 下时，应用内部的绝对路径资源引用（`/logo.png`、`/api/users`）会断裂。对 vibecoding 应用尤其严重，因为 AI 生成的代码默认假设根路径运行。

未来升级到路径模式时，需要通过以下手段解决：
- 构建时注入 base path 配置（React Router basename、Next.js basePath 等）
- Build Manager 自动将 HTML 中的绝对路径改为相对路径
- 对无法适配的应用，提供子域名模式作为备选

---

# 3. 技术可行性分析

## 3.1 技术链路成熟度

| 环节 | 技术手段 | 成熟度 | 风险 |
|------|---------|--------|------|
| AI 工具内执行部署逻辑 | Skill（技能）形式 | 成熟 | 低 |
| 本地与服务器通信 | HTTP API / SCP | 成熟 | 低 |
| 应用类型自动识别 | 分析 package.json / requirements.txt 等 | 成熟 | 低 |
| 应用容器化 | 自动生成 Dockerfile + docker build | 成熟 | 低 |
| 应用隔离运行 | Docker 容器 | 生产级 | 低 |
| 端口分配与访问 | Docker 端口映射 + 端口池管理 | 简单可靠 | 低 |
| 进程保活 | Docker restart policy | 原生支持 | 低 |
| 多容器编排 | Docker Compose | 成熟 | 低 |

**结论：技术链路完全可行，所有环节均为经过验证的成熟技术。**

## 3.2 核心风险点

不是技术能不能做，而是以下三个实现细节需要注意：

1. **AI 生成代码写死端口**：`app.listen(3000)` 需自动改为 `app.listen(process.env.PORT || 3000)`
2. **AI 生成代码写死 API 地址**：`fetch('http://localhost:3001/api')` 需自动改为相对路径或环境变量
3. **路径前缀冲突**（未来路径模式时）：需通过构建时注入或子域名解决

---

# 4. 整体架构设计

## 4.1 架构总览

```
                AI Coding Tool
        (Qoder / 龙虾 / Claude Code)
                     │
                     │ Publish
                     ▼
              Publish Skill
              (客户端入口)
                     │
               Publish API
                     │
                     ▼
            Publish Service
           (流程编排中心)
                     │
     ┌───────────┬───┴───────┬────────────┐
     ▼           ▼           ▼            ▼
 Project     Build       Runtime      Route
 Analyzer    Manager     Manager      Manager
     │           │           │            │
     └───────────┴───────────┴────────────┘
                     │
               Linux Server
              (Docker Engine)
                     │
                     ▼
          yourplatform.com:30001
```

## 4.2 设计原则

### 统一运行时原则

所有应用类型（静态/Node.js/Python/全栈）统一通过 Docker 容器运行。上层管理逻辑（端口分配、生命周期管理、路由配置）完全一致，差异仅在 Dockerfile 模板。

### 模块解耦原则

构建、运行、路由分别由独立模块负责，模块间通过接口交互。任何模块替换底层实现不影响其他模块。

### 可演进原则

架构支持未来平滑演进：
- Runtime Manager：Docker → Kubernetes
- Route Manager：端口模式 → 路径模式 → 子域名模式
- Build Manager：可增加更多框架适配

---

# 5. 各模块详细设计

## 5.1 Publish Skill（客户端入口）

### 职责

Publish Skill 是 AI Coding 工具侧的入口，职责保持尽可能简单：

- 获取当前项目路径
- 收集发布参数（应用名称等）
- 将项目打包并上传到 Publish Service
- 展示部署结果（访问地址、状态）

### 设计要点

```
AI Tool
    │
    ▼
Publish Skill
    │
    ├─ 1. 扫描项目目录
    ├─ 2. 打包项目文件（tar.gz）
    ├─ 3. 上传到 Publish API（HTTP POST）
    └─ 4. 等待并展示部署结果
```

**Skill 不负责部署逻辑**，仅负责打包和上传。未来接入新的 AI Coding 工具，仅需开发对应 Skill。

### 通信方式

采用 HTTP API 而非 SSH/SCP：

- 更安全：不需要向客户端分发 SSH 密钥
- 更可控：API 可加鉴权、限流
- 更易扩展：支持异步部署、进度查询

---

## 5.2 Publish Service（流程编排）

### 职责

Publish Service 是整个系统的核心，负责统一编排发布流程：

```
收到发布请求
    │
    ▼
调用 Project Analyzer → 获取项目类型信息
    │
    ▼
调用 Build Manager → 构建项目，生成可部署产物
    │
    ▼
调用 Runtime Manager → 创建容器、分配端口、启动应用
    │
    ▼
调用 Route Manager → 生成访问地址（如需要）
    │
    ▼
返回发布结果（URL + 状态）
```

### API 设计

| 接口 | 方法 | 说明 |
|------|------|------|
| `/api/publish` | POST | 上传项目并触发部署 |
| `/api/apps` | GET | 查询所有应用列表 |
| `/api/apps/{id}` | GET | 查询单个应用状态 |
| `/api/apps/{id}/stop` | POST | 停止应用 |
| `/api/apps/{id}/restart` | POST | 重启应用 |
| `/api/apps/{id}` | DELETE | 删除应用 |
| `/api/apps/{id}/logs` | GET | 查看应用日志 |

---

## 5.3 Project Analyzer（项目分析）

### 职责

自动识别项目类型，输出统一的项目元信息，供后续模块使用。

### 识别规则

```
扫描项目根目录
    │
    ├─ 有 package.json？
    │    ├─ 含 next 依赖 → 一体化全栈框架（Next.js）
    │    ├─ 含 nuxt 依赖 → 一体化全栈框架（Nuxt.js）
    │    ├─ 含 express/koa/nestjs → Node.js 后端服务
    │    ├─ 含 react/vue + vite → 前端框架（需构建）
    │    └─ 其他 → Node.js 通用项目
    │
    ├─ 有 requirements.txt / pyproject.toml？ → Python 项目
    │
    ├─ 有 pom.xml？ → Spring Boot 项目
    │
    ├─ 有 go.mod？ → Go 项目
    │
    ├─ 有 Dockerfile？ → 自定义 Docker 项目
    │
    ├─ 有 client/ + server/ 目录？ → 前后端分离项目
    │
    └─ 有 .html 文件 且无上述配置？ → 纯静态站点
```

### 输出格式

```json
{
  "app_id": "user123-myapp",
  "app_type": "static | nodejs | python | fullstack-unified | fullstack-separated | fullstack-db",
  "framework": "nextjs | express | fastapi | none",
  "language": "node | python | java | go | static",
  "build_required": true,
  "build_command": "npm run build",
  "start_command": "npm start",
  "entry": "index.html | server.js | main.py",
  "port": 3000,
  "needs_database": false,
  "database_type": "postgresql | mysql | sqlite | none"
}
```

### AI 代码修复能力

Project Analyzer 还负责检测并修复 AI 生成代码中的常见问题：

**问题一：写死端口**

```javascript
// 检测前
app.listen(3000)

// 修复后
app.listen(process.env.PORT || 3000)
```

**问题二：写死 API 地址**

```javascript
// 检测前
const API_BASE = 'http://localhost:3001'

// 修复后
const API_BASE = process.env.API_BASE || ''
```

**问题三：HTML 绝对路径**

```html
<!-- 检测前 -->
<link href="/style.css" />
<img src="/images/logo.png" />

<!-- 修复后 -->
<link href="./style.css" />
<img src="./images/logo.png" />
```

---

## 5.4 Build Manager（项目构建）

### 职责

根据 Project Analyzer 的识别结果，执行对应的构建流程，生成可部署的 Docker 镜像。

### 构建流程

构建在**服务器端**完成（Skill 上传源码后，由 Build Manager 在服务器上构建），避免本地环境差异。

### Dockerfile 自动生成

Build Manager 根据 app_type 选择对应的 Dockerfile 模板：

#### 模板一：纯静态站点

```dockerfile
FROM nginx:alpine
COPY . /usr/share/nginx/html
EXPOSE 80
CMD ["nginx", "-g", "daemon off;"]
```

#### 模板二：Node.js 后端

```dockerfile
FROM node:18-alpine
WORKDIR /app
COPY package*.json ./
RUN npm install --production
COPY . .
EXPOSE 3000
CMD ["node", "server.js"]
```

#### 模板三：Python 后端

```dockerfile
FROM python:3.11-slim
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY . .
EXPOSE 8000
CMD ["uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8000"]
```

#### 模板四：一体化全栈框架（Next.js）

```dockerfile
FROM node:18-alpine
WORKDIR /app
COPY package*.json ./
RUN npm install
COPY . .
RUN npm run build
EXPOSE 3000
CMD ["npm", "start"]
```

#### 模板五：前后端分离（后端托管前端）

```dockerfile
# 多阶段构建
# 阶段一：构建前端
FROM node:18-alpine AS frontend-builder
WORKDIR /frontend
COPY client/ .
RUN npm install && npm run build

# 阶段二：构建后端
FROM node:18-alpine
WORKDIR /app
COPY server/ .
COPY --from=frontend-builder /frontend/dist/ ./static/
RUN npm install --production
# 自动注入静态文件托管代码
EXPOSE 3000
CMD ["node", "server.js"]
```

#### 模板六：全栈 + 数据库（Docker Compose）

```yaml
# docker-compose.yml（自动生成）
version: '3.8'
services:
  app:
    build: .
    ports:
      - "${ASSIGNED_PORT}:3000"
    environment:
      - DATABASE_URL=postgresql://app:${DB_PASSWORD}@db:5432/appdb
      - PORT=3000
    depends_on:
      - db
    restart: unless-stopped
  db:
    image: postgres:15-alpine
    environment:
      - POSTGRES_USER=app
      - POSTGRES_PASSWORD=${DB_PASSWORD}
      - POSTGRES_DB=appdb
    volumes:
      - ${APP_ID}-db:/var/lib/postgresql/data
    restart: unless-stopped
volumes:
  ${APP_ID}-db:
```

### 构建结果

Build Manager 完成构建后，产出：
- Docker 镜像（或 docker-compose.yml）
- 构建日志（成功/失败 + 详细输出）

---

## 5.5 Runtime Manager（运行时管理）

### 职责

Runtime Manager 是整个系统最重要的模块，负责管理所有运行中的应用：

- 分配运行端口
- 启动/停止/重启应用容器
- 查询运行状态
- 管理容器生命周期

### 端口管理

**端口池设计：**

| 端口范围 | 用途 |
|---------|------|
| 31001 - 39999 | 应用端口池（约 9000 个可用端口） |
| 5432 | PostgreSQL（内部） |
| 3306 | MySQL（内部） |
| 6379 | Redis（内部） |

**分配流程：**

```
部署请求到达
    │
    ▼
查询端口池，找到最小可用端口
    │
    ▼
标记端口为已占用
    │
    ▼
启动容器时映射该端口
    │
    ▼
应用删除时，释放端口回池
```

**端口分配记录：**

```json
{
  "app_id": "app-001",
  "port": 31001,
  "container_id": "a1b2c3d4...",
  "status": "running",
  "started_at": "2026-06-30T10:00:00Z"
}
```

### 容器生命周期管理

| 操作 | 命令 | 说明 |
|------|------|------|
| 启动 | `docker run -d --name {app_id} -p {port}:{inner_port} {image}` | 启动容器并映射端口 |
| 停止 | `docker stop {app_id}` | 优雅停止容器 |
| 重启 | `docker restart {app_id}` | 重启容器 |
| 删除 | `docker stop {app_id} && docker rm {app_id}` | 停止并删除容器 |
| 状态 | `docker inspect {app_id}` | 查询容器状态 |
| 日志 | `docker logs --tail 100 {app_id}` | 查看应用日志 |

### 自动保活

所有容器启动时配置 `--restart unless-stopped`，容器崩溃后自动重启：

```bash
docker run -d \
  --name app-001 \
  -p 31001:3000 \
  --restart unless-stopped \
  --memory=512m \
  --cpus=1.0 \
  app-001:latest
```

### 资源限制

每个容器可配置资源上限，防止单个应用耗尽服务器资源：

```bash
--memory=512m        # 内存上限 512MB
--cpus=1.0           # CPU 上限 1 核
```

---

## 5.6 Route Manager（路由管理）

### MVP 阶段（端口模式）

MVP 阶段 Route Manager 职责较轻，主要维护 URL 与端口的映射关系：

| 应用 | 内部端口 | 访问地址 |
|------|---------|---------|
| app-001 | 31001 | `http://yourplatform.com:31001` |
| app-002 | 31002 | `http://yourplatform.com:31002` |

Route Manager 维护一张映射表，记录每个应用的访问地址。

### 未来升级（路径模式）

当需要解决防火墙兼容和 HTTPS 问题时，Route Manager 升级为 Nginx 反向代理管理：

```nginx
# 自动生成的 Nginx 配置
location /apps/app-001/ {
    proxy_pass http://127.0.0.1:31001/;
    proxy_set_header Host $host;
    proxy_set_header X-Real-IP $remote_addr;
}
```

用户访问 `https://yourplatform.com/apps/app-001/`，Nginx 转发到容器端口 31001。

### Route Manager 的核心价值

Route Manager 屏蔽了内部端口细节：
- 用户永远访问固定 URL，内部端口可自由调整
- 端口模式 → 路径模式 → 子域名模式的升级只需改 Route Manager，上层流程不变

---

# 6. 不同类型应用的处理方案

## 6.1 应用类型总览

| 应用类型 | 识别方式 | 构建方式 | 运行时 | 容器数 | 复杂度 |
|---------|---------|---------|--------|--------|--------|
| 纯静态站点 | 无构建配置 + HTML 文件 | 无构建，直接打包 | nginx:alpine | 1 | 低 |
| Node.js 后端 | package.json + express/koa | npm install | node:18 | 1 | 低 |
| Python 后端 | requirements.txt | pip install | python:3.11 | 1 | 低 |
| 一体化全栈 | package.json + next/nuxt | npm install + build | node:18 | 1 | 低 |
| 前后端分离 | client/ + server/ 目录 | 前端 build + 后端 install + 整合 | node:18 | 1 | 中 |
| 全栈 + 数据库 | 分离项目 + DB 依赖 | 同分离 + DB 初始化 | docker-compose | 2 | 中高 |

## 6.2 纯静态站点

### 识别

- 无 package.json / requirements.txt / pom.xml / go.mod
- 存在 .html 文件

### 处理

```
Project Analyzer → app_type: "static", build_required: false
    ↓
Build Manager → 直接打包文件，生成 nginx:alpine 镜像
    ↓
Runtime Manager → docker run -p {port}:80 nginx-static
    ↓
Route Manager → 返回 yourplatform.com:{port}
```

### 特点

- 构建耗时：秒级（无构建步骤）
- 镜像大小：约 7MB（nginx:alpine）
- 启动速度：毫秒级
- 路径前缀冲突风险：低（AI 生成的 HTML 倾向使用相对路径）

## 6.3 Node.js 后端

### 识别

- 有 package.json
- 含 express / koa / nestjs / fastify 等依赖
- 无 client/ + server/ 分离结构

### 处理

```
Project Analyzer → app_type: "nodejs", framework: "express"
    ↓
Build Manager → npm install，生成 node:18-alpine 镜像
    ↓
Runtime Manager → docker run -p {port}:3000 node-app
    ↓
Route Manager → 返回 yourplatform.com:{port}
```

### AI 代码修复

自动检测并修复写死的端口：
```javascript
// 修复前：app.listen(3000)
// 修复后：app.listen(process.env.PORT || 3000)
```

## 6.4 Python 后端

### 识别

- 有 requirements.txt 或 pyproject.toml

### 处理

```
Project Analyzer → app_type: "python", framework: "fastapi"
    ↓
Build Manager → pip install，生成 python:3.11-slim 镜像
    ↓
Runtime Manager → docker run -p {port}:8000 python-app
    ↓
Route Manager → 返回 yourplatform.com:{port}
```

## 6.5 一体化全栈框架（Next.js / Nuxt.js）

### 识别

- 有 package.json
- 含 next / nuxt / sveltekit 依赖

### 处理

```
Project Analyzer → app_type: "fullstack-unified", framework: "nextjs"
    ↓
Build Manager → npm install + npm run build，生成 node:18 镜像
    ↓
Runtime Manager → docker run -p {port}:3000 nextjs-app
    ↓
Route Manager → 返回 yourplatform.com:{port}
```

### 特点

- 前端和后端在同一个框架内，天然一体
- 单容器同时服务页面和 API
- 路径前缀冲突风险低（框架自处理路由）

## 6.6 前后端分离项目

### 识别

- 存在 client/ + server/ 目录结构
- client/ 下有前端项目（package.json + react/vue）
- server/ 下有后端项目（package.json + express 或 requirements.txt + fastapi）

### 处理策略：后端托管前端

**核心思路：构建时把前端产物嵌入后端，运行时后端同时服务静态文件和 API。**

```
Project Analyzer → app_type: "fullstack-separated"
    ↓
Build Manager:
    1. 构建前端：cd client && npm run build → client/dist/
    2. 复制前端产物到后端静态目录：cp client/dist/ server/static/
    3. 注入静态文件托管代码到后端
    4. 构建后端 Docker 镜像（多阶段构建）
    ↓
Runtime Manager → docker run -p {port}:3000 fullstack-app
    ↓
Route Manager → 返回 yourplatform.com:{port}
```

### 自动注入的静态文件托管代码

```javascript
// Express 后端自动注入
app.use(express.static('static'))
app.get('*', (req, res) => {
  if (!req.path.startsWith('/api')) {
    res.sendFile(path.join(__dirname, 'static', 'index.html'))
  }
})
```

### AI 代码修复

自动修复前端代码中写死的 API 地址：
```javascript
// 修复前：const API_BASE = 'http://localhost:3001'
// 修复后：const API_BASE = ''  // 同源
```

### 优势

- 单容器，单端口
- 前端和后端同源，无跨域（CORS）问题
- 前端 `/api/users` 相对路径请求直接打到同容器后端

## 6.7 全栈 + 数据库项目

### 识别

- 前后端分离结构
- 后端代码中有数据库依赖（检测到 DATABASE_URL / sequelize / sqlalchemy / prisma 等）

### 处理策略：Docker Compose 编排

```
Project Analyzer → app_type: "fullstack-db", needs_database: true
    ↓
Build Manager → 同分离项目构建 + 生成 docker-compose.yml
    ↓
Runtime Manager → docker-compose up -d
    ↓
Route Manager → 返回 yourplatform.com:{port}（只暴露 app 容器端口）
```

### docker-compose.yml 自动生成

```yaml
version: '3.8'
services:
  app:
    build: .
    ports:
      - "31001:3000"
    environment:
      - DATABASE_URL=postgresql://app:${DB_PASSWORD}@db:5432/appdb
      - PORT=3000
    depends_on:
      - db
    restart: unless-stopped
  db:
    image: postgres:15-alpine
    environment:
      - POSTGRES_USER=app
      - POSTGRES_PASSWORD=${DB_PASSWORD}
      - POSTGRES_DB=appdb
    volumes:
      - app-001-db:/var/lib/postgresql/data
    restart: unless-stopped
volumes:
  app-001-db:
```

### 关键点

- 数据库用 Docker Volume 做持久化，应用删除后数据库数据仍保留
- 应用通过 DATABASE_URL 环境变量连接数据库，Runtime Manager 自动注入
- 只暴露 app 容器端口，数据库不对外暴露

---

# 7. 安全隔离机制

## 7.1 容器级隔离

| 隔离维度 | 实现方式 |
|---------|---------|
| 文件系统 | 每个容器独立文件系统，互不可见 |
| 进程空间 | 容器间进程隔离，互不可见 |
| 网络端口 | 每个容器独立端口，互不冲突 |
| 运行环境 | 不同容器可使用不同运行时版本 |
| 资源限制 | CPU/内存配额，防止单应用耗尽资源 |

## 7.2 网络隔离

- 应用容器默认使用 Docker bridge 网络
- 数据库容器不对外暴露端口，只在 Docker 内部网络通信
- 未来可升级为 Docker 自定义网络，按用户/租户隔离

## 7.3 资源限制

每个容器启动时配置资源上限：

```bash
docker run -d \
  --name app-001 \
  -p 31001:3000 \
  --memory=512m \
  --memory-swap=512m \
  --cpus=1.0 \
  --restart unless-stopped \
  app-001:latest
```

## 7.4 数据持久化

| 数据类型 | 存储方式 | 生命周期 |
|---------|---------|---------|
| 应用代码 | 容器内（构建时 COPY） | 随容器删除 |
| 数据库数据 | Docker Volume | 应用删除后保留 |
| 应用日志 | Docker logs + 可选 Volume | 随容器删除或持久化 |
| 用户上传文件 | Docker Volume（如需要） | 应用删除后保留 |

---

# 8. 部署流程说明

## 8.1 完整部署流程

```
用户在 AI Coding 工具中点击「发布」
    │
    ▼
Publish Skill 打包项目文件
    │
    ▼
Publish Skill 上传到 Publish Service（HTTP API）
    │
    ▼
Publish Service 调用 Project Analyzer
    │
    ├─ 识别项目类型（static/nodejs/python/fullstack）
    ├─ 检测并修复 AI 代码问题（写死端口、写死 API 地址等）
    └─ 输出项目元信息
    │
    ▼
Publish Service 调用 Build Manager
    │
    ├─ 选择对应 Dockerfile 模板
    ├─ 执行构建（npm install / pip install / npm run build 等）
    ├─ 生成 Docker 镜像
    └─ 返回构建结果 + 日志
    │
    ▼
Publish Service 调用 Runtime Manager
    │
    ├─ 分配可用端口
    ├─ 启动 Docker 容器（docker run 或 docker-compose up）
    └─ 返回运行状态
    │
    ▼
Publish Service 调用 Route Manager
    │
    ├─ 记录 URL → 端口映射
    └─ 返回访问地址
    │
    ▼
Publish Service 返回部署结果给 Publish Skill
    │
    ▼
Publish Skill 展示结果：
    "部署成功！访问地址：http://yourplatform.com:31001"
```

## 8.2 构建位置

构建在**服务器端**完成：

- Skill 上传项目源码到服务器
- Build Manager 在服务器上执行构建（npm install / docker build）
- 避免本地环境差异影响构建结果
- 服务器统一安装构建工具链

## 8.3 服务器环境要求

| 组件 | 最低版本 | 用途 |
|------|---------|------|
| Docker Engine | 24.0+ | 容器运行时 |
| Docker Compose | 2.0+ | 多容器编排 |
| Nginx | 1.20+ | 反向代理（未来路径模式） |
| Node.js | 18 LTS | 构建工具链 |
| Python | 3.11 | 构建工具链 |

---

# 9. 实施建议

## 9.1 分阶段实施路线

### 第一阶段：MVP 核心闭环（2-3 周）

**目标：** 打通从 vibecoding 到部署访问的完整链路

- 实现 Publish Skill（打包 + 上传）
- 实现 Publish Service（流程编排）
- 实现 Project Analyzer（识别 3 种类型：静态站点 / Node.js / Next.js）
- 实现 Build Manager（自动生成 Dockerfile + docker build）
- 实现 Runtime Manager（端口分配 + docker run）
- 实现 Route Manager（端口模式 URL 映射）
- 端口模式访问

### 第二阶段：多类型支持 + 管理（2-3 周）

**目标：** 覆盖更多应用类型，提供应用管理能力

- Project Analyzer 增加识别：Python / 前后端分离 / 全栈+数据库
- Build Manager 增加对应 Dockerfile 模板
- Runtime Manager 支持 docker-compose 编排
- AI 代码自动修复（端口/API 地址/HTML 路径）
- 应用管理 API（列表/停止/重启/删除/日志）

### 第三阶段：体验优化（2-3 周）

**目标：** 提升访问体验和安全性

- Route Manager 升级为 Nginx 反向代理（路径模式）
- 解决路径前缀冲突（base path 注入 + 子域名备选）
- HTTPS 支持（Let's Encrypt 自动证书）
- 资源监控 + 告警

## 9.2 技术选型建议

| 组件 | 推荐技术 | 理由 |
|------|---------|------|
| Publish Service | Node.js (Express/Fastify) 或 Go | 轻量 HTTP 服务，与 Skill 生态一致 |
| Project Analyzer | Node.js | 文件解析能力强，JSON 处理方便 |
| Build Manager | Shell + Docker CLI | 直接调用 docker 命令最简单可靠 |
| Runtime Manager | Shell + Docker CLI | 同上 |
| Route Manager | Nginx + 配置文件生成 | 成熟稳定，配置即代码 |
| Publish Skill | Markdown (Skill 定义) | 遵循各 AI 工具的 Skill 规范 |
| 数据存储 | SQLite（MVP）/ PostgreSQL（后续） | 轻量起步，可平滑升级 |

## 9.3 关键注意事项

1. **服务器端构建**：构建在服务器完成，避免本地环境差异。服务器需预装 Docker、Node.js、Python 构建工具链。

2. **端口回收**：应用删除时必须释放端口回端口池。建议定期扫描实际运行容器与端口分配表的一致性。

3. **Docker 镜像清理**：定期清理未使用的 Docker 镜像和容器，防止磁盘空间耗尽。建议配置 cron 定时执行 `docker image prune -f`。

4. **AI 代码修复的容错性**：自动修复 AI 生成代码时，必须保留原始文件备份。修复失败时回退到原始代码，并提示用户手动修复。

5. **数据库密码管理**：自动生成的数据库密码需安全存储，不可明文写入配置文件。建议使用 Docker secrets 或环境变量文件。

6. **日志管理**：Docker 容器日志默认无上限，需配置 `--log-opt max-size=10m --log-opt max-file=3` 防止日志撑满磁盘。

---

# 10. 未来演进路线

```
MVP（当前）
  ├─ Docker 单机部署
  ├─ 端口模式访问
  ├─ 单服务器
  └─ 基本应用管理

    ↓ 演进

V2（路径模式 + HTTPS）
  ├─ Nginx 反向代理（路径模式）
  ├─ HTTPS + 自动证书
  ├─ 资源监控
  └─ 应用日志面板

    ↓ 演进

V3（多机 + 编排）
  ├─ Docker Swarm / Kubernetes
  ├─ 多机调度
  ├─ 子域名模式 + 自定义域名
  └─ 持久化存储管理

    ↓ 演进

V4（完整 PaaS）
  ├─ 用户体系 + 权限
  ├─ CI/CD 流水线
  ├─ 应用市场
  ├─ 自动扩缩容
  └─ 计费系统
```

每个阶段都是上一阶段的平滑升级，核心模块（Publish Service / Build Manager / Runtime Manager / Route Manager）的接口不变，仅替换底层实现。

---

# 附录 A：各应用类型部署对比矩阵

| 维度 | 纯静态站点 | Node.js 后端 | Python 后端 | 一体化全栈 | 前后端分离 | 全栈+数据库 |
|------|-----------|-------------|------------|-----------|-----------|------------|
| 识别信号 | HTML + 无构建配置 | package.json + express | requirements.txt | package.json + next | client/ + server/ | 分离 + DB 依赖 |
| 构建步骤 | 无 | npm install | pip install | npm install + build | 前端 build + 后端 install | 同分离 |
| Docker 镜像 | nginx:alpine | node:18-alpine | python:3.11-slim | node:18-alpine | node:18-alpine | 多镜像 |
| 镜像大小 | ~7MB | ~150MB | ~120MB | ~200MB | ~200MB | ~250MB + DB |
| 容器数 | 1 | 1 | 1 | 1 | 1 | 2 |
| 启动速度 | 毫秒级 | 秒级 | 秒级 | 秒级 | 秒级 | 秒级 |
| 端口分配 | 80 → 宿主端口 | 3000 → 宿主端口 | 8000 → 宿主端口 | 3000 → 宿主端口 | 3000 → 宿主端口 | app 端口映射 |
| 路径冲突风险 | 低 | 中 | 中 | 低 | 中高 | 中高 |
| AI 代码修复 | HTML 路径 | 端口修复 | 端口修复 | 通常无需 | 端口+API地址 | 端口+API+DB连接 |

---

# 附录 B：API 接口规范

## 发布接口

```
POST /api/publish
Content-Type: multipart/form-data

Body:
  - file: 项目打包文件（tar.gz）
  - app_name: 应用名称（可选，默认从项目目录推断）

Response:
{
  "app_id": "app-001",
  "status": "deploying",
  "app_type": "nodejs",
  "framework": "express"
}
```

## 查询部署状态

```
GET /api/apps/{app_id}/status

Response:
{
  "app_id": "app-001",
  "status": "running",
  "url": "http://yourplatform.com:31001",
  "port": 31001,
  "started_at": "2026-06-30T10:00:00Z",
  "container_id": "a1b2c3d4..."
}
```

## 应用管理

```
GET    /api/apps                    # 列出所有应用
GET    /api/apps/{id}               # 查询应用详情
POST   /api/apps/{id}/stop          # 停止应用
POST   /api/apps/{id}/restart       # 重启应用
DELETE /api/apps/{id}               # 删除应用
GET    /api/apps/{id}/logs          # 查看应用日志
```
