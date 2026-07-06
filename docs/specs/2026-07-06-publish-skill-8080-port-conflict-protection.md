# Publish Skill 8080 端口冲突防护 - 需求规范

Version: 1.0
Created: 2026-07-06
Status: Draft
Module: skills/publish (部署引擎)

---

## 1. 概述

### 1.1 背景

Publish Skill V4.0 引入 Nginx 统一入口架构后，所有已部署应用通过单一的 8080 端口对外提供访问。这一架构带来了**部署简易性**（一个端口、路径前缀转发），但也引入了**新风险**：

- 8080 端口是常见 Web 服务默认端口（Jenkins、Tomcat、自建 admin 面板等）
- 当用户服务器上 8080 已被其他服务占用时，Skill 创建 `publish-gateway` 容器会失败
- 当前架构对端口冲突**没有任何防护机制**：错误信息不友好、用户难以自助解决、文档未告知该问题存在

历史上 V3.0 时代使用 31001-39999 高位端口，端口冲突概率极低，未设计防护机制。V4.0 升级到统一入口后，**防护机制没有跟上架构演进**，形成了隐性技术债。

### 1.2 目标

为 Publish Skill 添加**完整的 8080 端口冲突防护**，确保：

1. **可预测性**：用户在部署前能预知端口是否冲突，无需等容器创建失败
2. **可解决性**：冲突发生时，给出 3 个明确选项，用户可一键解决
3. **可恢复性**：解决后能继续部署，不留下半成品
4. **可维护性**：网关容器创建/重建逻辑清晰，未来升级 8080→443 时方案可平滑迁移

### 1.3 范围

**MVP（本规范范围）**：

- 部署前端口占用检测
- 端口冲突时的用户询问流程（停止/换端口/取消）
- `publish-gateway` 容器的创建与自动重建
- 防火墙自动开放配置
- 备选端口自动探测（8081-8089 范围）
- `setup_server.sh` 增加 deploy 用户的受限 sudo 权限

**后续迭代（不在本范围）**：

- HTTPS（443 端口）支持
- 多用户/多租户端口分配
- 端口池管理（自动维护空闲端口表）
- 用户配置变更后的"全链路影响分析"（如改 registry 时同步重 build 所有镜像）

### 1.4 成功指标

| 指标 | 目标值 | 衡量方式 |
|------|--------|----------|
| 端口冲突时的部署成功率 | ≥ 95% | 在 8080 被占的服务器上执行 `/publish` 3 次，至少 2 次成功完成 |
| 用户自助解决率 | ≥ 80% | 冲突发生时，无需查阅文档即可选择解决方案 |
| 误报率 | 0% | publish-gateway 自身的端口占用不触发询问 |
| 防火墙失败率 | < 5% | 仅在 deploy 用户无 sudo 时出现警告 |

---

## 2. 用户分析

### 2.1 目标用户

**主要用户**：使用 Publish Skill 的开发者（Vibecoding 群体）

- **画像**：使用 AI 编程工具（Qoder/Claude Code/Cursor）开发应用，期望一键部署到自己的服务器
- **技术水平**：中级。熟悉 SSH 密钥、Docker 基本概念，但对 Linux 网络、防火墙、systemd 不一定熟悉
- **服务器类型**：自购云服务器（阿里云/腾讯云/AWS），多为 **共享端口资源**——可能同时跑多个项目

**次要用户**：Skill 维护者本人

- 需要清晰的修改日志，未来升级 8080→443 时有据可查

### 2.2 用户故事

**US-1：标准部署场景**

> **作为** 一个开发者
> **我想要** 在自己的服务器上部署应用
> **以便于** 让应用通过 URL 可访问

**US-2：端口冲突场景（核心痛点）**

> **作为** 一个开发者
> **我想要** 当 8080 端口被其他服务占用时，Skill 能主动告诉我
> **以便于** 我不必等到 Docker 报错才能发现问题，并能快速选择处理方式

**US-3：自助解决冲突**

> **作为** 一个开发者
> **我想要** 当冲突发生时，能从 3 个明确选项中选一个
> **以便于** 不用查文档、不用记忆命令就能继续部署

**US-4：端口变更后的恢复**

> **作为** 一个开发者
> **我想要** 修改 `nginx.port` 后，下次部署自动重建网关
> **以便于** 不必手动 `docker rm -f publish-gateway`

