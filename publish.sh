#!/bin/bash
# Publish Skill - 通用 CLI 入口
# 用法: ./publish.sh [deploy|list|stop|restart|logs|remove]
# 此脚本提供基本的部署管理功能，不依赖 AI 工具
# 完整的 AI 智能分析功能需要配合 Qoder/Claude Code 使用

CONFIG_FILE="${PUBLISH_CONFIG:-$HOME/.publish/config.json}"

if [ ! -f "$CONFIG_FILE" ]; then
    echo "Error: 配置文件不存在: $CONFIG_FILE"
    echo "请先在 AI 工具中运行 /publish 进行首次配置"
    exit 1
fi

# 读取配置
HOST=$(python3 -c "import json; print(json.load(open('$CONFIG_FILE'))['server']['host'])" 2>/dev/null || echo "")
USER=$(python3 -c "import json; print(json.load(open('$CONFIG_FILE'))['server']['user'])" 2>/dev/null || echo "deploy")
KEY=$(python3 -c "import json; print(json.load(open('$CONFIG_FILE'))['server']['ssh_key_path'])" 2>/dev/null || echo "~/.ssh/publish_deploy_key")

if [ -z "$HOST" ]; then
    echo "Error: 服务器地址未配置"
    exit 1
fi

SSH_CMD="ssh -i $KEY -o StrictHostKeyChecking=no $USER@$HOST"

case "$1" in
    list)
        $SSH_CMD "docker ps --filter 'name=app-' --format 'table .Names\t.Ports\t.Status'"
        ;;
    stop)
        $SSH_CMD "docker stop $2"
        ;;
    restart)
        $SSH_CMD "docker restart $2"
        ;;
    logs)
        $SSH_CMD "docker logs --tail 100 $2"
        ;;
    remove)
        $SSH_CMD "docker stop $2 && docker rm $2"
        ;;
    *)
        echo "Publish Skill CLI"
        echo "用法: $0 {list|stop|restart|logs|remove} [app_name]"
        echo ""
        echo "完整部署功能（项目分析、Dockerfile 生成等）请使用 AI 工具："
        echo "  Qoder: /publish"
        echo "  Claude Code: /publish"
        exit 1
        ;;
esac
