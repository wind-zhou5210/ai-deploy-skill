# 部署策略插件

> 自定义部署策略插件目录。每个 `.md` 文件定义一种替代部署方式，扩展核心 Docker 容器部署策略。

---

## 用途

核心部署流程基于 Docker 容器 + Nginx 网关（见 [deploy.md](../../deploy.md)）。当用户有特定部署需求时（如无 Docker 环境、已有 K8s 集群），通过在本目录放置插件文件来提供替代部署方式。

## 策略接口规范

每个部署策略插件必须定义以下五个部分：

### 1. 配置字段

在 config 的 `deploy_strategy` 字段中选择策略：

```json
{
  "deploy_strategy": "docker-container"
}
```

| 值 | 说明 | 对应文件 |
|----|------|---------|
| `docker-container` | 核心 Docker 容器策略（默认） | 核心 deploy.md |
| `pm2-systemd` | PM2 + systemd 部署策略（无 Docker） | pm2-systemd.md |
| `kubernetes` | Kubernetes 部署策略 | kubernetes.md |

### 2. 部署流程

定义该策略的完整部署步骤，需覆盖核心流程的等价能力：

```
1. 项目分析（复用核心 analyzers.md）
2. 代码修复（复用核心 fixers.md）
3. 策略特定的构建和打包
4. 上传到服务器
5. 策略特定的启动/部署
6. 反向代理配置（如适用）
7. 健康检查
8. 应用管理（stop/restart/logs/remove）
```

### 3. 健康检查

定义该策略的健康检查方式，需与核心流程的 5 步验证等价或适配：

| 检查项 | 说明 |
|--------|------|
| 服务状态 | 进程/容器/Pod 是否运行 |
| 端口监听 | 服务是否在预期端口监听 |
| HTTP 可达 | 通过反向代理能否访问应用 |
| 路径前缀 | 路径前缀转发是否正确 |

### 4. 应用管理

需支持核心流程的应用管理命令（stop / restart / logs / remove / list），适配该策略的执行方式。

### 5. URL 格式

定义该策略下应用的访问 URL 格式：

| 策略 | URL 格式 |
|------|---------|
| docker-container（核心） | `http://{host}:8080/app/{app_id}/` |
| pm2-systemd | `http://{host}:8080/app/{app_id}/` |
| kubernetes | `http://{k8s_ingress}/app/{app_id}/` |

## 插件格式

每个 `.md` 文件定义一种部署策略，需包含以下结构：

```markdown
# {策略名称} 部署策略

## 适用场景

{使用该策略的适用场景}

## 配置方式

{在 config 中如何选择该策略}

## 部署流程

{完整的部署步骤}

## 健康检查

{该策略的健康检查方式}

## 应用管理

{stop / restart / logs / remove / list 命令}

## URL 格式

{访问 URL 格式}
```

## 插件加载机制

AI 在部署阶段（步骤 4 之前）读取 config 的 `deploy_strategy` 字段：

```
1. 读取 config 的 deploy_strategy 字段
2. 默认值为 "docker-container"（核心策略）
3. 如果是其他值 → 在 plugins/deploy-strategies/ 目录查找 {value}.md
4. 按插件定义的部署流程执行
5. 项目分析和代码修复阶段复用核心 analyzers.md 和 fixers.md
```

> **注意**：切换部署策略不影响项目分析和代码修复阶段。仅步骤 3 及之后的构建、上传、启动、路由、健康检查等步骤使用策略特定的逻辑。