**US-5：首次部署遇到占用**

> **作为** 一个开发者
> **我想要** Skill 能探测 8081-8089 范围内第一个可用端口
> **以便于** 选"换端口"时不会立刻遭遇二次冲突

### 2.3 用户旅程

#### 旅程 A：标准流程（无冲突）

```
1. 用户在 AI 工具中输入 /publish
2. Skill 读取 ~/.publish/config.json
3. Skill 执行 4.5.1 端口预检 → 未占用
4. Skill 执行 4.5.2 网关创建/重建 → 已存在则跳过
5. Skill 执行 5 网络初始化
6. Skill 继续后续部署
```

#### 旅程 B：端口冲突流程（核心流程）

```
1. 用户在 AI 工具中输入 /publish
2. Skill 读取 nginx.port = 8080
3. Skill 执行 4.5.1 端口预检 → 8080 被 PID 1234 (nginx) 占用
4. Skill 判断：进程名是 nginx（非 publish-gateway）→ 触发询问流程
5. AI 输出：
   ⚠️ 端口冲突检测
   进程：nginx (PID 1234)
   请选择：[A] 停止该服务 [B] 改用其他端口 [C] 取消
6. 用户选择 A：
   a. AI 执行 ssh ... "sudo kill 1234"
   b. 等待 2 秒后重新预检 → 端口空闲
   c. 继续正常部署
7. 用户选择 B：
   a. AI 探测 8081-8089 → 假设 8081 空闲
   b. AI 修改 ~/.publish/config.json: nginx.port = 8081
   c. AI 继续执行 4.5.2 用 8081 创建网关
   d. 继续正常部署
8. 用户选择 C：
   a. 部署终止
   b. 输出 "已取消部署，配置未修改"
```

---

## 3. 功能需求

### 3.1 核心功能

| 功能点 | 描述 | 优先级 | 验收标准 |
|--------|------|--------|----------|
| F1: 端口预检 | 部署前检测 nginx.port 是否被占用 | P0 | 能识别出占用进程的 PID 和命令名 |
| F2: 边界判断 | 跳过 publish-gateway 自身占用 | P0 | 重启场景不触发询问 |
| F3: 询问流程 | 输出 3 选项给用户 | P0 | 输出格式包含进程信息、3 个选项含义清晰 |
| F4: 停止服务 | 执行 sudo kill <PID> | P0 | 仅在用户选择 A 时执行，权限不足时给出明确指引 |
| F5: 换端口 | 自动探测 8081-8089 第一个可用 | P0 | 选 B 时 5 秒内完成探测，写入 config 后立即生效 |
| F6: 取消部署 | 优雅退出 | P0 | 不修改任何文件，不创建容器 |
| F7: 网关创建 | docker run publish-gateway | P0 | 镜像从 images.nginx.image 读取，端口从 config 读取 |
| F8: 网关重建 | 端口变化时自动重建 | P1 | 现有容器端口与 config 不一致时自动 docker rm -f + run |
| F9: 防火墙配置 | 自动开放 nginx.port | P1 | firewall-cmd/ufw 任一即可，无工具时警告但继续 |
| F10: sudo 权限配置 | setup_server.sh 增加受限 sudo | P1 | 仅限 deploy 用户 kill 进程和 firewall 命令 |

### 3.2 功能详细说明

#### F1: 端口预检

- **触发条件**：每次部署的 4.5 步骤开始时
- **操作流程**：
  1. 读取 `~/.publish/config.json` 中的 `nginx.port`（默认 8080）
  2. SSH 到服务器执行 `ss -tlnp 'sport = :$NGINX_PORT'`
  3. 解析输出，提取占用进程的 PID 和命令名
- **业务规则**：
  - 若输出为空 → 端口空闲，继续
  - 若输出包含 PID → 进入 F2 边界判断
- **输出结果**：返回 `{ occupied: bool, pid: number, cmd: string }` 或 `{ occupied: false }`

#### F2: 边界判断

- **触发条件**：F1 检测到端口被占用
- **操作流程**：
  1. 通过 PID 查询进程命令名
  2. 若命令是 `docker-proxy` 且该 PID 对应的容器是 `publish-gateway` → 视为自身占用，静默通过
  3. 否则 → 进入 F3 询问流程
- **业务规则**：
  - 重启 publish-gateway 容器时宿主机端口仍是 8080（端口被 docker-proxy 占用），不应误报
