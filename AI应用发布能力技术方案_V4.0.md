# AI 应用发布能力技术方案 V4.0

**Nginx 统一入口 + 路径转发方案**

**Version：V4.0 | Status：Design | Date：2026-07-01**

基于 V3.0 的 AI 智能部署方案，增加 Nginx 反向代理层解决公司网络端口限制问题

---

## 1. 方案概述

### 1.1 版本演进

| 版本 | 核心思路 | 解决的问题 | 新引入的问题 |
|------|---------|-----------|------------|
| V1.0 | Skill + SSH/SCP 直连 | 初步思路 | 缺乏 AI 智能参与 |
| V2.0 | 服务端 5 模块全量方案 | 模块化设计 | Skill 退化为 HTTP 客户端 |
| V3.0 | AI Skill + SSH 直连 | AI 价值最大化、零配置 | 端口被公司代理拦截 |
| **V4.0** | **V3.0 + Nginx 统一入口** | **端口访问限制** | **路径前缀冲突** |

### 1.2 问题背景

V3.0 方案中，每个应用分配 31001-39999 范围内的独立端口。但在公司网络环境下：

- `Test-NetConnection` TCP 层测试通过（端口开放）
- 浏览器访问被公司 HTTP 代理拦截（非标准端口）

**根因**：公司网络代理只放行标准端口（80/443/8000），非标准端口的 HTTP 请求被拦截。

### 1.3 解决思路

统一使用 8000 端口作为所有应用的入口，通过 Nginx 按路径前缀分发到内部容器端口：

```
浏览器 → http://10.74.194.174:8000/app/app-001/ → Nginx → 127.0.0.1:31001 → Docker 容器
```

### 1.4 为什么选择 8000 端口

| 端口 | 公司代理是否放行 | 是否被占用 | 说明 |
|------|----------------|-----------|------|
| 80 | 放行 | Nginx 已占用 | 已用于其他服务，不宜冲突 |
| 443 | 放行 | Nginx 已占用 | HTTPS，需要证书 |
| **8000** | **放行** | **可用** | **标准替代 HTTP 端口，代理默认放行** |
| 31001-39999 | 拦截 | — | 被公司代理拦截 |

### 1.5 与 V3.0 的核心差异

| 维度 | V3.0 | V4.0 |
|------|------|------|
| 访问方式 | 端口模式 `host:31001` | **路径模式 `host:8000/app/app-001/`** |
| 容器端口 | 对外暴露 | **绑定 127.0.0.1，仅 Nginx 访问** |
| Nginx | 无 | **统一入口 + 路径转发** |
| 路径处理 | 无需 | **需注入路径前缀（basePath/APP_PREFIX）** |
| apps.json | port 即标识 | **path 即标识** |
| Code Fixer | 端口/API修复 | **增加路径前缀修复** |

---

## 2. 技术架构

### 2.1 架构总览

```
用户浏览器
    │
    │ http://10.74.194.174:8000/app/app-001/
    ▼
┌──────────────────────────────────────────────┐
│              Nginx (8000端口)                 │
│                                              │
│  location /app/app-001/ → 127.0.0.1:31001   │
│  location /app/app-002/ → 127.0.0.1:31002   │
│  location /app/app-003/ → 127.0.0.1:31003   │
│                                              │
│  - 剥离路径前缀（proxy_pass 结尾 /）         │
│  - 传递真实 IP（X-Real-IP）                  │
│  - WebSocket 支持                            │
└──────────────────────────────────────────────┘
    │           │           │
    ▼           ▼           ▼
  31001       31002       31003
  (127.0.0.1) (127.0.0.1) (127.0.0.1)
    │           │           │
    ▼           ▼           ▼
  Docker      Docker      Docker
  容器A       容器B       容器C
```

### 2.2 两层路径处理机制

路径前缀冲突发生在两个层面，各由不同组件处理：

**第一层：Nginx 转发层（自动剥离前缀）**

```nginx
location /app/app-001/ {
    proxy_pass http://127.0.0.1:31001/;
    #                                              ↑ 结尾的 /
    # 浏览器请求: /app/app-001/style.css
    # Nginx 转发: /style.css（前缀被剥离）
    # 应用收到: /style.css（与根路径运行一致）
}
```

**第二层：应用 HTML/JS 资源引用（需 Skill 修复）**

