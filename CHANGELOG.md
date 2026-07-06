# Changelog

## [Unreleased]
### Changed
- Skill 抽离 `.qoder/`,放到 `skills/publish/`,与平台无关(可同时用于 Qoder / Claude Code / Cursor)
- 历史文档从根目录迁入 `docs/specs/` 和 `docs/history/{research,proposals,postmortems}/`,正式入仓
- 安装命令中的源路径从 `.qoder/skills/publish` 简化为 `skills/publish`
- 新增 `skills/README.md`(多 Skill 容器索引)、`skills/publish/README.md`(人类可读概览)、`skills/publish/plugins/README.md`(插件索引)
- `.gitignore` 精简:删除整行 `.qoder/` ignore,删除 8 份历史文档的逐项 ignore;新增 `.claude/` ignore(本地权限配置不入仓)

### Removed
- 删除 `.qoder/` 目录
- `.qoder/specs/Publish_Skill_开源化全景规划_539d167d.md` 改名迁至 `docs/specs/publish-skill-v5-open-source-plan.md`

## [5.0.0] - 2026-07-06
### Added
- 开源化改造：移除所有内网专用配置
- 三层配置合并架构（defaults.json → 用户配置 → 项目配置）
- 交互式配置向导（首次运行引导用户配置服务器）
- Docker 安全加固（--rootless 选项、容器安全限制）
- Nginx 网关安全增强（HTTPS、Basic Auth、限流）
- 插件化架构（analyzers/fixers/dockerfiles/hooks/deploy-strategies）
- 镜像引用通用化（从 config 读取，默认 Docker Hub）

### Changed
- SSH 认证从内嵌密钥改为用户自配置
- Dockerfile 模板基础镜像从私有仓库改为可配置
- config/server.json 重构为分层结构

### Removed
- 移除内嵌 SSH 私钥（deploy_key）
- 移除内嵌 known_hosts
- 移除硬编码服务器 IP 和私有仓库地址
- 移除 setup_server.sh 中的硬编码公钥

## [4.2.0] - 2026-07-02
### Added
- 本地构建降级策略（node 镜像不可用时自动降级）
- 镜像可用性预检查

## [4.1.0] - 2026-07-01
### Added
- 自定义 Docker 网络（publish-net）
- Bind Mount 安全修改机制（tee）
- 5 步配置验证
- Nginx 双路径覆盖

## [4.0.0] - 2026-07-01
### Added
- Nginx 统一入口（8080 端口）
- 路径前缀转发
- 路径前缀注入（basePath/APP_PREFIX）

## [3.0.0] - 2026-06-30
### Added
- AI Skill 做智能判断 + SSH 直连
- 六模块架构
- 零配置认证
