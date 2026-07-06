# 自定义镜像仓库配置

本文档说明如何配置 Publish Skill 使用不同的镜像仓库，包括 Docker Hub、私有 Harbor、阿里云 ACR，以及 Nginx 非标准镜像路径适配。

---

## 1. 镜像配置机制

Publish Skill 通过 `config/defaults.json`（或用户配置 `~/.publish/config.json`）中的两个字段控制镜像来源：

- **`registry`**：仓库类型、前缀、是否需要登录
- **`images`**：各类基础镜像的具体镜像名和配置路径

### 镜像引用拼接规则

```
最终镜像名 = {registry.prefix}/{images.*.image}
```

- `registry.prefix` 为空时，直接使用 `images.*.image`（Docker Hub）
- `registry.prefix` 非空时，自动拼接为 `{prefix}/{image}`

---

## 2. Docker Hub 默认配置

适用于能直接访问 Docker Hub 的环境。

```json
{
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
  }
}
```

**最终镜像引用：**
- `nginx:alpine`
- `node:18-alpine`
- `python:3.11-slim`
- `postgres:16-alpine`
- `mysql:8.0`

> 无需额外配置，开箱即用。

---

## 3. 私有 Harbor 仓库配置

适用于企业内网自建 Harbor 镜像仓库。

### 3.1 配置示例

```json
{
  "registry": {
    "type": "private",
    "prefix": "harbor.example.com/library",
    "login_required": true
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
    }
  }
}
```

**最终镜像引用：**
- `harbor.example.com/library/nginx:alpine`
- `harbor.example.com/library/node:18-alpine`
- `harbor.example.com/library/python:3.11-slim`

### 3.2 服务器端 Docker 登录

如果 `login_required` 为 `true`，需在服务器上预先执行 Docker 登录：

```bash
# 在服务器上以 deploy 用户执行
ssh deploy@<服务器IP> "docker login harbor.example.com -u <用户名> -p <密码>"
```

或使用配置文件方式：

```bash
# 将 docker config.json 放置到 deploy 用户目录
ssh deploy@<服务器IP> "mkdir -p ~/.docker && cat > ~/.docker/config.json << 'EOF'
{
  "auths": {
    "harbor.example.com": {
      "auth": "base64-encoded-credentials"
    }
  }
}
EOF"
```

### 3.3 自定义镜像名

如果 Harbor 中镜像名与 Docker Hub 不同（如带版本后缀），直接修改 `images` 字段：

```json
{
  "registry": {
    "type": "private",
    "prefix": "harbor.example.com/library",
    "login_required": true
  },
  "images": {
    "nginx": {
      "image": "nginx:1.25_v1.0.0",
      "config_paths": ["/etc/nginx/nginx.conf"]
    },
    "node": {
      "image": "node:18-alpine",
      "slim_variant": "node:18-slim"
    },
    "python": {
      "image": "python:3.11-slim"
    }
  }
}
```

**最终镜像引用：** `harbor.example.com/library/nginx:1.25_v1.0.0`

---

## 4. 阿里云 ACR 配

适用于使用阿里云容器镜像服务（ACR）的环境。

### 4.1 个人版 ACR

```json
{
  "registry": {
    "type": "private",
    "prefix": "registry.cn-hangzhou.aliyuncs.com/your-namespace",
    "login_required": true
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
    }
  }
}
```

**最终镜像引用：**
- `registry.cn-hangzhou.aliyuncs.com/your-namespace/nginx:alpine`
- `registry.cn-hangzhou.aliyuncs.com/your-namespace/node:18-alpine`
- `registry.cn-hangzhou.aliyuncs.com/your-namespace/python:3.11-slim`

### 4.2 企业版 ACR（EE）

```json
{
  "registry": {
    "type": "private",
    "prefix": "your-registry.cr.aliyuncs.com/your-namespace",
    "login_required": true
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
    }
  }
}
```

### 4.3 服务器端登录阿里云 ACR

```bash
# 使用阿里云账号登录
ssh deploy@<服务器IP> "docker login registry.cn-hangzhou.aliyuncs.com -u <阿里云账号> -p <密码>"

# 或使用 RAM 用户
ssh deploy@<服务器IP> "docker login your-registry.cr.aliyuncs.com -u <RAM用户名>@<阿里云账号> -p <密码>"
```

---

## 5. 镜像替换示例

### 5.1 场景：切换 Node.js 版本

将 Node.js 从 18 升级到 20：

```json
{
  "images": {
    "node": {
      "image": "node:20-alpine",
      "slim_variant": "node:20-slim"
    }
  }
}
```

### 5.2 场景：使用自编译 Nginx 镜像

企业内部使用自编译的 Nginx 镜像（配置路径非标准）：

