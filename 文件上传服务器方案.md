# AI Coding 部署账号（Deploy User）建设方案

> 版本：v1.0
>
> 适用场景：
>
> - AI Coding（Cursor、Claude Code、Codex、VS Code Remote SSH）
> - GitLab/Jenkins 自动部署
> - 开发人员代码同步
> - 企业 Linux 服务器
>
> 推荐程度：⭐⭐⭐⭐⭐

---

# 一、项目背景

随着公司 AI Coding 能力建设工作的推进，越来越多的开发工具开始具备直接连接服务器、远程修改代码、执行命令、自动部署等能力，例如：

- Cursor
- Claude Code
- Codex
- VS Code Remote SSH
- 后续接入的 AI Agent、MCP 等开发工具

这些工具能够显著提升研发效率，但同时也对服务器账号权限管理提出了新的要求。

目前，公司服务器主要采用以下管理方式：

- 运维人员统一通过堡垒机登录服务器；
- SSH 服务已开启，并采用 SSH Key 认证方式；
- 运维账号（如 `devsu`）由公司统一维护；
- 本地密码已禁用，仅允许密钥认证；
- 服务器主要由运维人员进行日常维护和管理。

现有用户：

- root（管理员）
- devsu（运维账号）

其中：

- devsu 无密码
- 使用 SSH Key 登录
- 受堡垒机统一管理

该模式能够满足日常运维需求，但对于 AI Coding 场景存在一些限制：

- AI Coding 工具通常需要直接通过 SSH 与服务器建立连接；
- 不适合直接使用运维账号（如 `devsu`）进行开发部署；
- 不建议让 AI 工具持有 root 或运维账号权限；
- 如果多个开发人员共用运维账号，也不利于权限隔离和操作审计。

因此，需要设计一套面向 AI Coding 场景的专用部署账号方案。

---

# 二、建设目标

本方案旨在建立一套安全、规范、可扩展的 AI Coding 部署账号体系，实现以下目标：

- 为 AI Coding 工具提供统一、安全的 SSH 登录入口；
- 与现有堡垒机运维体系保持兼容，不影响现有运维流程；
- 不使用 root 或运维账号进行代码部署；
- 采用 SSH Key 认证，不启用密码登录；
- 遵循最小权限原则，仅开放项目部署目录权限；
- 为后续 CI/CD、自动化部署、AI Agent 等能力预留扩展空间。

为了避免：

- 使用 root 部署
- 修改 devsu 配置
- AI Coding 获取管理员权限

建议新增一个专门用于代码部署的账号：

> deploy

该账号仅用于：

- 上传代码
- Git Pull
- SCP
- RSYNC
- AI Coding 自动同步

不参与服务器管理。

建设完成后，AI Coding 工具将统一使用专门的部署账号完成代码同步、部署等操作，而运维账号继续负责系统维护，两者职责清晰、权限隔离。

---

# 三、整体架构

```text
                  开发电脑
      Cursor / Claude Code / Codex
                     │
                     │ SSH Key
                     ▼
                deploy 用户
                     │
                     ▼
             /opt/projects/*
                     │
                     ▼
             Git / SCP / RSYNC
                     │
                     ▼
                应用部署目录
```

整个过程：

- 不需要 root
- 不需要密码
- 不需要 devsu

---

# 四、账号规划

| 用户 | 用途 | 是否允许 SSH | 是否允许 sudo |
|--------|----------|------------|---------------|
| root | 系统维护 | 建议关闭 | 全部 |
| devsu | 运维人员 | 堡垒机登录 | 按公司策略 |
| deploy | AI Coding 部署 | YES | NO |

---

# 五、创建 deploy 用户

创建账号：

```bash
sudo useradd -m -s /bin/bash deploy
```

查看：

```bash
id deploy
```

输出示例：

```text
uid=1002(deploy)
gid=1002(deploy)
groups=1002(deploy)
```

查看 HOME：

```bash
ls /home/deploy
```

---

# 六、禁止密码登录

不要执行：

```bash
sudo passwd deploy
```

查看状态：

```bash
sudo passwd -S deploy
```

应看到：

```text
deploy LK
```

或者：

```text
deploy NP
```

说明：

deploy 没有密码。

只能使用 SSH Key 登录。

---

# 七、本地生成 SSH Key

开发电脑执行：

```bash
ssh-keygen -t ed25519 -C "deploy@company"
```

一路回车。

生成：

```text
~/.ssh/

id_ed25519
id_ed25519.pub
```

其中：

```
id_ed25519
```

是：

> 私钥

不要上传服务器。

```
id_ed25519.pub
```

是：

> 公钥

上传服务器。

---

# 八、服务器配置公钥

创建目录：

```bash
sudo mkdir -p /home/deploy/.ssh
```

权限：

```bash
sudo chmod 700 /home/deploy/.ssh
```

编辑：