即使 Nginx 剥离了前缀，应用返回的 HTML 中绝对路径资源引用仍会断裂：

```html
<!-- 应用返回的 HTML -->
<img src="/logo.png" />
<!-- 浏览器按原始 URL 请求: http://host:8000/logo.png -->
<!-- 但正确路径: http://host:8000/app/app-001/logo.png -->
<!-- → 404 -->
```

因此需要 Skill 在部署前修复应用中的绝对路径引用，或注入路径前缀配置。

### 2.3 容器端口绑定策略

V4.0 中容器端口仅绑定到 127.0.0.1，外部不可直接访问：

```bash
# V3.0（对外暴露）
docker run -p 31001:3000 ...

# V4.0（仅本地访问）
docker run -p 127.0.0.1:31001:3000 ...
```

---

## 3. Nginx 配置策略

### 3.1 配置文件结构

```
/etc/nginx/
├── nginx.conf                    # Nginx 主配置（已有）
├── conf.d/
│   ├── publish_apps.conf         # 应用路由配置（Skill 管理）
│   └── ...（其他已有配置）
```

### 3.2 publish_apps.conf 模板

```nginx
# ============================================
# AI 应用发布能力 - 应用路由配置
# 此文件由 publish Skill 自动管理，请勿手动修改
# ============================================

# 每个部署的应用追加一个 location 块
# 格式: /app/{app_id}/ → 127.0.0.1:{port}

# --- app-001: my-report-app (Node.js Express) ---
location /app/app-001/ {
    proxy_pass http://127.0.0.1:31001/;
    proxy_set_header Host $host;
    proxy_set_header X-Real-IP $remote_addr;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
    
    # WebSocket 支持
    proxy_http_version 1.1;
    proxy_set_header Upgrade $http_upgrade;
    proxy_set_header Connection "upgrade";
    
    # 超时设置
    proxy_connect_timeout 60s;
    proxy_send_timeout 60s;
    proxy_read_timeout 60s;
}

# --- app-002: next-dashboard (Next.js 全栈) ---
location /app/app-002/ {
    proxy_pass http://127.0.0.1:31002/;
    proxy_set_header Host $host;
    proxy_set_header X-Real-IP $remote_addr;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
    proxy_http_version 1.1;
    proxy_set_header Upgrade $http_upgrade;
    proxy_set_header Connection "upgrade";
    proxy_connect_timeout 60s;
    proxy_send_timeout 60s;
    proxy_read_timeout 60s;
}
```

### 3.3 Nginx 主配置（8000 端口监听）

在已有的 Nginx 配置中增加 8000 端口的 server 块：

```nginx
# /etc/nginx/conf.d/publish_8000.conf
server {
    listen 8000;
    server_name _;
    
    # 安全头
    add_header X-Content-Type-Options nosniff;
    
    # 应用路由配置（由 Skill 自动管理）
    include /etc/nginx/conf.d/publish_apps.conf;
    
    # 根路径返回应用列表页
    location / {
        return 200 'Publish Skill - Application Gateway\n';
        add_header Content-Type text/plain;
    }
    
    # 健康检查
    location /health {
        return 200 'ok';
    }
}
```

### 3.4 路由规则

| 请求路径 | Nginx 行为 | 转发目标 |
|---------|-----------|---------|
| `/app/app-001/` | 剥离前缀，转发 `/` | `127.0.0.1:31001/` |
| `/app/app-001/api/users` | 剥离前缀，转发 `/api/users` | `127.0.0.1:31001/api/users` |
| `/app/app-001/style.css` | 剥离前缀，转发 `/style.css` | `127.0.0.1:31001/style.css` |
| `/health` | 返回 200 | 不转发 |
| `/` | 返回网关信息 | 不转发 |

### 3.5 Nginx 配置管理命令

Skill 通过 SSH 管理 Nginx 配置：

