# Skills

本目录包含**与 AI 工具平台无关**的 Skills。每个 Skill 是一个独立的、可在多种 AI 工具(Qoder、Claude Code、Cursor 等)中加载的指令包。

## 现有 Skills

| 名称 | 用途 | 文档 |
|------|------|------|
| [publish](./publish/) | 一键把 vibecoding 开发的应用部署到远程服务器 | [README](./publish/README.md) · [SKILL.md](./publish/SKILL.md) |

## 添加新 Skill

1. 在 `skills/<name>/` 下创建新目录
2. 创建 `SKILL.md`,带 YAML frontmatter:
   ```markdown
   ---
   name: <skill-name>
   description: <一段话描述,告诉 AI 在什么场景下使用本 Skill>
   ---

   # Skill 标题
   ...
   ```
3. 在本 README 的"现有 Skills"表格里补一行
4. 如需被多种 AI 工具识别,确保 frontmatter 的 `name` / `description` 字段符合各工具的规范(目前 Qoder / Claude Code 兼容)

## 与 AI 工具的对应关系

| AI 工具 | 安装目录 | 加载方式 |
|---------|---------|---------|
| Qoder | `~/.qoder/skills/<name>/` | `cp -r skills/<name> ~/.qoder/skills/` |
| Claude Code | `~/.claude/skills/<name>/` | `cp -r skills/<name> ~/.claude/skills/` |
| Cursor | 项目根 `.cursorrules` | 参见 [docs/multi-tool-support.md](../docs/multi-tool-support.md) |

详细的多工具适配方案见 [docs/multi-tool-support.md](../docs/multi-tool-support.md)。