- **输出结果**：布尔值 `is_self: true/false`

#### F3: 询问流程

- **触发条件**：F2 判断为非自身占用
- **操作流程**：AI 按固定格式输出询问
- **业务规则**：
  - 询问必须是单一消息、3 个明确选项
  - 选项 A 描述必须包含"将执行 sudo kill PID"
  - 选项 B 描述必须包含"自动探测 8081-8089"
  - 选项 C 描述必须包含"取消部署"
- **输出结果**：用户输入 A/B/C 之一

#### F4: 停止服务

- **触发条件**：用户在 F3 选择 A
- **操作流程**：
  1. AI 执行 `ssh ... "sudo kill -TERM $PID"`
  2. 等待 2 秒
  3. 重新执行 F1 预检
  4. 若仍占用 → 尝试 `kill -9`；仍失败 → 提示用户手动处理
- **业务规则**：
  - 必须用 `kill -TERM` 而非 `kill -9`，给进程优雅退出机会
  - 整个流程 30 秒内必须完成
- **输出结果**：端口空闲后继续 F7

#### F5: 换端口

- **触发条件**：用户在 F3 选择 B
- **操作流程**：
  1. AI 按 8081, 8082, ..., 8089 顺序探测
  2. 对每个候选端口执行 `ss -tlnp 'sport = :$candidate' | grep -q .`
  3. 找到第一个无输出的端口作为新端口
  4. 若 8081-8089 全部被占 → 提示用户手动指定其他端口
  5. AI 修改 `~/.publish/config.json` 的 `nginx.port` 字段
  6. 继续 F7（用新端口创建网关）
- **业务规则**：
  - 必须先探测再修改 config，避免再次冲突
  - 修改 config 时保留其他字段不变（深合并而非覆盖）
- **输出结果**：`new_port` 用于 F7

#### F6: 取消部署

- **触发条件**：用户在 F3 选择 C
- **操作流程**：部署脚本立即 `exit 0`
- **业务规则**：
  - 不修改 `~/.publish/config.json`
  - 不创建任何容器或网络
  - 不输出错误信息（视为正常退出）
- **输出结果**："已取消部署，配置未修改"

#### F7: 网关创建

- **触发条件**：端口空闲后（F4 完成 或 F5 完成）
- **操作流程**：
  1. 检查 `publish-gateway` 容器是否存在 → 若存在进入 F8
  2. 否则执行 `docker run -d --name publish-gateway --network publish-net --restart unless-stopped -p $NGINX_PORT:80 -v /home/deploy/nginx/conf.d:/etc/nginx/conf.d $NGINX_IMAGE`
  3. 镜像名从 `images.nginx.image` 读取
  4. 容器启动后 `docker exec publish-gateway nginx -t` 验证配置正确
- **业务规则**：
  - 必须用 `-p $NGINX_PORT:80`（宿主机端口:容器 80），不是反向
  - 必须先加入 `--network publish-net` 让网关能解析容器名
- **输出结果**：容器运行中 + Nginx 配置语法正确

#### F8: 网关重建

- **触发条件**：F7 第 1 步发现 `publish-gateway` 已存在
- **操作流程**：
  1. 读取现有容器的端口映射：`docker port publish-gateway 80/tcp`
  2. 与 config 中的 `nginx.port` 对比
  3. 若一致 → 跳过重建
  4. 若不一致 → `docker rm -f publish-gateway` 然后走 F7 第 2 步
- **业务规则**：
  - 重建会有 1-2 秒服务中断（容器停止到新容器启动）
  - 在执行前 AI 必须告知用户"将重建 publish-gateway 容器（短暂中断）"
- **输出结果**：网关运行在最新端口

#### F9: 防火墙配置

- **触发条件**：F7 创建新网关后（仅新创建时，不在重建时重复）
- **操作流程**：
  1. 检测 `firewall-cmd`（CentOS/RHEL）→ `sudo firewall-cmd --permanent --add-port=$NGINX_PORT/tcp && sudo firewall-cmd --reload`
  2. 检测 `ufw`（Ubuntu/Debian）→ `sudo ufw allow $NGINX_PORT/tcp`
  3. 都未安装 → 输出警告"请手动开放 $NGINX_PORT/tcp"，继续部署