```bash
# SSH 命令前缀
SSH_CMD="ssh -i ~/.ssh/publish_deploy_key -o UserKnownHostsFile=~/.publish/known_hosts deploy@10.74.194.174"

# 追加应用路由
$SSH_CMD "cat >> /etc/nginx/conf.d/publish_apps.conf << 'NGINX_EOF'
location /app/{app_id}/ {
    proxy_pass http://127.0.0.1:{port}/;
    proxy_set_header Host \$host;
    proxy_set_header X-Real-IP \$remote_addr;
    proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
    proxy_http_version 1.1;
    proxy_set_header Upgrade \$http_upgrade;
    proxy_set_header Connection \"upgrade\";
}
NGINX_EOF
nginx -t && nginx -s reload"

# 删除应用路由（删除对应的 location 块）
$SSH_CMD "sed -i '/location \/app\/{app_id}\//,/}/d' /etc/nginx/conf.d/publish_apps.conf && nginx -t && nginx -s reload"

# 验证配置语法
$SSH_CMD "nginx -t"
```

---

## 4. 应用路由冲突处理

### 4.1 冲突类型与解决策略矩阵

| 应用类型 | 冲突点 | 解决策略 | Skill 修改方式 | 风险等级 |
|---------|--------|---------|---------------|---------|
| 纯静态站点 | HTML/CSS 绝对路径 | 相对路径修复 | 自动（已实现） | 低 |
| Node.js API | 无 HTML 页面 | Nginx 自动剥离 | 无需修改 | 无 |
| Next.js | 路由/资源引用 | basePath 注入 | 自动注入 next.config.js | 低 |
| Nuxt.js | 路由/资源引用 | router base 注入 | 自动注入 nuxt.config.js | 低 |
| React+Vite | 资源引用 | base 注入 | 自动注入 vite.config.js | 低 |
| 前后端分离 | API 调用路径 | API_BASE 前缀 | 自动修复（已实现部分） | 中 |
| Express+静态 | 路由挂载 | APP_PREFIX 注入 | 自动注入代码 | 中 |
| WebSocket | 连接路径 | Nginx 代理支持 | 无需修改 | 无 |

### 4.2 纯静态站点修复策略

**检测**：扫描 .html/.css 文件中的绝对路径引用

**修复**：

```html
<!-- 修复前 -->
<link href="/style.css" />
<img src="/images/logo.png" />
<script src="/js/app.js"></script>

<!-- 修复后 -->
<link href="./style.css" />
<img src="./images/logo.png" />
<script src="./js/app.js"></script>
```

```css
/* CSS 文件修复 */
/* 修复前 */
background: url(/images/bg.jpg);
/* 修复后 */
background: url(../images/bg.jpg);
```

**验证**：修复后检查无以 `/` 开头的资源引用（排除 CDN 和协议绝对路径）。

### 4.3 Next.js 修复策略

**检测**：存在 `next.config.js` 或 `next.config.mjs`

**修复**：注入 basePath 配置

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

### 4.4 Nuxt.js 修复策略

```javascript
// nuxt.config.js（Skill 自动注入）
export default {
  router: {
    base: '/app/app-001/'
  }
}
```

### 4.5 React + Vite 修复策略

```javascript
// vite.config.js（Skill 自动注入）
import { defineConfig } from 'vite'

export default defineConfig({
  base: '/app/app-001/',  // 所有静态资源自动加前缀
})
```

### 4.6 前后端分离 API 调用修复

```javascript
// 修复前
const API_BASE = 'http://localhost:3001'
fetch('/api/users')
axios.defaults.baseURL = 'http://localhost:3001'

// 修复后
const API_BASE = '/app/app-001'  // 同源 + 路径前缀
fetch(`${API_BASE}/api/users`)
axios.defaults.baseURL = '/app/app-001'
```

### 4.7 Express 应用路由修复

```javascript
// Skill 自动注入 APP_PREFIX 环境变量到容器
// docker run -e APP_PREFIX=/app/app-001 ...

// 应用代码修改（Skill 自动注入）
const APP_PREFIX = process.env.APP_PREFIX || ''
app.use(APP_PREFIX, express.static('public'))
app.use(APP_PREFIX, router)
```

### 4.8 风险分级（路径修复）

| 修复项 | 风险等级 | 处理方式 |
|--------|---------|---------|
| HTML 绝对路径 → 相对路径 | 低 | 自动执行 |
| CSS 绝对路径 → 相对路径 | 低 | 自动执行 |
| Next.js basePath 注入 | 低 | 自动执行 |
| Nuxt.js router base 注入 | 低 | 自动执行 |
| Vite base 注入 | 低 | 自动执行 |
| API 调用路径修复 | 中 | 暂停确认 |
| Express APP_PREFIX 注入 | 中 | 暂停确认 |
| 已有 Dockerfile 的路径处理 | 中 | 暂停确认 |

