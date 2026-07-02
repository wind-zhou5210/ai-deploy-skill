# Dockerfile 生成策略和模板

> 本文档定义 Dockerfile Generator 模块的生成策略和各类型项目的 Dockerfile 模板。AI 根据 Project Analyzer 的分析结果，定制生成 Dockerfile，而非从固定模板中选择。V4.0 新增 APP_PREFIX 环境变量注入。

---

## 1. AI 生成决策树

AI 生成 Dockerfile 时，根据以下决策树逐层确定配置：

```
输入：Project Analyzer 的分析结果
    │
    ▼
AI 决策：
    │
    ├─ 1. 基础镜像选什么？
    │    - Node.js → {registry}/node:18-alpine（默认，体积小）
    │    - Node.js + 原生模块（sharp/canvas/node-gyp）→ {registry}/node:18-slim（需编译工具）
    │    - Python → {registry}/python:3.11-slim
    │    - 静态站点 → {registry}/nginx:alpine
    │    - 全栈框架（Next.js）→ {registry}/node:18-alpine（多阶段构建）
    │
    ├─ 2. 需要构建步骤吗？
    │    - Next.js / Nuxt → 需要 npm run build
    │    - 纯 Express → 不需要
    │    - 前后端分离 → 需要多阶段构建（前端构建 + 后端托管）
    │    - TypeScript → 需要编译（tsc / npm run build）
    │    - 静态站点（有 vite） → 需要 npm run build
    │
    ├─ 3. 依赖安装策略？
    │    - 有 package-lock.json → npm ci（确定性安装，更快）
    │    - 无 package-lock.json → npm install
    │    - Python → pip install --no-cache-dir -r requirements.txt
    │    - 生产环境 → npm ci --production（不装 devDependencies）
    │
    ├─ 4. 端口暴露？
    │    - 使用 Project Analyzer 识别的 listen_port
    │    - EXPOSE 指令声明端口（文档性质，实际映射在 docker run 时指定）
    │
    ├─ 5. 启动命令？
    │    - 使用 Project Analyzer 识别的 start_command
    │    - 生产环境优化：
    │      · FastAPI → uvicorn 加 --workers 2
    │      · Node.js → 可加 --max-old-space-size=512
    │      · Next.js → 使用 standalone 输出的 server.js
    │
    ├─ 6. 路径前缀注入（V4.0 新增）？
    │    - needs_path_fix=true 时注入 ENV APP_PREFIX=/app/{app_id}
    │    - Express → 注入 APP_PREFIX 环境变量
    │    - 前后端分离 → 注入 APP_PREFIX 环境变量
    │    - 纯静态 / Python 纯 API → 不需要注入
    │
    └─ 7. 特殊依赖？
         - 需要系统包（如 sharp 需要 libvips）→ 在 alpine 中加 apk add
         - 需要构建工具（如 node-gyp）→ 改用 slim 镜像或安装 build-base
         - 需要 Chromium（如 puppeteer）→ 单独处理
```

> **镜像仓库**：`{registry}` = `repo-test.thfund.work/thfund/harbor/release/basictech`，所有基础镜像从私有仓库拉取。

---

## 2. 各类型 Dockerfile 模板

### 2.1 静态站点（nginx:alpine）

**适用条件：** 纯 HTML/CSS/JS 文件，无后端逻辑，无构建步骤。

```dockerfile
FROM repo-test.thfund.work/thfund/harbor/release/basictech/nginx:alpine
COPY . /usr/share/nginx/html
EXPOSE 80
CMD ["nginx", "-g", "daemon off;"]
```

> **注意**：私有 nginx 镜像主配置路径为 `/usr/local/nginx/conf/nginx.conf`，非标准路径。如需自定义 nginx 配置，需挂载到正确位置。

**有构建步骤的静态站点（如 Vite 构建）：**