```json
{
  "registry": {
    "type": "private",
    "prefix": "harbor.example.com/library",
    "login_required": true
  },
  "images": {
    "nginx": {
      "image": "nginx:1.15.12_v1.0.0",
      "config_paths": ["/usr/local/nginx/conf/nginx.conf"]
    }
  }
}
```

### 5.3 场景：使用阿里云 Node.js 函数计算镜像

```json
{
  "registry": {
    "type": "private",
    "prefix": "registry.cn-hangzhou.aliyuncs.com/your-namespace",
    "login_required": true
  },
  "images": {
    "node": {
      "image": "node:18-alpine-custom",
      "slim_variant": "node:18-slim-custom"
    }
  }
}
```

### 5.4 场景：混合仓库（部分用 Docker Hub，部分用私有）

不推荐混合使用，但可通过在镜像名中写完整路径实现：

```json
{
  "registry": {
    "type": "dockerhub",
    "prefix": "",
    "login_required": false
  },
  "images": {
    "nginx": {
      "image": "harbor.example.com/library/nginx:1.25_v1.0.0",
      "config_paths": ["/usr/local/nginx/conf/nginx.conf"]
    },
    "node": {
      "image": "node:18-alpine",
      "slim_variant": "node:18-slim"
    }
  }
}
```

> 当 `images.*.image` 已包含完整仓库地址（含 `/` 和 `.`）时，`registry.prefix` 不会被拼接。

---

## 6. Nginx 非标准镜像路径适配

### 6.1 问题背景

标准 Nginx 官方镜像（`nginx:alpine`）的配置文件路径为 `/etc/nginx/nginx.conf`。但某些企业自编译的 Nginx 镜像使用非标准路径 `/usr/local/nginx/conf/nginx.conf`。

如果 Dockerfile 中只 COPY 到标准路径，非标准镜像将无法加载自定义配置，导致 Nginx 启动失败或使用默认配置。

### 6.2 路径对照表

| 镜像 | nginx.conf 路径 | conf.d 路径 | 备注 |
|------|----------------|-------------|------|
| nginx (官方) alpine | `/etc/nginx/nginx.conf` | `/etc/nginx/conf.d/` | 标准路径 |
| nginx (官方) 1.25 | `/etc/nginx/nginx.conf` | `/etc/nginx/conf.d/` | 标准路径 |
| nginx (非标准镜像) | `/usr/local/nginx/conf/nginx.conf` | `/usr/local/nginx/conf.d/` | 自编译镜像 |

### 6.3 配置方法

在 `images.nginx.config_paths` 中列出需要覆盖的所有路径：

**标准镜像（默认）：**

```json
{
  "images": {
    "nginx": {
      "image": "nginx:alpine",
      "config_paths": ["/etc/nginx/nginx.conf"]
    }
  }
}
```

**非标准镜像：**

```json
{
  "images": {
    "nginx": {
      "image": "nginx:1.15.12_v1.0.0",
      "config_paths": ["/usr/local/nginx/conf/nginx.conf"]
    }
  }
}
```

**双路径覆盖（推荐，兼容标准和非标准镜像）：**

```json
{
  "images": {
    "nginx": {
      "image": "nginx:alpine",
      "config_paths": ["/etc/nginx/nginx.conf", "/usr/local/nginx/conf/nginx.conf"]
    }
  }
}
```

### 6.4 Dockerfile 中的适配

AI 生成 Dockerfile 时，会根据 `config_paths` 生成对应的 COPY 指令：

```dockerfile
# 标准路径覆盖
COPY nginx.conf /etc/nginx/nginx.conf
# 非标准路径覆盖（如配置了多个路径）
COPY nginx.conf /usr/local/nginx/conf/nginx.conf
```

### 6.5 网关容器配置路径

Nginx 网关容器（`publish-gateway`）的应用路由配置路径也需要适配：

**标准镜像：**

```json
{
  "nginx": {
    "container_config_path": "/etc/nginx/conf.d"
  }
}
```

**非标准镜像：**

```json
{
  "nginx": {
    "container_config_path": "/usr/local/nginx/conf.d"
  }
}
```

> 网关容器通过 `docker exec tee` 写入配置时使用此路径。详见 [deploy.md](../skills/publish/deploy.md) 中的 Nginx 路由配置管理章节。

### 6.6 探测新镜像的配置路径

接入新 Nginx 镜像时，先探测其配置路径：

```bash
# 拉取镜像
docker pull <镜像名>

# 探测主配置文件路径
docker run --rm <镜像名> nginx -T 2>&1 | head -1
# 输出示例: nginx: the configuration file /usr/local/nginx/conf/nginx.conf syntax is ok

# 确认配置文件存在
docker run --rm <镜像名> ls -la /usr/local/nginx/conf/nginx.conf

# 确认 conf.d 目录存在
docker run --rm <镜像名> ls -la /usr/local/nginx/conf.d/
```

将探测到的路径记录到 `config_paths` 和 `container_config_path` 中。
