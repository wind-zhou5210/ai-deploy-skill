# 完整配置说明

本文档详细说明 Publish Skill 的配置体系，包括三层配置合并机制、所有配置字段说明及各类配置块详解。

---

## 1. 三层配置合并机制

Publish Skill 采用三层配置合并策略，优先级从低到高依次覆盖：

```
defaults.json（Skill 包内置默认配置）
        ↓ 覆盖
~/.publish/config.json（用户配置，首次向导生成）
        ↓ 覆盖
.publish.json（项目配置，可选，放在项目根目录）
```

### 合并规则

- 后者覆盖前者同名字段（浅层覆盖，非深度递归合并）
- 项目配置 `.publish.json` 为可选项，不存在时使用用户配置
- 用户配置 `~/.publish/config.json` 由首次配置向导自动生成
- 默认配置 `config/defaults.json` 随 Skill 包分发，不应手动修改

### 配置示例

**项目级覆盖示例**（`.publish.json`）：

```json
{
  "deploy": {
    "resource_limits": {
      "memory": "1g",
      "cpus": "2.0"
    }
  },
  "registry": {
    "type": "private",
    "prefix": "harbor.example.com/library",
    "login_required": true
  }
}
```

> 此配置将覆盖用户配置中的 `deploy.resource_limits` 和 `registry` 字段，其余字段保持用户配置不变。

---

## 2. config/defaults.json 所有字段说明

以下是 `config/defaults.json` 的完整内容及字段说明：

```json
{
  "server": {
    "host": "",
    "port": 22,
    "user": "deploy",
    "ssh_key_path": "~/.ssh/publish_deploy_key",
    "known_hosts_path": "~/.publish/known_hosts",
    "strict_host_check": true
  },
  "deploy": {
    "deploy_dir": "/home/deploy/apps",
    "resource_limits": {
      "memory": "512m",
      "memory_swap": "512m",
      "cpus": "1.0"
    },
    "log_limits": {
      "max_size": "10m",
      "max_file": 3
    }
  },
  "registry": {
    "type": "dockerhub",
    "prefix": "",
    "login_required": false
  },
  "images": {
    "nginx": {
      "image": "nginx:alpine",
      "config_paths": ["/etc/nginx/nginx.conf"]
    },
    "node": {
      "image": "node:18-alpine",
      "slim_variant": "node:18-slim"
    },
    "python": {
      "image": "python:3.11-slim"
    },
    "postgres": {
      "image": "postgres:16-alpine"
    },
    "mysql": {
      "image": "mysql:8.0"
    }
  },
  "nginx": {
    "enabled": true,
    "port": 8080,
    "container_name": "publish-gateway",
    "config_dir": "/home/deploy/nginx/conf.d",
    "apps_conf": "publish_apps.conf",
    "container_config_path": "/etc/nginx/conf.d"
  },
  "network": {
    "name": "publish-net"
  },
  "deploy_strategy": "docker-nginx"
}
```

---

## 3. 各配置块详解

### 3.1 server 块 — 服务器连接配置

| 字段 | 类型 | 默认值 | 说明 |
|------|------|--------|------|
| `host` | string | `""` | 服务器 IP 地址（首次向导填写） |
| `port` | number | `22` | SSH 端口 |
| `user` | string | `"deploy"` | SSH 登录用户名（由 setup_server.sh 创建） |
| `ssh_key_path` | string | `"~/.ssh/publish_deploy_key"` | SSH 私钥完整路径 |
| `known_hosts_path` | string | `"~/.publish/known_hosts"` | known_hosts 文件路径（主机公钥验证） |
| `strict_host_check` | boolean | `true` | 是否严格校验主机密钥（防止中间人攻击） |

**配置示例：**

```json
{
  "server": {
    "host": "10.0.0.1",
    "port": 22,
    "user": "deploy",
    "ssh_key_path": "~/.ssh/publish_deploy_key",
    "known_hosts_path": "~/.publish/known_hosts",
    "strict_host_check": true
  }
}
```

> **安全提示**：`strict_host_check` 设为 `true` 时，SSH 连接会校验服务器主机公钥。首次连接前需通过 `ssh-keyscan` 获取服务器公钥并写入 `known_hosts` 文件。

---

### 3.2 deploy 块 — 部署配置