---

## 5. Skill 修改需求

### 5.1 模块修改总览

| 模块 | V3.0 | V4.0 新增 |
|------|------|----------|
| Project Analyzer | 识别项目类型 | 增加路径修复策略判断 |
| Code Fixer | 端口/API/HTML修复 | **增加路径前缀注入能力** |
| Dockerfile Generator | 生成 Dockerfile | **注入 APP_PREFIX 环境变量** |
| Deploy Executor | docker run -p port | **docker run -p 127.0.0.1:port + Nginx 配置** |
| App Manager | 端口管理 | **增加 Nginx 路由管理** |
| Result Reporter | 返回端口URL | **返回路径URL** |
| config/server.json | port_range | **增加 nginx_port + nginx_conf_dir** |
| apps.json | port 字段 | **增加 path 字段** |

### 5.2 Code Fixer 新增能力

```
路径前缀修复流程：

1. 计算 app_path = /app/{app_id}/

2. 根据 app_type 选择修复策略：
   ├─ static → 修复 HTML/CSS 绝对路径
   ├─ nextjs → 注入 next.config.js basePath
   ├─ nuxt → 注入 nuxt.config.js router.base
   ├─ vite/react → 注入 vite.config.js base
   ├─ express → 注入 APP_PREFIX 使用代码
   └─ fullstack-separated → 前端注入 base + 后端 API 修复

3. 低风险自动执行，中风险暂停确认

4. 修复后验证：扫描代码中是否还有未处理的绝对路径
```

### 5.3 Deploy Executor 新增步骤

```
V4.0 部署流程：

步骤 1-4：不变（分析 → 修复（含路径注入）→ 生成 Dockerfile → 上传构建）

步骤 5：端口分配与启动
  ├─ 分配内部端口 31001
  ├─ docker run -p 127.0.0.1:31001:3000 ...  ← 绑定 127.0.0.1
  └─ 记录 app_id → 端口映射

步骤 6（新增）：Nginx 路由配置
  ├─ 追加 location 块到 publish_apps.conf
  ├─ nginx -t（验证语法）
  ├─ nginx -s reload（重载配置）
  └─ 验证：curl http://localhost:8000/app/{app_id}/

步骤 7：健康检查
  ├─ 通过 Nginx 路径检查：curl http://localhost:8000/app/{app_id}/
  └─ 返回访问地址：http://10.74.194.174:8000/app/{app_id}/
```

### 5.4 App Manager 更新

| 操作 | V3.0 命令 | V4.0 命令 |
|------|----------|----------|
| 停止 | docker stop | docker stop + 删除 Nginx location |
| 删除 | docker stop && docker rm | docker stop && docker rm + 删除 Nginx location |
| 列表 | docker ps | docker ps + Nginx 路由列表 |
| URL | host:port | host:8000/app/app-id/ |

### 5.5 config/server.json 更新

```json
{
  "host": "10.74.194.174",
  "port": 22,
  "user": "deploy",
  "ssh_key_name": "publish_deploy_key",
  "deploy_dir": "/home/deploy/apps",
  "port_range_start": 31001,
  "port_range_end": 39999,
  "registry": "repo-test.thfund.work/thfund/harbor/release/basictech",
  "nginx_port": 8000,
  "nginx_conf_dir": "/etc/nginx/conf.d",
  "nginx_apps_conf": "publish_apps.conf"
}
```

### 5.6 apps.json 数据结构更新

```json
{
  "apps": [
    {
      "app_id": "app-001",
      "name": "my-report-app",
      "port": 31001,
      "path": "/app/app-001/",
      "url": "http://10.74.194.174:8000/app/app-001/",
      "version": "v1",
      "deployed_at": "2026-06-30T22:15:30Z",
      "app_type": "nodejs",
      "container_name": "app-001",
      "deploy_mode": "single"
    }
  ]
}
```

---

## 6. 实施路径

### 6.1 从 V3.0 迁移到 V4.0 的步骤

#### 第一阶段：服务器 Nginx 配置（立即）

**步骤 1：确认 Nginx 已安装**

```bash
# 在服务器上执行
nginx -v
# 已确认 Nginx 正在运行（监听 443 端口）
```