```bash
sudo vim /home/deploy/.ssh/authorized_keys
```

把：

```
id_ed25519.pub
```

全部内容复制进去。

例如：

```
ssh-ed25519 AAAAC3Nza...
```

修改权限：

```bash
sudo chmod 600 /home/deploy/.ssh/authorized_keys
```

修改所有者：

```bash
sudo chown -R deploy:deploy /home/deploy/.ssh
```

---

# 九、测试 SSH 登录

客户端：

```bash
ssh deploy@10.xx.xx.xx
```

或者：

```bash
ssh -i ~/.ssh/id_ed25519 deploy@10.xx.xx.xx
```

成功：

```text
deploy@node1:~$
```

说明配置完成。

---

# 十、部署目录规划

建议：

```text
/opt/projects/
```

例如：

```text
/opt/projects/demo

/opt/projects/agent

/opt/projects/backend
```

创建：

```bash
sudo mkdir -p /opt/projects
```

授权：

```bash
sudo chown -R deploy:deploy /opt/projects
```

以后：

deploy：

拥有：

```
/opt/projects
```

全部权限。

但是：

```
/root
```

没有权限。

---

# 十一、代码同步方式

## Git

```bash
cd /opt/projects/demo

git clone xxxx

git pull
```

推荐程度：

⭐⭐⭐⭐⭐

---

## SCP

上传：

```bash
scp -r ./dist deploy@10.xx.xx.xx:/opt/projects/demo/
```

---

## RSYNC

推荐：

```bash
rsync -az ./ deploy@10.xx.xx.xx:/opt/projects/demo/
```

相比 SCP：

- 更快
- 增量同步
- 企业常用

推荐程度：

⭐⭐⭐⭐⭐

---

# 十二、禁止 sudo

查看：

```bash
sudo -l -U deploy
```

应该：

```text
User deploy is not allowed to run sudo
```

不要加入：

```
wheel
```

不要加入：

```
sudo
```

保证：

deploy：

只能部署。

不能管理服务器。

---

# 十三、SSH 安全限制

编辑：

```bash
sudo vim /etc/ssh/sshd_config
```

增加：

```text
AllowUsers deploy devsu
```

或者：

```text
AllowGroups deploy
```

然后：

```bash
sudo systemctl restart sshd
```

作用：

只有：

- deploy
- devsu

允许 SSH 登录。

---

# 十四、AI Coding 推荐配置

例如：

Cursor：

```
Host node1

HostName 10.xx.xx.xx

User deploy

IdentityFile ~/.ssh/id_ed25519
```

以后：

AI Coding：

直接：

```
deploy

↓

SSH

↓

上传代码

↓

完成
```

无需输入密码。

---

# 十五、如果需要启动服务

建议：

不要给：

deploy

sudo 权限。

而是：

systemd：

例如：

```
demo.service
```

配置：

```bash
sudo visudo
```

增加：

```text
deploy ALL=(root) NOPASSWD: /bin/systemctl restart demo
```

以后：

deploy：

允许：

```bash
sudo systemctl restart demo
```

但是：

禁止：

```bash
sudo su
```

保证：

最小权限原则。

---

# 十六、推荐目录结构

```text
/home
 ├── deploy
 │    └── .ssh
 │         └── authorized_keys
 │
 └── devsu

/opt
 └── projects
      ├── demo
      ├── backend
      ├── ai-agent
      └── web
```

---

# 十七、推荐权限模型

| 用户 | SSH | 密码 | SSH Key | sudo | 用途 |
|------|------|------|----------|------|------|
| root | 建议关闭 | NO | YES | ALL | 系统维护 |
| devsu | YES（堡垒机） | NO | YES | 公司策略 | 运维 |
| deploy | YES | NO | YES | NO | AI Coding |

---

# 十八、最佳实践

推荐：

✅ deploy 不设置密码

✅ deploy 不允许 sudo

✅ deploy 仅管理 `/opt/projects`

✅ AI Coding 使用 deploy

✅ root 不参与部署

✅ 运维继续使用 devsu

---

# 十九、最终架构

```text
                    AI Coding

      Cursor / Claude Code / Codex

                     │

               SSH Key 登录

                     │

                     ▼

                 deploy 用户

                     │

             /opt/projects

                     │

       git pull / rsync / scp

                     │

                     ▼

                Application

                     │

                     ▼

             systemctl restart
                  (可选授权)
```

---

# 二十、方案优势

- **安全**：不暴露 root，不使用密码登录。
- **权限最小化**：部署账号只能访问业务目录。
- **易于审计**：部署操作可独立记录，不影响运维账号。
- **兼容 AI 工具**：Cursor、Claude Code、Codex、VS Code Remote SSH、CI/CD 都可直接复用。
- **可扩展**：后续可平滑接入 Jenkins、GitLab CI、GitHub Actions 等自动化流水线。