- **业务规则**：
  - 必须是 `--permanent` 规则，reboot 后仍生效
  - 失败时**不终止部署**——只警告，让用户决定是否手动处理
- **输出结果**：端口在宿主机防火墙层可访问

#### F10: sudo 权限配置

- **触发位置**：`setup_server.sh` 的新 Step 9
- **操作流程**：
  1. 在 `/etc/sudoers.d/deploy` 写入：
     ```
     deploy ALL=(ALL) NOPASSWD: /bin/kill, /usr/bin/firewall-cmd, /usr/sbin/ufw
     ```
  2. 验证语法 `visudo -c`
  3. 设置权限 440
- **业务规则**：
  - 必须是白名单式（精确到具体命令），不能 `NOPASSWD: ALL`
  - 路径必须用绝对路径
  - 若 `setup_server.sh` 以非 root 运行则跳过此步
- **输出结果**：deploy 用户可免密执行白名单内的命令

### 3.3 交互说明

**唯一的人机交互点是 F3 询问流程**。其他步骤均自动执行。

询问流程的展示格式：

```
⚠️  端口冲突检测

配置的 Nginx 端口 8080 已被占用：
  进程：nginx (PID 1234)
  命令：nginx -g 'daemon off;'
  监听：0.0.0.0:8080

请选择处理方式：
  [A] 停止该服务后重试
      → 将执行: sudo kill 1234（需 sudo 权限）
  [B] 改用其他端口（自动探测 8081-8089）
      → 自动修改 ~/.publish/config.json
  [C] 取消本次部署
```

---

## 4. 数据需求

### 4.1 数据展示

部署过程中不展示数据，但有以下隐式数据流：

| 数据 | 来源 | 用途 |
|------|------|------|
| `nginx.port` | `~/.publish/config.json` | 决定预检哪个端口 |
| `images.nginx.image` | `~/.publish/config.json`（合并 defaults.json） | 决定网关镜像名 |
| `ss` 命令输出 | 服务器实时 | 决定是否冲突 |
| `docker port` 输出 | 服务器实时 | 决定是否需要重建 |
| `visudo -c` 输出 | 服务器实时 | 验证 sudoers 语法 |

### 4.2 数据操作

唯一的数据修改是 F5 中的 config 更新：

```json
// ~/.publish/config.json
{
  "nginx": {
    "port": 8081,  // ← 由 8080 改为 8081
    // 其他字段保持不变
  }
}
```

**操作要求**：
- 必须深合并，不能整文件覆盖
- 必须保留 `created_at` / `updated_at` 等元数据（如果有）
- 修改前应先备份（`cp config.json config.json.bak`）

### 4.3 数据校验规则

| 校验点 | 规则 | 失败处理 |
|--------|------|----------|
| `nginx.port` 取值 | 1024-65535 之间的数字 | 默认 8080 |
| 候选端口探测 | 8081-8089 必须在 1024-65535 | 范围内才探测 |
| 防火墙命令返回值 | exit 0 才算成功 | 非 0 → 警告但继续 |
| `visudo -c` 验证 | exit 0 才算成功 | 非 0 → 回滚并报错 |

---

## 5. 非功能需求

### 5.1 性能要求

- 端口预检（F1）总耗时 < 2 秒
- 备选端口探测（F5）总耗时 < 5 秒
- 网关创建（F7）总耗时 < 30 秒（含镜像拉取）
- 整个冲突解决流程（F3-F7）总耗时 < 1 分钟

### 5.2 兼容性要求

- **OS 支持**：CentOS/RHEL 7+、Ubuntu 18.04+、Debian 10+（与 `setup_server.sh` 一致）
- **Docker 版本**：Docker 20.10+（支持 `ss` 命令的 `-p` 选项）
- **Skill 兼容**：不破坏 V4.0/V4.1/V5.0 已部署应用（V4.0+ 的 `proxy_pass` 使用容器名，向后兼容）

### 5.3 安全要求

- **最小权限**：`sudoers.d/deploy` 必须是白名单，仅限 `kill`、`firewall-cmd`、`ufw` 三个命令
- **无明文密码**：sudoers 规则不包含 `PASSWD:`，仅 `NOPASSWD:`
- **审计日志**：sudo 执行会被 `/var/log/auth.log` 记录，可追溯
- **配置文件备份**：F5 修改 `config.json` 前必须备份，避免误改

---

## 6. 边缘情况与异常处理