**步骤 2：配置 8000 端口监听**

```bash
# 创建 publish_8000.conf
sudo tee /etc/nginx/conf.d/publish_8000.conf << 'EOF'
server {
    listen 8000;
    server_name _;
    
    add_header X-Content-Type-Options nosniff;
    
    include /etc/nginx/conf.d/publish_apps.conf;
    
    location / {
        return 200 'Publish Skill - Application Gateway\n';
        add_header Content-Type text/plain;
    }
    
    location /health {
        return 200 'ok';
    }
}
EOF

# 创建空的 publish_apps.conf
sudo touch /etc/nginx/conf.d/publish_apps.conf

# 验证并重载
sudo nginx -t && sudo nginx -s reload
```

**步骤 3：配置 deploy 用户 Nginx 管理权限**

```bash
# deploy 需要有权限修改 publish_apps.conf 和执行 nginx reload
# 方案：创建专用脚本，deploy 通过 sudo 执行

sudo tee /usr/local/bin/publish_nginx_reload.sh << 'EOF'
#!/bin/bash
nginx -t && nginx -s reload
EOF
sudo chmod 755 /usr/local/bin/publish_nginx_reload.sh

# 配置 sudoers：deploy 可免密执行 nginx reload
echo "deploy ALL=(root) NOPASSWD: /usr/local/bin/publish_nginx_reload.sh" | sudo tee /etc/sudoers.d/publish-deploy
sudo chmod 440 /etc/sudoers.d/publish-deploy

# publish_apps.conf 所有者改为 deploy
sudo chown deploy:deploy /etc/nginx/conf.d/publish_apps.conf
```

**步骤 4：验证**

```bash
# 浏览器访问测试
curl http://10.74.194.174:8000/health
# 应返回 "ok"

curl http://10.74.194.174:8000/
# 应返回 "Publish Skill - Application Gateway"
```

#### 第二阶段：更新 Skill 配置和文档（1-2 天）

**步骤 5：更新 config/server.json**

增加 `nginx_port`、`nginx_conf_dir`、`nginx_apps_conf` 字段。

**步骤 6：更新 SKILL.md**

- 部署流程增加 Nginx 配置步骤
- 访问地址改为 8000 端口路径模式
- 容器端口绑定 127.0.0.1

**步骤 7：更新 fixers.md**

新增路径前缀修复章节（HTML/CSS/框架配置注入）。

**步骤 8：更新 deploy.md**

增加 Nginx 配置管理命令（追加/删除 location、reload）。

**步骤 9：更新 dockerfiles.md**

Dockerfile 中注入 `APP_PREFIX` 环境变量。

#### 第三阶段：验证测试（1 天）

**步骤 10：部署测试应用**

| 测试应用 | 验证点 |
|---------|--------|
| Express API 服务 | API 通过 Nginx 路径访问正常 |
| 纯 HTML 静态站点 | 页面资源加载正常（相对路径） |
| Next.js 应用 | basePath 生效，页面和 API 正常 |

#### 第四阶段：存量应用迁移（如有）

**步骤 11：已部署应用迁移**

```bash
# 对每个已部署的 V3.0 应用：
1. 停止容器（docker stop）
2. 重新以 127.0.0.1 绑定启动（docker run -p 127.0.0.1:port:inner）
3. 追加 Nginx location 配置
4. nginx -s reload
5. 更新 apps.json（增加 path 和 url 字段）
6. 验证新 URL 可访问
```

### 6.2 实施时间线

| 阶段 | 时间 | 交付物 |
|------|------|--------|
| 第一阶段：服务器配置 | 半天 | Nginx 8000 端口就绪 |
| 第二阶段：Skill 更新 | 1-2 天 | Skill 配置和文档更新 |
| 第三阶段：验证测试 | 1 天 | 3 种应用类型验证通过 |
| 第四阶段：存量迁移 | 按需 | 已有应用迁移到路径模式 |

---

## 7. 测试验证

### 7.1 Nginx 基础验证

```bash
# 1. Nginx 配置语法验证
ssh deploy@server "nginx -t"
# 预期：syntax is ok / test is successful

# 2. 8000 端口监听验证
ssh deploy@server "ss -tlnp | grep 8000"
# 预期：nginx LISTEN on 0.0.0.0:8000

# 3. 健康检查端点
curl http://10.74.194.174:8000/health
# 预期：ok

# 4. 根路径
curl http://10.74.194.174:8000/
# 预期：Publish Skill - Application Gateway
```