```dockerfile
# 阶段一：构建
FROM repo-test.thfund.work/thfund/harbor/release/basictech/node:18-alpine AS builder
WORKDIR /app
COPY package*.json ./
RUN npm ci
COPY . .
RUN npm run build

# 阶段二：托管
FROM repo-test.thfund.work/thfund/harbor/release/basictech/nginx:alpine
COPY --from=builder /app/dist /usr/share/nginx/html
EXPOSE 80
CMD ["nginx", "-g", "daemon off;"]
```

---

### 2.2 Node.js Express（node:18-alpine）

**适用条件：** Express/Koa/Fastify 后端服务，无构建步骤，JavaScript 项目。

```dockerfile
FROM repo-test.thfund.work/thfund/harbor/release/basictech/node:18-alpine
WORKDIR /app
ENV APP_PREFIX=/app/{app_id}
COPY package*.json ./
RUN npm ci --production
COPY . .
EXPOSE 3000
CMD ["node", "server.js"]
```

**关键说明：**
- 先 `COPY package*.json` 再 `npm ci`，利用 Docker 层缓存
- `--production` 不安装 devDependencies，减小镜像体积
- 端口 3000 由 Project Analyzer 识别
- `ENV APP_PREFIX` 注入路径前缀，应用代码通过 `process.env.APP_PREFIX` 读取（见 fixers.md 1.5.6）
- 容器启动时需同时注入 `-e APP_PREFIX=/app/{app_id}`（见 deploy.md）

---

### 2.3 Python FastAPI（python:3.11-slim）

**适用条件：** FastAPI / Flask 后端服务，requirements.txt 管理依赖。

```dockerfile
FROM repo-test.thfund.work/thfund/harbor/release/basictech/python:3.11-slim
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY . .
EXPOSE 8000
CMD ["uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8000"]
```

**生产环境优化（加 workers）：**

```dockerfile
FROM repo-test.thfund.work/thfund/harbor/release/basictech/python:3.11-slim
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY . .
EXPOSE 8000
CMD ["uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8000", "--workers", "2"]
```

> **说明**：纯 API 后端不需要路径前缀注入，Nginx 自动剥离路径前缀。

---

### 2.4 Next.js 一体化全栈（多阶段构建 + standalone）

**适用条件：** Next.js 14+ 项目，配置了 `output: 'standalone'`。

```dockerfile
# 阶段一：构建
FROM repo-test.thfund.work/thfund/harbor/release/basictech/node:18-alpine AS builder
WORKDIR /app
COPY package*.json ./
RUN npm ci
COPY . .
RUN npm run build

# 阶段二：运行
FROM repo-test.thfund.work/thfund/harbor/release/basictech/node:18-alpine
WORKDIR /app
ENV NODE_ENV=production
ENV APP_PREFIX=/app/{app_id}
COPY --from=builder /app/.next/standalone ./
COPY --from=builder /app/.next/static ./.next/static
COPY --from=builder /app/public ./public
EXPOSE 3000
CMD ["node", "server.js"]
```

**关键说明：**
- `standalone` 模式下，Next.js 将所有依赖打包进 `.next/standalone/`
- 需要单独复制 `static` 和 `public` 目录
- 最终镜像体积约 50MB（vs 通用模板 200MB+）
- `ENV APP_PREFIX` 注入路径前缀（Next.js 通过 basePath 配置处理，APP_PREFIX 作为备选）

**Next.js 未配置 standalone 的情况：**

```dockerfile
FROM repo-test.thfund.work/thfund/harbor/release/basictech/node:18-alpine AS builder
WORKDIR /app
COPY package*.json ./
RUN npm ci
COPY . .
RUN npm run build

FROM repo-test.thfund.work/thfund/harbor/release/basictech/node:18-alpine
WORKDIR /app
ENV NODE_ENV=production
ENV APP_PREFIX=/app/{app_id}
COPY --from=builder /app/.next ./.next
COPY --from=builder /app/node_modules ./node_modules
COPY --from=builder /app/package.json ./
COPY --from=builder /app/public ./public
EXPOSE 3000
CMD ["npm", "start"]
```

---

### 2.5 前后端分离（多阶段：前端构建 + 后端托管）