| 场景 | 处理方式 |
|------|----------|
| 8080 被宿主机 nginx 占用 | F3 询问流程，提示用户选择 |
| 8080 被宿主机其他进程占用（如 java、python） | F3 询问流程 |
| 8080 被其他 Docker 容器占用 | F3 询问流程，告知用户是哪个容器 |
| 8080 被 publish-gateway 自身占用 | 静默通过（F2） |
| 8081-8089 全部被占用 | 提示用户手动指定其他端口，部署暂停 |
| 用户选择 A 后 kill 失败 | 尝试 `kill -9`；仍失败提示手动处理 |
| 用户无 sudo 权限（setup_server.sh 未执行 F10） | 提示"请先在服务器执行 setup_server.sh 增加 sudo 权限" |
| 防火墙工具都不存在 | 输出警告，继续部署（用户可能用云厂商安全组） |
| `docker run` 失败（其他原因） | 终止部署，保留原状态 |
| `visudo -c` 失败 | 回滚 sudoers 文件，提示用户手动检查 |
| `images.nginx.image` 未配置 | 使用 defaults.json 中的 `nginx:alpine` |
| `~/.publish/config.json` 不存在 | 提示用户先完成首次配置向导 |
| 服务器 SSH 连接断开 | 重试 3 次后报错退出 |

---

## 7. 验收标准

### 7.1 功能验收

- [ ] 在 8080 空闲的服务器上执行 `/publish`，第一次部署成功创建 `publish-gateway`，访问 URL 返回 200
- [ ] 在 8080 被外部进程占用的服务器上执行 `/publish`，AI 正确输出 F3 询问信息（包含 PID、命令、3 选项）
- [ ] 在 F3 状态下选择 A，进程被 kill，部署继续完成
- [ ] 在 F3 状态下选择 B，config.json 中 nginx.port 改为 8081，网关用 8081 创建
- [ ] 在 F3 状态下选择 C，部署立即退出，无任何文件被修改
- [ ] 在 publish-gateway 容器已存在但端口与 config 不一致时，部署自动重建网关
- [ ] 在 publish-gateway 容器已存在且端口与 config 一致时，部署跳过网关创建
- [ ] 在 8080 已被 publish-gateway 占用时，部署不触发询问（边界判断正确）
- [ ] setup_server.sh 执行 F10 后，deploy 用户可免密 kill 进程

### 7.2 体验验收

- [ ] 询问信息的格式清晰，包含进程名、PID、命令三要素
- [ ] 防火墙失败时，警告信息明确告知用户手动命令
- [ ] 端口修改后立即生效，无需重启 AI 工具
- [ ] 整个冲突解决流程对用户透明（用户看到的只是"端口冲突 → 选择 → 继续"）

### 7.3 文档验收

- [ ] `docs/configuration.md` 中 `nginx.port` 字段说明已更新（包含"修改后自动重建"提示）
- [ ] `docs/troubleshooting.md` 新增"8080 端口冲突"章节
- [ ] `skills/publish/deploy.md` 新增 4.5 章节（环境准备）完整覆盖 F1-F9
- [ ] `setup_server.sh` 的 Step 9 注释完整，包含回滚方法

---

## 8. 附录

### 8.1 决策变更记录

| 决策点 | 初始方案 | 最终方案 | 变更原因 |
|--------|----------|----------|----------|
| 网关创建位置 | 不动 setup_server.sh | 仍不动 setup_server.sh（仅加 sudo 配置） | 用户选择保留职责分离 |
| 备选端口探测 | 硬推荐 8081 | 自动探测 8081-8089 | 避免二次冲突 |
| sudo 配置 | 文档要求手动配置 | setup_server.sh Step 9 自动配置 | 提升自动化程度 |

### 8.2 相关文档

- `docs/specs/publish-skill-v5-open-source-plan.md` - V5.0 整体规划（本规范是其细化）
- `docs/history/postmortems/nginx-config-postmortem.md` - 历史 Nginx 配置问题复盘
- `skills/publish/deploy.md` - 部署主文档（本规范需修改）
- `setup_server.sh` - 服务器初始化脚本（本规范需修改 Step 9）

### 8.3 修订记录

| 版本 | 日期 | 修订人 | 修订内容 |
|------|------|--------|----------|
| 1.0 | 2026-07-06 | Claude (brainstorming+spec-designer) | 初稿 |