| 字段 | 类型 | 默认值 | 说明 |
|------|------|--------|------|
| `deploy_dir` | string | `"/home/deploy/apps"` | 服务器上应用部署目录 |
| `resource_limits.memory` | string | `"512m"` | 容器内存限制 |
| `resource_limits.memory_swap` | string | `"512m"` | 容器 swap 限制（等于 memory 则禁用 swap） |
| `resource_limits.cpus` | string | `"1.0"` | 容器 CPU 限制（核心数） |
| `log_limits.max_size` | string | `"10m"` | 单个日志文件最大大小 |
| `log_limits.max_file` | number | `3` | 最多保留日志文件数量 |

**资源限制配置示例：**

```json
{
  "deploy": {
    "deploy_dir": "/home/deploy/apps",
    "resource_limits": {
      "memory": "1g",
      "memory_swap": "1g",
      "cpus": "2.0"
    },
    "log_limits": {
      "max_size": "50m",
      "max_file": 5
    }
  }
}
```

> 容器启动命令中会自动应用这些限制：`--memory=512m --memory-swap=512m --cpus=1.0 --log-opt max-size=10m --log-opt max-file=3`

---

### 3.3 registry 块 — 镜像仓库配置

| 字段 | 类型 | 默认值 | 说明 |
|------|------|--------|------|
| `type` | string | `"dockerhub"` | 仓库类型：`dockerhub`（Docker Hub）或 `private`（私有仓库） |
| `prefix` | string | `""` | 镜像前缀（空则用 Docker Hub；私有仓库如 `harbor.example.com/library`） |
| `login_required` | boolean | `false` | 是否需要登录认证 |

**Docker Hub 默认配置：**

```json
{
  "registry": {
    "type": "dockerhub",
    "prefix": "",
    "login_required": false
  }
}
```

**私有 Harbor 仓库配置：**

```json
{
  "registry": {
    "type": "private",
    "prefix": "harbor.example.com/library",
    "login_required": true
  }
}
```

> 设置 `prefix` 后，所有镜像引用自动加前缀。例如 `nginx:alpine` 变为 `harbor.example.com/library/nginx:alpine`。详见 [custom-images.md](custom-images.md)。

---

### 3.4 images 块 — 基础镜像配置

| 字段 | 类型 | 默认值 | 说明 |
|------|------|--------|------|
| `images.nginx.image` | string | `"nginx:alpine"` | Nginx 基础镜像 |
| `images.nginx.config_paths` | array | `["/etc/nginx/nginx.conf"]` | Nginx 配置文件路径（用于 Dockerfile COPY） |
| `images.node.image` | string | `"node:18-alpine"` | Node.js 基础镜像 |
| `images.node.slim_variant` | string | `"node:18-slim"` | Node.js slim 变体（用于原生模块编译） |
| `images.python.image` | string | `"python:3.11-slim"` | Python 基础镜像 |
| `images.postgres.image` | string | `"postgres:16-alpine"` | PostgreSQL 镜像（用于 docker compose） |
| `images.mysql.image` | string | `"mysql:8.0"` | MySQL 镜像（用于 docker compose） |

**自定义镜像配置示例：**

```json
{
  "images": {
    "nginx": {
      "image": "nginx:1.25-alpine",
      "config_paths": ["/etc/nginx/nginx.conf", "/usr/local/nginx/conf/nginx.conf"]
    },
    "node": {
      "image": "node:20-alpine",
      "slim_variant": "node:20-slim"
    },
    "python": {
      "image": "python:3.12-slim"
    }
  }
}
```

> **Nginx 非标准镜像**：如果使用非标准 Nginx 镜像（如自编译的 nginx），需在 `config_paths` 中同时配置标准路径和非标准路径。详见 [custom-images.md](custom-images.md) 中的「Nginx 非标准镜像路径适配」章节。

---

### 3.5 nginx 块 — 网关配置

| 字段 | 类型 | 默认值 | 说明 |
|------|------|--------|------|
| `nginx.enabled` | boolean | `true` | 是否启用 Nginx 网关 |
| `nginx.port` | number | `8080` | Nginx 网关监听端口 |
| `nginx.container_name` | string | `"publish-gateway"` | Nginx 网关容器名称 |
| `nginx.config_dir` | string | `"/home/deploy/nginx/conf.d"` | 宿主机 Nginx 配置目录 |
| `nginx.apps_conf` | string | `"publish_apps.conf"` | 应用路由配置文件名 |
| `nginx.container_config_path` | string | `"/etc/nginx/conf.d"` | 容器内配置目录路径 |

**配置示例：**

```json
{
  "nginx": {
    "enabled": true,
    "port": 8080,
    "container_name": "publish-gateway",
    "config_dir": "/home/deploy/nginx/conf.d",
    "apps_conf": "publish_apps.conf",
    "container_config_path": "/usr/local/nginx/conf.d"
  }
}
```