**适用条件：** 项目包含 `client/`（React+Vite）和 `server/`（Express），后端托管前端静态文件。

```dockerfile
# 阶段一：构建前端
FROM repo-test.thfund.work/thfund/harbor/release/basictech/node:18-alpine AS frontend
WORKDIR /frontend
COPY client/package*.json ./
RUN npm ci
COPY client/ .
RUN npm run build

# 阶段二：构建后端
FROM repo-test.thfund.work/thfund/harbor/release/basictech/node:18-alpine
WORKDIR /app
ENV APP_PREFIX=/app/{app_id}
COPY server/package*.json ./
RUN npm ci --production
COPY server/ .
COPY --from=frontend /frontend/dist ./public
EXPOSE 3000
CMD ["node", "server.js"]
```

**关键说明：**
- 前端构建产物（`dist/`）复制到后端的 `public/` 目录
- 后端通过 `app.use(APP_PREFIX, express.static('public'))` 托管前端
- 最终只有一个容器，简化部署
- `ENV APP_PREFIX` 注入路径前缀，后端路由和静态文件均挂载到前缀下

---

### 2.6 全栈 + 数据库（docker-compose.yml 模板）

**适用条件：** 项目需要数据库容器（PostgreSQL / MySQL / MongoDB），使用 docker compose 编排。

**Dockerfile（应用容器）：**

```dockerfile
FROM repo-test.thfund.work/thfund/harbor/release/basictech/node:18-alpine
WORKDIR /app
ENV APP_PREFIX=/app/{app_id}
COPY package*.json ./
RUN npm ci --production
COPY . .
EXPOSE 3000
CMD ["node", "server.js"]
```

**docker-compose.yml：**

```yaml
version: "3.8"

services:
  app:
    build: .
    ports:
      - "127.0.0.1:${ASSIGNED_PORT}:${INNER_PORT}"
    environment:
      - PORT=${INNER_PORT}
      - APP_PREFIX=/app/${APP_ID}
      - DATABASE_URL=postgresql://appuser:apppass@db:5432/appdb
    depends_on:
      db:
        condition: service_healthy
    restart: unless-stopped
    deploy:
      resources:
        limits:
          memory: 512M
          cpus: "1.0"
    logging:
      driver: json-file
      options:
        max-size: "10m"
        max-file: "3"

  db:
    image: repo-test.thfund.work/thfund/harbor/release/basictech/postgres:16-alpine
    environment:
      - POSTGRES_USER=appuser
      - POSTGRES_PASSWORD=apppass
      - POSTGRES_DB=appdb
    volumes:
      - db_data:/var/lib/postgresql/data
    restart: unless-stopped
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U appuser -d appdb"]
      interval: 5s
      timeout: 3s
      retries: 5

volumes:
  db_data:
```

**关键说明：**
- `ASSIGNED_PORT`、`INNER_PORT` 和 `APP_ID` 由 Skill 在 `docker compose` 启动时注入
- 端口绑定 `127.0.0.1`，仅 Nginx 网关可访问（V4.0 变更）
- `APP_PREFIX` 注入路径前缀环境变量
- 数据库使用健康检查，确保 `app` 容器在数据库就绪后才启动
- 数据卷 `db_data` 持久化数据库数据
- 资源限制和日志限制与单容器应用一致

**MySQL 版本：**

```yaml
  db:
    image: repo-test.thfund.work/thfund/harbor/release/basictech/mysql:8.0
    environment:
      - MYSQL_ROOT_PASSWORD=rootpass
      - MYSQL_DATABASE=appdb
      - MYSQL_USER=appuser
      - MYSQL_PASSWORD=apppass
    volumes:
      - db_data:/var/lib/mysql
    restart: unless-stopped
    healthcheck:
      test: ["CMD", "mysqladmin", "ping", "-h", "localhost"]
      interval: 5s
      timeout: 3s
      retries: 5
```

**MongoDB 版本：**