### 7.2 应用部署验证

```bash
# 1. 部署后检查 Nginx 路由是否添加
ssh deploy@server "cat /etc/nginx/conf.d/publish_apps.conf"
# 预期：包含 app-001 的 location 块

# 2. 通过 Nginx 访问应用
curl -I http://10.74.194.174:8000/app/app-001/
# 预期：HTTP 200

# 3. 直接访问容器端口（应该不可访问）
curl http://10.74.194.174:31001/
# 预期：Connection refused（仅 127.0.0.1 可访问）

# 4. 浏览器访问
# 打开 http://10.74.194.174:8000/app/app-001/
# 预期：应用页面正常显示
```

### 7.3 各应用类型验证清单

| 应用类型 | 验证项 | 预期结果 |
|---------|--------|---------|
| 静态站点 | HTML 页面加载 | 正常显示 |
| 静态站点 | CSS 样式 | 样式正确（相对路径） |
| 静态站点 | 图片资源 | 图片正常显示 |
| Express API | GET 请求 | 200 OK |
| Express API | POST 请求 | 正常处理 |
| Next.js | 页面加载 | 正常显示 |
| Next.js | 客户端导航 | 路由正确 |
| Next.js | API 路由 | /api 正常响应 |
| WebSocket | WS 连接 | 连接建立成功 |

### 7.4 Nginx 路由管理验证

```bash
# 删除应用后检查 Nginx 路由是否移除
ssh deploy@server "cat /etc/nginx/conf.d/publish_apps.conf"
# 预期：app-001 的 location 块已删除

# 删除后访问原 URL
curl http://10.74.194.174:8000/app/app-001/
# 预期：404 Not Found
```

---

## 8. 回滚方案

### 8.1 回滚到 V3.0（端口模式）

如果 V4.0 出现严重问题，可回滚到 V3.0 端口模式：

```bash
# 步骤 1：移除 Nginx 8000 端口配置
sudo rm /etc/nginx/conf.d/publish_8000.conf
sudo rm /etc/nginx/conf.d/publish_apps.conf
sudo nginx -s reload

# 步骤 2：重新暴露容器端口（去掉 127.0.0.1 绑定）
# 对每个已部署应用：
docker stop {app_id}
docker run -d --name {app_id} -p {port}:{inner_port} ... {app_id}:latest

# 步骤 3：恢复 Skill 为 V3.0 版本
# （Skill 包本身就是 Markdown 文件，恢复旧版即可）
```

### 8.2 单应用回滚

如果只是某个应用的路径转发有问题：

```bash
# 移除该应用的 Nginx location
sed -i '/location \/app\/{app_id}\//,/}/d' /etc/nginx/conf.d/publish_apps.conf
nginx -s reload

# 该应用恢复为端口模式直接访问
docker stop {app_id}
docker run -d --name {app_id} -p {port}:{inner_port} ... {app_id}:latest
# 通过 http://host:31001 直接访问
```

### 8.3 Nginx 配置回滚

Nginx 配置修改前自动备份：

```bash
# Skill 每次修改 publish_apps.conf 前备份
cp /etc/nginx/conf.d/publish_apps.conf /etc/nginx/conf.d/publish_apps.conf.bak.$(date +%Y%m%d%H%M%S)

# 回滚
cp /etc/nginx/conf.d/publish_apps.conf.bak.* /etc/nginx/conf.d/publish_apps.conf
nginx -s reload
```

---

## 9. 服务器初始化补充

### 9.1 setup_server.sh 新增步骤

在现有 8 步基础上增加 Step 9：

