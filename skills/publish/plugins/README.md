# Plugins

Publish Skill 通过插件机制扩展能力,无需修改核心模块即可加入新功能。

## 5 类插件

| 类型 | 目录 | 触发时机 | 用途 |
|------|------|----------|------|
| **analyzers** | [`analyzers/`](./analyzers/) | 部署流程第 1 步(项目分析) | 新增项目类型识别(Rust、Go、Ruby 等) |
| **fixers** | [`fixers/`](./fixers/) | 部署流程第 2 步(代码修复) | 新增代码修复规则 |
| **dockerfiles** | [`dockerfiles/`](./dockerfiles/) | 部署流程第 3 步(Dockerfile 生成) | 新增 Dockerfile 模板或构建策略 |
| **hooks** | [`hooks/`](./hooks/) | 部署前后任意时机 | 部署成功/失败通知、清理、CI/CD 触发 |
| **deploy-strategies** | [`deploy-strategies/`](./deploy-strategies/) | 部署流程第 4-5 步(打包 + 上传) | 替代部署方式(PM2、Kubernetes、Nomad 等) |

## 当前可用插件

| 类型 | 名称 | 描述 |
|------|------|------|
| analyzers | [go](./analyzers/go.md) | Go 项目识别规则 |
| analyzers | [rust](./analyzers/rust.md) | Rust 项目识别规则 |
| hooks | [slack-notify](./hooks/slack-notify.md) | 部署成功后发送 Slack 通知 |
| deploy-strategies | [pm2-systemd](./deploy-strategies/pm2-systemd.md) | 用 PM2 + systemd 替代 Docker 部署 |
| deploy-strategies | [kubernetes](./deploy-strategies/kubernetes.md) | 用 Kubernetes 替代 Docker 部署 |

## 开发规范(通用)

每个插件是一个 **Markdown 文件**(以 `.md` 结尾),位于对应的子目录中。AI 在部署流程的相应阶段扫描并加载该目录下的所有 `.md` 文件,根据 frontmatter 描述的 `name` 和 `description` 决定是否应用。

通用格式:

```markdown
---
name: <plugin-name>
description: <一段话,告诉 AI 何时应用本插件>
---

# <Plugin Title>

## 触发条件
...

## 实现逻辑
...

## 输出 / 副作用
...
```

## 各类型插件的具体规范

- 分析器:[analyzers/README.md](./analyzers/README.md)
- 修复器:[fixers/README.md](./fixers/README.md)
- Dockerfile:[dockerfiles/README.md](./dockerfiles/README.md)
- 钩子:[hooks/README.md](./hooks/README.md)
- 部署策略:[deploy-strategies/README.md](./deploy-strategies/README.md)

## 加载机制

Skill 在每次部署的对应阶段自动扫描 `plugins/<type>/*.md`,加载所有 `.md` 插件。插件的加载顺序按文件名字典序,因此可以用 `01-` `02-` 前缀显式控制优先级。