```yaml
  db:
    image: repo-test.thfund.work/thfund/harbor/release/basictech/mongo:7
    environment:
      - MONGO_INITDB_ROOT_USERNAME=appuser
      - MONGO_INITDB_ROOT_PASSWORD=apppass
      - MONGO_INITDB_DATABASE=appdb
    volumes:
      - db_data:/data/db
    restart: unless-stopped
    healthcheck:
      test: ["CMD", "mongosh", "--eval", "db.adminCommand('ping')"]
      interval: 5s
      timeout: 3s
      retries: 5
```

---

### 2.7 TypeScript 项目（编译 + 运行）

**适用条件：** Node.js 项目使用 TypeScript，有 `tsconfig.json`，需先编译再运行。

```dockerfile
# 阶段一：编译 TypeScript
FROM repo-test.thfund.work/thfund/harbor/release/basictech/node:18-alpine AS builder
WORKDIR /app
COPY package*.json ./
RUN npm ci
COPY tsconfig.json ./
COPY . .
RUN npm run build

# 阶段二：运行编译后的 JavaScript
FROM repo-test.thfund.work/thfund/harbor/release/basictech/node:18-alpine
WORKDIR /app
ENV APP_PREFIX=/app/{app_id}
COPY package*.json ./
RUN npm ci --production
COPY --from=builder /app/dist ./dist
EXPOSE 3000
CMD ["node", "dist/index.js"]
```

**关键说明：**
- 编译阶段安装全部依赖（含 devDependencies 中的 typescript）
- 运行阶段仅安装生产依赖，减小镜像体积
- `dist/` 目录由 `tsconfig.json` 的 `outDir` 决定
- 入口文件路径由 Project Analyzer 识别（如 `dist/index.js`）
- `ENV APP_PREFIX` 注入路径前缀

---

## 3. .dockerignore 模板

AI 生成 Dockerfile 时，同时生成 `.dockerignore` 文件，排除不必要的文件：

```dockerignore
# 依赖目录（容器内重新安装）
node_modules/

# Python 缓存
__pycache__/
*.pyc
*.pyo

# 版本控制
.git/
.gitignore

# 部署相关
.publish_backup/
docker-compose.yml

# 环境变量文件
.env
.env.local
.env.*.local

# 构建产物（容器内重新构建）
dist/
build/
.next/
.output/

# 日志文件
*.log
npm-debug.log*

# IDE 配置
.vscode/
.idea/

# 系统文件
.DS_Store
Thumbs.db

# 文档
README.md
*.md
```

**注意事项：**
- 如果项目已有 `.dockerignore`，AI 读取并尊重用户配置，仅补充缺失项
- `docker-compose.yml` 排除是因为它是编排文件，不应打入应用镜像
- `dist/` / `build/` / `.next/` 排除是因为容器内会重新构建

---

## 4. AI 生成 vs 模板选择的差异

| 场景 | 模板选择（旧方案） | AI 生成（V4.0） |
|------|-------------------|----------------|
| Next.js 项目配了 standalone 输出 | 用通用模板，镜像 200MB+ | AI 发现 standalone 配置，用多阶段构建，镜像 50MB |
| Node.js 项目依赖了 sharp（原生模块） | 用 alpine 镜像，构建失败 | AI 发现原生模块依赖，改用 slim 镜像 |
| Express 项目用了 ts-node（TypeScript） | 直接 node server.js 启动失败 | AI 发现有 tsconfig.json，先编译再运行 |
| 项目自带了 .dockerignore | 忽略 | AI 读取并尊重用户的 .dockerignore |
| 项目有多个 package.json（monorepo） | 随机选一个 | AI 理解项目结构，正确处理 |
| Express 项目需要路径前缀 | 未注入 APP_PREFIX | AI 自动注入 ENV APP_PREFIX + 建议代码修改 |

**AI 生成的核心原则：** 不是从模板列表中选择一个"最接近的"，而是根据项目分析结果，逐层决策基础镜像、构建步骤、依赖策略、端口、启动命令和路径前缀，组装出最适合该项目的 Dockerfile。
