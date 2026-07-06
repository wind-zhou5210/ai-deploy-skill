# Slack 通知钩子

> 部署成功后发送 Slack 通知的钩子实现。通过 Slack Incoming Webhook 发送部署结果消息到指定频道。

---

## 触发时机

`post-deploy-success` — 应用启动且健康检查通过后触发。

## 配置参数

| 参数 | 必填 | 说明 |
|------|------|------|
| `webhook_url` | 是 | Slack Incoming Webhook URL |
| `channel` | 否 | 目标频道（如未指定，使用 Webhook 默认频道） |
| `username` | 否 | 发送者显示名称（默认 `Publish Bot`） |
| `icon_emoji` | 否 | 发送者头像（默认 `:rocket:`） |
| `timeout` | 否 | 请求超时秒数（默认 10 秒） |

## 执行逻辑

```
1. 部署成功，健康检查通过
2. 读取 config 的 hooks 数组，找到 name="slack-notify" 且 enabled=true 的钩子
3. 从钩子 config 中读取 webhook_url 和其他参数
4. 构造 Slack 消息 payload（包含应用名称、访问地址、部署时间等）
5. 通过 SSH 在服务器上执行 curl 发送 POST 请求到 webhook_url
6. 记录发送结果（成功/失败），不影响主流程
```

## 消息格式

发送到 Slack 的消息采用 Block Kit 格式，包含以下信息：

**消息标题：** :rocket: 应用部署成功

**消息内容：**

| 字段 | 示例值 |
|------|--------|
| 应用名称 | my-express-app |
| 应用类型 | nodejs (express) |
| 访问地址 | http://{host}:8080/app/app-001/ |
| 部署版本 | v1 |
| 部署时间 | 2026-07-06T14:30:00Z |
| 修复记录 | 端口写死 → 环境变量; 路径前缀注入 |

## 配置示例

在 `~/.publish/config.json` 中配置：

```json
{
  "hooks": [
    {
      "name": "slack-notify",
      "enabled": true,
      "config": {
        "webhook_url": "<your-slack-webhook-url>",
        "channel": "#deployments",
        "username": "Publish Bot",
        "icon_emoji": ":rocket:",
        "timeout": 10
      }
    }
  ]
}
```

## 执行命令

通过 SSH 在服务器上执行 curl 发送通知（利用服务器网络环境，避免本地网络限制）：

```bash
ssh -i ~/.ssh/publish_deploy_key -o UserKnownHostsFile=~/.publish/known_hosts deploy@{host} \
  "curl -s -X POST -H 'Content-Type: application/json' \
   -d '{
     \"channel\": \"#deployments\",
     \"username\": \"Publish Bot\",
     \"icon_emoji\": \":rocket:\",
     \"blocks\": [
       {
         \"type\": \"header\",
         \"text\": { \"type\": \"plain_text\", \"text\": \":rocket: 应用部署成功\" }
       },
       {
         \"type\": \"section\",
         \"fields\": [
           { \"type\": \"mrkdwn\", \"text\": \"*应用名称:*\\nmy-express-app\" },
           { \"type\": \"mrkdwn\", \"text\": \"*应用类型:*\\nnodejs (express)\" },
           { \"type\": \"mrkdwn\", \"text\": \"*访问地址:*\\nhttp://{host}:8080/app/app-001/\" },
           { \"type\": \"mrkdwn\", \"text\": \"*部署版本:*\\nv1\" }
         ]
       }
     ]
   }' \
   \$WEBHOOK_URL"
```

## 注意事项

1. **webhook_url 安全性**：webhook URL 等同于密钥，不要提交到版本控制系统。建议通过环境变量或 config 文件管理
2. **超时控制**：curl 请求设置 `--max-time {timeout}` 参数，避免网络问题阻塞部署流程
3. **失败处理**：钩子执行失败（如 Slack 服务不可用、webhook URL 失效）仅记录警告日志，不影响部署结果
4. **消息内容**：部署成功和失败可配置不同的消息格式（通过在 `post-deploy-failure` 时机配置另一个钩子实例）
