# publish Skill

> AI 驱动的一键部署技能,让 vibecoding 开发的应用 30 秒内上线

`publish` 是一个**与平台无关**的 AI Skill,可以在 [Qoder](https://qoder.com/)、[Claude Code](https://claude.com/claude-code)、[Cursor](https://cursor.com/) 等多种 AI 编程工具中加载使用。它通过自然语言把 vibecoding 开发的应用自动部署到远程服务器,使用者不需要懂 Docker、Nginx、SSH 或 Linux。

本 README 面向**人类读者**(开发 / 贡献 / 评审者)。给 AI 看的指令在 [`SKILL.md`](./SKILL.md) 里——两者分工不同:README 讲"是什么、怎么用、怎么贡献",SKILL.md 讲"AI 怎么按步骤执行部署"。

---

## 它做什么

在 AI 工具中加载 Skill 后,输入 `/publish` 或说"帮我部署这个应用",AI 会自动完成 8 步流程:

1. **分析项目** — 语义理解代码,识别框架/入口/端口/数据库依赖
2. **修复部署障碍** — 按风险分级处理(端口写死、HTML 绝对路径、API 地址硬编码等)
3. **生成 Dockerfile** — 根据项目特征定制,支持容器内构建与本地构建降级两种策略
4. **打包上传** — 通过 SSH/SCP 推送到服务器
5. **远程构建** — 在服务器上 `docker build` 生成镜像
6. **启动容器** — 加入 `publish-net` 自定义网络,通过容器名 DNS 通信
7. **配置 Nginx** — 安全写入(SCP + tee,不破坏 bind mount inode)路径前缀 location
8. **健康检查** — 5 步验证,失败保留容器供排查

完成后返回一个可直接访问的 URL,例如 `http://your-server:8080/app/my-app/`。

---

## 仓库内的结构

```
skills/publish/
├── SKILL.md               # 给 AI 看的核心指令(YAML frontmatter + 8 步流程)
├── analyzers.md           # 项目分析模块(4 维度识别策略)
├── fixers.md              # 代码修复模块(5 类问题、风险分级)
├── dockerfiles.md         # Dockerfile 生成模块(构建策略 + 模板)
├── deploy.md              # 部署执行模块(SSH/SCP/容器/Nginx 全部命令)
├── .gitignore             # ignore 用户凭据与部署产物
├── config/
│   ├── defaults.json      # 三层配置的默认层
│   ├── server.json.example# 用户配置模板
│   ├── deploy_key.example # SSH 私钥模板
│   ├── known_hosts.example# 主机公钥模板
│   └── README.md
└── plugins/               # 5 类扩展插件
    ├── analyzers/         # 新增项目类型识别(Rust/Go/...)
    ├── fixers/            # 新增代码修复规则
    ├── dockerfiles/       # 新增 Dockerfile 策略
    ├── hooks/             # 部署生命周期钩子(Slack/CI/CD 通知)
    └── deploy-strategies/ # 替代部署方式(PM2/K8s/...)
```

各模块的详细职责见 [`SKILL.md`](./SKILL.md) 的链接。

---

## 配置文件体系

Skill 采用**三层合并**配置架构(优先级从低到高,后者覆盖前者):

```
skills/publish/config/defaults.json   ← 内置默认配置
        ↓ 覆盖
~/.publish/config.json                ← 用户级配置(首次运行向导生成)
        ↓ 覆盖
项目根/.publish.json                   ← 项目级配置(可选)
```

第一次运行 `/publish` 时,如果没有 `~/.publish/config.json`,Skill 会启动**交互式配置向导**,引导填写服务器 IP、SSH 凭据路径等信息。

---

## 安装方式(各 AI 工具)

```bash
# Qoder
cp -r skills/publish ~/.qoder/skills/publish

# Claude Code
cp -r skills/publish ~/.claude/skills/publish

# Cursor(需要把 SKILL.md 转成 .cursorrules,见文档)
```

完整说明见 [docs/multi-tool-support.md](../../docs/multi-tool-support.md)。

---

## 配套工具(本仓库根目录)

- `setup_server.sh` — 服务器端一次性初始化脚本(创建 deploy 用户、安装 Docker、配置 SSH 等)。用户在目标服务器上以 root 身份执行,与 Skill 配合使用。
- `publish.sh` — 通用 CLI 入口,提供 `list / stop / restart / logs / remove` 等部署后管理命令,不依赖 AI 工具。

---

## 贡献指南

- 修改任何核心模块前请阅读 [`SKILL.md`](./SKILL.md) 理解整体流程
- 扩展功能优先考虑 [plugins/](./plugins/) 中合适的类型,而不是直接修改核心模块
- 贡献规范详见 [CONTRIBUTING.md](../../CONTRIBUTING.md)

## License

Apache License 2.0
