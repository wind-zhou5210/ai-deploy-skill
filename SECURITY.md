# 安全策略

## 报告安全漏洞

如果你发现了安全漏洞，请**不要在公开 Issue 中提交**。

请通过以下方式私密报告：

1. **GitHub Security Advisory**（推荐）— 使用 GitHub 的 [私密漏洞报告功能](https://docs.github.com/en/code-security/security-advisories/guidance-on-reporting-and-writing-information-about-vulnerabilities/privately-reporting-a-security-vulnerability)，点击仓库 Security 标签页 → "Report a vulnerability"
2. **邮件** — 发送邮件至安全团队，主题以 `[SECURITY] Publish Skill` 开头

### 报告内容

请在报告中包含以下信息：

- 漏洞类型（如 SSH 密钥泄露、容器逃逸、注入攻击等）
- 影响范围和严重程度
- 复现步骤（详细的环境配置和操作序列）
- 可能的修复建议（如有）

### 响应流程

1. **确认接收** — 我们会在 48 小时内确认收到你的报告
2. **评估验证** — 在 5 个工作日内评估漏洞严重程度并验证
3. **修复方案** — 确认漏洞后，制定修复方案和时间表
4. **发布修复** — 修复完成后发布安全版本，并公开致谢

---

## 支持的版本

| 版本 | 状态 | 安全修复支持 |
|------|------|------------|
| 5.0.x | ✅ 当前版本 | 完整支持 |
| 4.2.x | ⚠️ 维护中 | 仅关键安全修复 |
| < 4.2 | ❌ 不再支持 | 请升级到最新版本 |

> 开源版本（5.0.0+）移除了内嵌 SSH 密钥和硬编码内网地址。如果你使用的是 V4.x 或更早的版本，**强烈建议升级**。

---

## 安全最佳实践

### SSH 密钥管理

Publish Skill V5.0 不再内嵌 SSH 密钥，由用户自行配置。

**推荐做法：**

- 使用 ed25519 算法生成专用部署密钥：
  ```bash
  ssh-keygen -t ed25519 -f ~/.ssh/publish_deploy_key -N "" -C "publish-skill-deploy"
  ```
- 私钥文件权限设为 `600`：
  ```bash
  chmod 600 ~/.ssh/publish_deploy_key
  ```
- 服务器端配置 known_hosts 验证，禁用 `StrictHostKeyChecking=no`
- 部署用户仅加入 docker 组，不赋予 sudo 权限
- 定期轮换密钥（建议每 90 天）

**服务器 SSH 加固：**

```bash
# /etc/ssh/sshd_config 推荐配置
PermitRootLogin no
PasswordAuthentication no
PubkeyAuthentication yes
MaxAuthTries 3
AllowUsers deploy
```

### Docker 安全

**容器资源限制：**

Publish Skill 默认为每个容器设置资源限制：

```bash
docker run -d \
  --memory=512m \
  --memory-swap=512m \
  --cpus=1.0 \
  --log-opt max-size=10m \
  --log-opt max-file=3 \
  --restart unless-stopped \
  your-app:latest
```

**Rootless 模式（V5.0 新增）：**

在配置中启用 `docker_rootless: true`，使用 Docker Rootless 模式运行容器，避免 root 权限：

```json
{
  "docker_rootless": true,
  "container_security_opts": [
    "no-new-privileges:true",
    "cap_drop=ALL"
  ]
}
```

**网络隔离：**

- 每个应用加入 `publish-net` 自定义网络
- 容器间通过容器名 DNS 解析通信
- 不对外暴露应用端口（仅通过 Nginx 网关访问）
- 删除应用时自动断开网络连接

### HTTPS 配置

**Nginx 网关 HTTPS（V5.0 新增）：**

在配置中启用 HTTPS，配置 SSL 证书：

```json
{
  "nginx_https": true,
  "nginx_ssl_cert": "/etc/nginx/ssl/fullchain.pem",
  "nginx_ssl_key": "/etc/nginx/ssl/privkey.pem"
}
```

Nginx 配置示例：

```nginx
server {
    listen 443 ssl;
    server_name your-domain.com;

    ssl_certificate /etc/nginx/ssl/fullchain.pem;
    ssl_certificate_key /etc/nginx/ssl/privkey.pem;
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_ciphers HIGH:!aNULL:!MD5;

    # ... 路径前缀转发配置 ...
}

server {
    listen 80;
    return 301 https://$host$request_uri;
}
```

### Basic Auth 访问控制

**Nginx Basic Auth（V5.0 新增）：**

为 Nginx 网关添加 Basic Auth 保护：

```json
{
  "nginx_basic_auth": true,
  "nginx_auth_file": "/etc/nginx/.htpasswd"
}
```

生成密码文件：

```bash
htpasswd -c /etc/nginx/.htpasswd deployuser
```

### 限流配置

**Nginx 请求限流（V5.0 新增）：**

```json
{
  "nginx_rate_limit": true,
  "nginx_rate_limit_zone": "publish_zone:10m",
  "nginx_rate_limit_rate": "10r/s"
}
```

Nginx 配置：

```nginx
limit_req_zone $binary_remote_addr zone=publish_zone:10m rate=10r/s;

server {
    # ...
    location /app/ {
        limit_req zone=publish_zone burst=20 nodelay;
        proxy_pass http://backend/;
    }
}
```

---

## 安全检查清单

部署前请确认以下安全事项：

- [ ] SSH 私钥权限为 `600`
- [ ] 服务器禁止 root 登录和密码登录
- [ ] 部署用户无 sudo 权限
- [ ] Docker daemon 日志轮转已配置
- [ ] 容器资源限制已设置（内存/CPU）
- [ ] 应用端口未直接暴露到公网
- [ ] Nginx 网关配置了 HTTPS（生产环境）
- [ ] Nginx 网关配置了 Basic Auth（如需）
- [ ] 定期检查 SSH 登录日志
- [ ] 定期清理无引用 Docker 镜像
- [ ] 服务器防火墙仅放行必要端口

---

## 已知安全考量

### Docker 组权限风险

部署用户加入 `docker` 组后，等同于拥有 root 权限（可通过 `docker run -v /:/hostroot` 逃逸）。

**缓解措施：**
- 仅在受控服务器上使用
- 考虑启用 Docker Rootless 模式（V5.0 支持）
- 限制部署用户的网络访问范围
- 监控异常 Docker 操作

### 密钥分发安全

V5.0 移除了内嵌密钥，但仍需用户自行管理 SSH 密钥。

**建议：**
- 不要将私钥提交到 Git 仓库
- 使用 `.gitignore` 排除密钥文件
- 在团队中通过安全渠道分发密钥
- 考虑使用密钥管理服务（如 HashiCorp Vault）