> **非标准镜像**：如果使用非标准 Nginx 镜像，`container_config_path` 应改为 `/usr/local/nginx/conf.d`。

---

### 3.6 network 块 — Docker 网络配置

| 字段 | 类型 | 默认值 | 说明 |
|------|------|--------|------|
| `network.name` | string | `"publish-net"` | 自定义 Docker 网络名称 |

```json
{
  "network": {
    "name": "publish-net"
  }
}
```

> 容器通过该自定义网络以容器名 DNS 解析通信，无需端口映射。

---

### 3.7 deploy_strategy 字段 — 部署策略

| 字段 | 类型 | 默认值 | 说明 |
|------|------|--------|------|
| `deploy_strategy` | string | `"docker-nginx"` | 部署策略标识 |

**可选值：**

| 值 | 说明 |
|----|------|
| `docker-nginx` | Docker 容器 + Nginx 网关模式（默认，当前支持） |
| `pm2` | PM2 进程管理器模式（通过插件扩展，未来支持） |
| `k8s` | Kubernetes 部署模式（通过插件扩展，未来支持） |

> 默认使用 `docker-nginx` 策略。其他策略需安装对应的 Deploy Strategy 插件（见 [plugin-development.md](plugin-development.md)）。

---

## 4. 自定义镜像仓库配置示例

### 4.1 Docker Hub（默认）

```json
{
  "registry": {
    "type": "dockerhub",
    "prefix": "",
    "login_required": false
  },
  "images": {
    "nginx": { "image": "nginx:alpine", "config_paths": ["/etc/nginx/nginx.conf"] },
    "node": { "image": "node:18-alpine", "slim_variant": "node:18-slim" },
    "python": { "image": "python:3.11-slim" }
  }
}
```

### 4.2 私有 Harbor 仓库

```json
{
  "registry": {
    "type": "private",
    "prefix": "harbor.example.com/library",
    "login_required": true
  },
  "images": {
    "nginx": { "image": "nginx:alpine", "config_paths": ["/etc/nginx/nginx.conf"] },
    "node": { "image": "node:18-alpine", "slim_variant": "node:18-slim" },
    "python": { "image": "python:3.11-slim" }
  }
}
```

> 镜像引用自动变为 `harbor.example.com/library/nginx:alpine` 等。如需登录，在服务器上执行 `docker login harbor.example.com`。

### 4.3 阿里云 ACR

```json
{
  "registry": {
    "type": "private",
    "prefix": "registry.cn-hangzhou.aliyuncs.com/your-namespace",
    "login_required": true
  },
  "images": {
    "nginx": { "image": "nginx:alpine", "config_paths": ["/etc/nginx/nginx.conf"] },
    "node": { "image": "node:18-alpine", "slim_variant": "node:18-slim" },
    "python": { "image": "python:3.11-slim" }
  }
}
```

> 更多镜像仓库配置示例见 [custom-images.md](custom-images.md)。

---

## 5. 资源限制配置

### 5.1 默认资源限制

| 资源 | 默认值 | 对应 Docker 参数 |
|------|--------|-----------------|
| 内存 | `512m` | `--memory=512m` |
| Swap | `512m` | `--memory-swap=512m`（等于内存 = 禁用 swap） |
| CPU | `1.0` | `--cpus=1.0` |
| 日志大小 | `10m` | `--log-opt max-size=10m` |
| 日志文件数 | `3` | `--log-opt max-file=3` |
| 进程数 | `100` | `--pids-limit=100`（固定，不可配置） |

### 5.2 自定义资源限制

在 `~/.publish/config.json` 或项目 `.publish.json` 中覆盖：

```json
{
  "deploy": {
    "resource_limits": {
      "memory": "1g",
      "memory_swap": "2g",
      "cpus": "2.0"
    },
    "log_limits": {
      "max_size": "50m",
      "max_file": 5
    }
  }
}
```

### 5.3 安全限制（固定值）

以下安全参数在容器启动时固定启用，不可通过配置文件修改：

| 安全参数 | 值 | 说明 |
|---------|-----|------|
| `--pids-limit` | `100` | 限制容器内最大进程数 |
| `--security-opt` | `no-new-privileges` | 禁止提权 |
| `--cap-drop` | `ALL` | 移除所有 Linux capabilities |

> 如应用需要特定 capability（如绑定 1024 以下端口），AI 会在部署时按需添加 `--cap-add NET_BIND_SERVICE`。
