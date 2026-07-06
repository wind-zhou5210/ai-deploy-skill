# 部署后钩子插件

> 部署后钩子插件目录。每个 `.md` 文件定义一种钩子实现，在部署生命周期的特定节点触发通知或后续操作。

---

## 用途

钩子插件用于在部署流程的关键节点触发自定义操作，如发送 Slack 通知、触发 CI/CD 流水线、清理缓存等。核心流程本身不包含通知能力，通过插件按需扩展。

## 触发时机

| 触发时机 | 名称 | 说明 |
|---------|------|------|
| 部署成功后 | `post-deploy-success` | 应用启动且健康检查通过后触发 |
| 部署失败后 | `post-deploy-failure` | 构建失败或健康检查不通过时触发 |
| 应用删除后 | `post-app-remove` | 执行 `/publish remove` 删除应用后触发 |
| 重新部署前 | `pre-redeploy` | 检测到已有应用、停止旧容器前触发 |

## 配置方式

在 config 的 `hooks` 数组中启用钩子：

```json
{
  "hooks": [
    {
      "name": "slack-notify",
      "enabled": true,
      "config": {
        "webhook_url": "https://hooks.slack.com/services/xxx/xxx/xxx",
        "channel": "#deployments"
      }
    }
  ]
}
```

| 字段 | 说明 |
|------|------|
| `name` | 钩子名称，对应 `plugins/hooks/` 目录下的 `.md` 文件名（不含扩展名） |
| `enabled` | 是否启用该钩子 |
| `config` | 钩子配置参数（如 webhook URL、频道名等） |

## 插件格式

每个 `.md` 文件定义一种钩子实现，需包含以下结构：

```markdown
# {钩子名称}

## 触发时机

{post-deploy-success / post-deploy-failure / post-app-remove / pre-redeploy}

## 配置参数

| 参数 | 必填 | 说明 |
|------|------|------|
| {参数名} | 是/否 | {参数说明} |

## 执行逻辑

{钩子执行步骤说明}

## 配置示例

{config.json 中的 hooks 配置示例}
```

## 插件加载机制

AI 在部署流程中自动扫描 `plugins/hooks/` 目录下的所有 `.md` 文件，并根据 config 中 `hooks` 数组的 `enabled` 字段决定是否执行：

```
1. 部署流程到达触发时机节点
2. 读取 config 的 hooks 数组
3. 对每个 enabled=true 的钩子：
   a. 在 plugins/hooks/ 目录查找 {name}.md
   b. 按插件定义的执行逻辑执行
   c. 钩子执行失败不影响主流程（仅记录日志）
4. 继续主流程
```

> **安全说明**：钩子执行失败不影响部署主流程。钩子中的网络请求设置超时（默认 10 秒），避免阻塞部署。