```bash
# ========== Step 9: 配置 Nginx 反向代理 ==========

# 1. 创建 8000 端口 server 配置
tee /etc/nginx/conf.d/publish_8000.conf << 'EOF'
server {
    listen 8000;
    server_name _;
    include /etc/nginx/conf.d/publish_apps.conf;
    location / {
        return 200 'Publish Skill - Application Gateway\n';
        add_header Content-Type text/plain;
    }
    location /health {
        return 200 'ok';
    }
}
EOF

# 2. 创建空的应用路由配置文件
touch /etc/nginx/conf.d/publish_apps.conf

# 3. 配置 deploy 用户权限
# publish_apps.conf 所有者改为 deploy
chown deploy:deploy /etc/nginx/conf.d/publish_apps.conf

# 4. 创建 nginx reload 脚本
tee /usr/local/bin/publish_nginx_reload.sh << 'EOF'
#!/bin/bash
nginx -t && nginx -s reload
EOF
chmod 755 /usr/local/bin/publish_nginx_reload.sh

# 5. 配置 sudoers
echo "deploy ALL=(root) NOPASSWD: /usr/local/bin/publish_nginx_reload.sh" > /etc/sudoers.d/publish-deploy
chmod 440 /etc/sudoers.d/publish-deploy

# 6. 验证
nginx -t && nginx -s reload
```

### 9.2 deploy 用户的 Nginx 操作权限

deploy 用户无 sudo 权限，但需要：
1. 修改 `publish_apps.conf`（文件所有者为 deploy）
2. 执行 `nginx -s reload`（通过受限 sudo 脚本）

```bash
# deploy 修改配置（直接操作，因为文件所有者是 deploy）
echo "location ... { ... }" >> /etc/nginx/conf.d/publish_apps.conf

# deploy 执行 reload（通过受限 sudo）
sudo /usr/local/bin/publish_nginx_reload.sh
```

---

## 10. 附录

### 10.1 Nginx 完整配置示例

```nginx
# /etc/nginx/conf.d/publish_8000.conf
server {
    listen 8000;
    server_name _;
    
    add_header X-Content-Type-Options nosniff;
    
    include /etc/nginx/conf.d/publish_apps.conf;
    
    location / {
        return 200 'Publish Skill - Application Gateway\n';
        add_header Content-Type text/plain;
    }
    
    location /health {
        return 200 'ok';
    }
}

# /etc/nginx/conf.d/publish_apps.conf（Skill 自动管理）
# --- app-001: my-report-app ---
location /app/app-001/ {
    proxy_pass http://127.0.0.1:31001/;
    proxy_set_header Host $host;
    proxy_set_header X-Real-IP $remote_addr;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
    proxy_http_version 1.1;
    proxy_set_header Upgrade $http_upgrade;
    proxy_set_header Connection "upgrade";
    proxy_connect_timeout 60s;
    proxy_send_timeout 60s;
    proxy_read_timeout 60s;
}
```

### 10.2 完整部署流程（V4.0）

```
用户: "帮我部署这个应用"
    │
    ▼
[1] 项目分析 → Node.js Express，端口 3000
    │
    ▼
[2] 代码修复（智能判断）：
    ├─ 低风险自动：端口 3000 → process.env.PORT
    ├─ 中风险确认：API 地址修复
    └─ 中风险确认：注入 APP_PREFIX=/app/app-001
    │
    ▼
[3] Dockerfile 生成（含 APP_PREFIX 环境变量）
    │
    ▼
[4] 打包上传 + docker build
    │
    ▼
[5] 端口分配 + 启动容器（绑定 127.0.0.1）
    docker run -p 127.0.0.1:31001:3000 -e PORT=3000 -e APP_PREFIX=/app/app-001 ...
    │
    ▼
[6] Nginx 路由配置
    追加 location /app/app-001/ → 127.0.0.1:31001/
    nginx -s reload
    │
    ▼
[7] 健康检查
    curl http://localhost:8000/app/app-001/
    │
    ▼
[8] 返回结果
    ✅ 部署成功！
    访问地址：http://10.74.194.174:8000/app/app-001/
```

### 10.3 V3.0 → V4.0 对比总结

| 维度 | V3.0 端口模式 | V4.0 路径模式 |
|------|-------------|-------------|
| 访问地址 | `host:31001` | `host:8000/app/app-001/` |
| 端口暴露 | 对外暴露 | 仅 127.0.0.1 |
| 公司代理 | 被拦截 | 通过 |
| Nginx | 不需要 | 需要 |
| 路径修复 | 不需要 | 需要（Skill 自动处理） |
| 安全性 | 端口直接暴露 | 仅 Nginx 入口暴露 |
| 扩展性 | 端口数量有限 | 路径无限 |
| HTTPS | 不可用 | 可通过 Nginx 配置 |
| 复杂度 | 低 | 中（增加路径修复） |
