#!/bin/bash
# ============================================================
# AI 应用发布能力 - 服务器环境初始化脚本
# 适用：CentOS/RHEL 7+ / Ubuntu 18.04+ / Debian 10+
# 功能：创建 deploy 用户、配置 SSH、Docker 权限、端口分配、日志限制
# ============================================================

set -eo pipefail

# ----------------------------------------------------------
# 全局变量
# ----------------------------------------------------------
SCRIPT_VERSION="1.0.0"
SCRIPT_DATE="2026-07-01"

# 颜色定义
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

# ----------------------------------------------------------
# 辅助函数
# ----------------------------------------------------------
print_banner() {
    echo -e "${CYAN}"
    echo "============================================================"
    echo "  AI 应用发布能力 - 服务器环境初始化脚本"
    echo "  版本: ${SCRIPT_VERSION}"
    echo "  日期: ${SCRIPT_DATE}"
    echo "============================================================"
    echo -e "${NC}"
}

info() {
    echo -e "${GREEN}[✓]${NC} $1"
}

error_msg() {
    echo -e "${RED}[✗]${NC} $1"
}

warn() {
    echo -e "${YELLOW}[!]${NC} $1"
}

step() {
    echo ""
    echo -e "${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo -e "  Step ${1}: ${2}"
    echo -e "${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
}

show_help() {
    echo "用法: $0 [选项]"
    echo ""
    echo "选项:"
    echo "  --pubkey "KEY"        指定 SSH 公钥（必需，或使用 --pubkey-file）"
    echo "  --pubkey-file FILE    从文件读取 SSH 公钥（必需，或使用 --pubkey）"
    echo "  --keep-users USERS    保留现有 SSH 用户（逗号分隔，如 devsu,root）"
    echo "  --rootless             启用 Docker Rootless 模式（可选，更安全）"
    echo "  --audit                启用操作审计日志（可选，记录部署操作）"
    echo "  -h, --help             显示此帮助信息"
    echo ""
    echo "示例:"
    echo "  $0 --pubkey "ssh-ed25519 AAAA..."  # 指定公钥（必需）"
    echo "  $0 --pubkey-file /path/to/id_ed25519.pub"
    echo "  $0 --pubkey-file ~/.ssh/id_ed25519.pub --keep-users devsu"
    echo "  $0 --pubkey-file ~/.ssh/id_ed25519.pub --rootless"
    echo "  $0 --pubkey-file ~/.ssh/id_ed25519.pub --audit"
}

# 错误陷阱
trap 'error_msg "脚本在第 ${LINENO} 行执行失败"; exit 1' ERR

# ----------------------------------------------------------
# 参数解析
# ----------------------------------------------------------
# 公钥必须通过 --pubkey 或 --pubkey-file 参数提供（不再内置默认公钥）

PUBKEY=""
PUBKEY_FILE=""
KEEP_USERS=""
ENABLE_ROOTLESS="false"
ENABLE_AUDIT="false"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --pubkey)
            PUBKEY="$2"
            shift 2
            ;;
        --pubkey-file)
            PUBKEY_FILE="$2"
            shift 2
            ;;
        --keep-users)
            KEEP_USERS="$2"
            shift 2
            ;;
        --rootless)
            ENABLE_ROOTLESS="true"
            shift
            ;;
        --audit)
            ENABLE_AUDIT="true"
            shift
            ;;
        -h|--help)
            show_help
            exit 0
            ;;
        *)
            error_msg "未知参数: $1"
            show_help
            exit 1
            ;;
    esac
done

# 从文件读取公钥（优先级最高）
if [[ -n "$PUBKEY_FILE" ]]; then
    if [[ -f "$PUBKEY_FILE" ]]; then
        PUBKEY=$(cat "$PUBKEY_FILE")
        info "已从文件读取公钥: $PUBKEY_FILE"
    else
        error_msg "公钥文件不存在: $PUBKEY_FILE"
        exit 1
    fi
fi

# 公钥必须通过 --pubkey 或 --pubkey-file 参数提供
if [[ -z "$PUBKEY" ]]; then
    error_msg "未提供 SSH 公钥。请使用 --pubkey 或 --pubkey-file 参数指定公钥。"
    echo ""
    echo "生成密钥对：ssh-keygen -t ed25519 -f ~/.ssh/publish_deploy_key -N \"\""
    echo ""
    show_help
    exit 1
fi

# ----------------------------------------------------------
# 前置检查
# ----------------------------------------------------------
print_banner
echo -e "${CYAN}========== 前置检查 ==========${NC}"

# 检查是否以 root 运行
if [[ $EUID -ne 0 ]]; then
    error_msg "此脚本必须以 root 用户运行"
    echo "  请使用: sudo $0"
    exit 1
fi
info "以 root 用户运行"

# 检查 Docker 是否已安装
if ! command -v docker &>/dev/null; then
    error_msg "Docker 未安装"
    echo ""
    echo "请先安装 Docker："
    echo "  CentOS/RHEL:  curl -fsSL https://get.docker.com | sh"
    echo "  Ubuntu/Debian: curl -fsSL https://get.docker.com | sh"
    echo ""
    exit 1
fi
DOCKER_VERSION=$(docker --version 2>/dev/null)
info "Docker 已安装: ${DOCKER_VERSION}"

# 检查 Docker 服务是否运行
if ! systemctl is-active --quiet docker 2>/dev/null; then
    warn "Docker 服务未运行，正在启动..."
    systemctl start docker
    systemctl enable docker
    info "Docker 服务已启动并设为开机自启"
else
    info "Docker 服务正在运行"
fi

# 检测操作系统类型
if [[ -f /etc/os-release ]]; then
    . /etc/os-release
    OS_ID="${ID:-unknown}"
    OS_PRETTY="${PRETTY_NAME:-$OS_ID}"
    info "检测到操作系统: ${OS_PRETTY}"
else
    error_msg "无法检测操作系统类型（/etc/os-release 不存在）"
    exit 1
fi

# 检测包管理器
PKG_MGR=""
if command -v dnf &>/dev/null; then
    PKG_MGR="dnf"
elif command -v yum &>/dev/null; then
    PKG_MGR="yum"
elif command -v apt-get &>/dev/null; then
    PKG_MGR="apt-get"
else
    warn "未检测到已知包管理器（yum/dnf/apt-get）"
fi
if [[ -n "$PKG_MGR" ]]; then
    info "包管理器: ${PKG_MGR}"
fi

# ============================================================
# Step 1: 创建 deploy 专用用户账户
# ============================================================
step 1 "创建 deploy 专用用户账户"

# 创建 deploy 组（如果不存在）
if ! getent group deploy &>/dev/null; then
    groupadd deploy
    info "已创建 deploy 组"
else
    info "deploy 组已存在"
fi

# 创建 deploy 用户
if id "deploy" &>/dev/null; then
    info "用户 deploy 已存在，跳过创建"
    # 确保 shell 为 /bin/bash
    CURRENT_SHELL=$(getent passwd deploy | cut -d: -f7)
    if [[ "$CURRENT_SHELL" != "/bin/bash" ]]; then
        usermod -s /bin/bash deploy
        info "已将 deploy 用户 shell 更改为 /bin/bash"
    fi
else
    useradd -m -g deploy -s /bin/bash deploy
    info "用户 deploy 创建成功（shell: /bin/bash）"
fi

# 禁止密码登录
passwd -l deploy &>/dev/null || true
info "deploy 用户密码已锁定（禁止密码登录）"

# 确保不在 wheel/sudo 组中
if id -nG deploy | grep -qwE 'wheel|sudo'; then
    warn "deploy 用户在 wheel/sudo 组中，正在移除..."
    gpasswd -d deploy wheel 2>/dev/null || true
    gpasswd -d deploy sudo 2>/dev/null || true
    info "已从 wheel/sudo 组中移除 deploy 用户"
else
    info "deploy 用户不在 wheel/sudo 组中（符合最小权限原则）"
fi

# ============================================================
# Step 2: 配置 SSH 密钥认证
# ============================================================
step 2 "配置 SSH 密钥认证"

SSH_HOME="/home/deploy/.ssh"
AUTH_KEYS="${SSH_HOME}/authorized_keys"

# 创建 .ssh 目录
if [[ ! -d "$SSH_HOME" ]]; then
    mkdir -p "$SSH_HOME"
    info "已创建 ${SSH_HOME}"
else
    info "${SSH_HOME} 已存在"
fi

# 写入公钥
echo "$PUBKEY" > "$AUTH_KEYS"
info "SSH 公钥已写入 ${AUTH_KEYS}"

# 设置权限和所有者
chmod 700 "$SSH_HOME"
chmod 600 "$AUTH_KEYS" 2>/dev/null || true
chown -R deploy:deploy "$SSH_HOME"
info ".ssh 目录权限: 700，authorized_keys 权限: 600"
info "所有者: deploy:deploy"

# ============================================================
# Step 3: 设置 Docker 权限
# ============================================================
step 3 "设置 Docker 权限"

# 确保 docker 组存在
if ! getent group docker &>/dev/null; then
    groupadd docker
    info "已创建 docker 组"
fi

# 根据是否启用 rootless 模式选择 Docker 权限配置方式
if [ "$ENABLE_ROOTLESS" = "true" ]; then
    info "配置 Docker Rootless 模式..."
    # 安装 rootless 依赖
    if [ "$PKG_MGR" = "apt-get" ]; then
        apt-get install -y uidmap dbus-user-session
    elif [ "$PKG_MGR" = "dnf" ] || [ "$PKG_MGR" = "yum" ]; then
        $PKG_MGR install -y shadow-utils
    else
        warn "未检测到已知包管理器，请手动安装 rootless 依赖（uidmap 或 shadow-utils）"
    fi
    # 切换到 deploy 用户安装 rootless docker
    su - deploy -c "dockerd-rootless-setuptool.sh install"
    su - deploy -c "systemctl --user enable docker"
    su - deploy -c "systemctl --user start docker"
    info "Docker Rootless 模式已启用（deploy 用户运行自己的 Docker daemon）"
    warn "注意：deploy 用户需重新登录后 rootless docker 才会生效"
    warn "注意：需启用 lingering 以确保用户服务在非登录时运行：loginctl enable-linger deploy"
    loginctl enable-linger deploy 2>/dev/null || warn "无法启用 linger，请手动执行：loginctl enable-linger deploy"
else
    # 当前逻辑：加入 docker 组
    if id -nG deploy | grep -qw docker; then
        info "deploy 用户已在 docker 组中"
    else
        usermod -aG docker deploy
        info "deploy 用户已加入 docker 组"
    fi

    # 验证
    if id deploy | grep -qw docker; then
        info "验证通过：deploy 用户已在 docker 组中"
    else
        error_msg "验证失败：deploy 用户不在 docker 组中"
        exit 1
    fi
    warn "注意：deploy 用户需重新登录后 docker 组权限才会生效"
fi

# ============================================================
# Step 4: 配置 SSH 安全基线
# ============================================================
step 4 "配置 SSH 安全基线"

SSHD_CONFIG="/etc/ssh/sshd_config"
SSHD_BACKUP="${SSHD_CONFIG}.bak.$(date +%Y%m%d%H%M%S)"

# 备份原始配置
cp "$SSHD_CONFIG" "$SSHD_BACKUP"
info "已备份 sshd_config 到 ${SSHD_BACKUP}"

# 设置 SSH 配置项的函数（幂等）
# 功能：检查配置项是否已存在，若值正确则跳过，否则更新或追加
set_sshd_config() {
    local key="$1"
    local value="$2"
    local config="$3"

    # 检查是否已存在且值正确
    if grep -qE "^\s*${key}\s+${value}\s*$" "$config"; then
        info "${key} ${value} 已存在且值正确，跳过"
        return 0
    fi

    # 删除所有已存在的该配置项（包括注释掉的同名行中未注释的）
    sed -i -E "/^\s*${key}\s/d" "$config"

    # 追加新配置
    echo "${key} ${value}" >> "$config"
    info "已设置 ${key} ${value}"
}

# 应用安全配置
# AllowUsers 逻辑：读取现有配置，追加 deploy 而非覆盖
EXISTING_ALLOW=$(grep -E "^\s*AllowUsers\s+" "$SSHD_CONFIG" | head -1 | awk '{print $2}')
if [[ -n "$EXISTING_ALLOW" ]]; then
    # 已有 AllowUsers 配置，追加 deploy（去重）
    if ! echo "$EXISTING_ALLOW" | grep -qw "deploy"; then
        ALLOW_VALUE="$EXISTING_ALLOW deploy"
    else
        ALLOW_VALUE="$EXISTING_ALLOW"
    fi
    # 追加 --keep-users 指定的用户
    if [[ -n "$KEEP_USERS" ]]; then
        for u in $(echo "$KEEP_USERS" | tr ',' ' '); do
            if ! echo "$ALLOW_VALUE" | grep -qw "$u"; then
                ALLOW_VALUE="$ALLOW_VALUE $u"
            fi
        done
    fi
    warn "检测到已有 AllowUsers 配置，将合并为：$ALLOW_VALUE"
else
    # 无现有 AllowUsers，创建新配置
    ALLOW_VALUE="deploy"
    if [[ -n "$KEEP_USERS" ]]; then
        for u in $(echo "$KEEP_USERS" | tr ',' ' '); do
            ALLOW_VALUE="$ALLOW_VALUE $u"
        done
    fi
    warn "将设置 AllowUsers：$ALLOW_VALUE"
fi
set_sshd_config "AllowUsers" "$ALLOW_VALUE" "$SSHD_CONFIG"
set_sshd_config "PermitRootLogin" "no" "$SSHD_CONFIG"
set_sshd_config "PasswordAuthentication" "no" "$SSHD_CONFIG"
set_sshd_config "PubkeyAuthentication" "yes" "$SSHD_CONFIG"
set_sshd_config "MaxAuthTries" "3" "$SSHD_CONFIG"

# 验证配置语法
if command -v sshd &>/dev/null; then
    if sshd -t 2>/dev/null; then
        info "sshd 配置语法验证通过"
    else
        error_msg "sshd 配置语法验证失败！正在恢复备份..."
        cp "$SSHD_BACKUP" "$SSHD_CONFIG"
        error_msg "已恢复原始配置，请手动检查 /etc/ssh/sshd_config"
        exit 1
    fi
else
    warn "无法找到 sshd 命令，跳过语法验证"
fi

# 重启 sshd 服务
SSHD_SERVICE="sshd"
if ! systemctl list-unit-files 2>/dev/null | grep -q "^sshd\.service"; then
    if systemctl list-unit-files 2>/dev/null | grep -q "^ssh\.service"; then
        SSHD_SERVICE="ssh"
    fi
fi
systemctl restart "$SSHD_SERVICE"
info "sshd 服务（${SSHD_SERVICE}）已重启"

# ============================================================
# 可选：配置操作审计日志
# ============================================================
if [ "$ENABLE_AUDIT" = "true" ]; then
    info "配置操作审计日志..."
    # 创建审计日志文件
    touch /var/log/deploy-audit.log
    chmod 640 /var/log/deploy-audit.log
    chown root:deploy /var/log/deploy-audit.log
    
    # 配置 SSH ForceCommand 记录（可选）
    # 在 authorized_keys 中添加 command= 选项需要用户自行配置
    info "审计日志已启用：/var/log/deploy-audit.log"
    info "如需 SSH 命令记录，在 authorized_keys 中添加: command=\"/usr/local/bin/deploy-audit-wrapper.sh\""
fi

# ============================================================
# Step 5: 创建部署目录结构
# ============================================================
step 5 "创建部署目录结构"

DEPLOY_APPS="/home/deploy/apps"

if [[ ! -d "$DEPLOY_APPS" ]]; then
    mkdir -p "$DEPLOY_APPS"
    info "已创建部署目录 ${DEPLOY_APPS}"
else
    info "部署目录 ${DEPLOY_APPS} 已存在"
fi

chown deploy:deploy "$DEPLOY_APPS"
chmod 755 "$DEPLOY_APPS"
info "所有者: deploy:deploy，权限: 755"

# ============================================================
# Step 6: 设置防火墙规则
# ============================================================
step 6 "设置防火墙规则"

PORT_RANGE="31001-39999"
SSH_PORT="22"

if command -v firewall-cmd &>/dev/null && systemctl is-active --quiet firewalld 2>/dev/null; then
    # ===== firewalld (CentOS/RHEL) =====
    info "检测到 firewalld，正在配置规则..."

    # 开放 SSH 端口
    firewall-cmd --permanent --add-port=${SSH_PORT}/tcp
    info "已开放端口 ${SSH_PORT}/tcp"

    # 开放应用端口范围
    firewall-cmd --permanent --add-port=${PORT_RANGE}/tcp
    info "已开放端口范围 ${PORT_RANGE}/tcp"

    # 重载防火墙
    firewall-cmd --reload
    info "firewalld 规则已重载"

    # 验证
    firewall-cmd --list-ports

elif command -v ufw &>/dev/null; then
    # ===== ufw (Ubuntu/Debian) =====
    info "检测到 ufw，正在配置规则..."

    # 确保 ufw 已启用
    if ! ufw status | grep -q "Status: active"; then
        warn "ufw 未激活，正在启用..."
        echo "y" | ufw enable
    fi

    # 开放 SSH 端口
    ufw allow ${SSH_PORT}/tcp
    info "已开放端口 ${SSH_PORT}/tcp"

    # 开放应用端口范围
    ufw allow ${PORT_RANGE%-*}:${PORT_RANGE#*-}/tcp
    info "已开放端口范围 ${PORT_RANGE}/tcp"

    # 重载
    ufw reload
    info "ufw 规则已重载"

    # 验证
    ufw status

else
    # ===== 未检测到防火墙 =====
    warn "未检测到 firewalld 或 ufw，请手动配置防火墙规则："
    echo "  需要开放的端口："
    echo "    - ${SSH_PORT}/tcp (SSH)"
    echo "    - ${PORT_RANGE}/tcp (应用端口范围)"
    echo ""
    echo "  手动配置示例："
    echo "    firewalld: firewall-cmd --permanent --add-port=${PORT_RANGE}/tcp && firewall-cmd --reload"
    echo "    ufw:       ufw allow ${PORT_RANGE%-*}:${PORT_RANGE#*-}/tcp"
fi

# ============================================================
# Step 7: 创建原子性端口分配脚本
# ============================================================
step 7 "创建原子性端口分配脚本"

ALLOC_SCRIPT="/home/deploy/allocate_port.sh"
LOCK_FILE="/tmp/port_alloc.lock"

# 检查 flock 是否可用
if ! command -v flock &>/dev/null; then
    warn "flock 命令未找到，端口分配脚本可能无法正常工作"
    warn "请确保 util-linux 包已安装"
fi

# 创建端口分配脚本（使用 quoted heredoc 防止变量展开）
cat > "$ALLOC_SCRIPT" <<'PORT_SCRIPT'
#!/bin/bash
# ============================================================
# 原子性端口分配脚本
# 使用 flock 文件锁保证并发安全
# 端口范围：31001-39999
# 分配策略：查询 docker ps 已用端口，返回最小可用端口
# ============================================================
(
  flock -x 200
  USED=$(docker ps --format '{{.Ports}}' | sed -n 's/.*0\.0\.0\.0:\([0-9]*\).*/\1/p')
  for p in $(seq 31001 39999); do
    if ! echo "$USED" | grep -qw "$p"; then
      echo "$p"
      exit 0
    fi
  done
  exit 1
) 200>/tmp/port_alloc.lock
PORT_SCRIPT

# 设置权限和所有者
chmod 755 "$ALLOC_SCRIPT"
chown deploy:deploy "$ALLOC_SCRIPT"
info "端口分配脚本已创建: ${ALLOC_SCRIPT}"
info "权限: 755，所有者: deploy:deploy"
info "锁文件: ${LOCK_FILE}（运行时自动创建）"
info "端口范围: 31001-39999，策略: 分配最小可用端口"

# ============================================================
# Step 8: 配置 Docker 日志限制
# ============================================================
step 8 "配置 Docker 日志限制"

DAEMON_JSON="/etc/docker/daemon.json"

# 确保 /etc/docker 目录存在
mkdir -p /etc/docker

# 创建或更新 daemon.json
if [[ -f "$DAEMON_JSON" ]]; then
    # 备份现有配置
    DAEMON_BAK="${DAEMON_JSON}.bak.$(date +%Y%m%d%H%M%S)"
    cp "$DAEMON_JSON" "$DAEMON_BAK"
    info "已备份原有 daemon.json 到 ${DAEMON_BAK}"

    # 尝试用 jq 合并配置
    if command -v jq &>/dev/null; then
        jq '.["log-driver"]="json-file" | .["log-opts"]["max-size"]="10m" | .["log-opts"]["max-file"]="3"' \
            "$DAEMON_JSON" > "${DAEMON_JSON}.tmp"
        mv "${DAEMON_JSON}.tmp" "$DAEMON_JSON"
        info "已通过 jq 合并日志配置到 daemon.json"
    else
        # 无 jq，使用覆盖方式（已备份原文件）
        warn "jq 未安装，使用覆盖方式更新配置（原文件已备份）"
        cat > "$DAEMON_JSON" <<'DAEMON_EOF'
{
  "log-driver": "json-file",
  "log-opts": {
    "max-size": "10m",
    "max-file": "3"
  }
}
DAEMON_EOF
        info "已写入新的 daemon.json"
    fi
else
    # 创建新配置
    cat > "$DAEMON_JSON" <<'DAEMON_EOF'
{
  "log-driver": "json-file",
  "log-opts": {
    "max-size": "10m",
    "max-file": "3"
  }
}
DAEMON_EOF
    info "已创建 /etc/docker/daemon.json"
fi

# 验证 JSON 格式
if command -v jq &>/dev/null; then
    if jq empty "$DAEMON_JSON" 2>/dev/null; then
        info "daemon.json 格式验证通过"
    else
        error_msg "daemon.json 格式验证失败！"
        exit 1
    fi
else
    warn "jq 未安装，跳过 JSON 格式验证"
fi

# 重启 Docker 服务
warn "重启 Docker 服务可能短暂影响运行中的容器"
systemctl restart docker
info "Docker 服务已重启"

# 验证日志配置
if docker info 2>/dev/null | grep -q "json-file"; then
    info "验证：Docker 日志驱动已设置为 json-file"
else
    warn "无法确认日志驱动设置，请手动检查: docker info | grep 'Logging Driver'"
fi

# ----------------------------------------------------------
# 配置 cron 定时清理无引用镜像
# ----------------------------------------------------------
echo ""
echo -e "${CYAN}--- 配置 cron 定时清理任务 ---${NC}"

CRON_JOB="0 3 * * * /usr/bin/docker image prune -f --filter 'until=168h'"

if ! command -v crontab &>/dev/null; then
    warn "crontab 命令未找到"
    if [[ -n "$PKG_MGR" ]]; then
        case "$OS_ID" in
            centos|rhel|rocky|almalinux|fedora)
                warn "请安装 cronie: ${PKG_MGR} install -y cronie"
                ;;
            ubuntu|debian)
                warn "请安装 cron: ${PKG_MGR} install -y cron"
                ;;
            *)
                warn "请安装 cron 服务后手动添加定时任务"
                ;;
        esac
    fi
    warn "手动添加 cron 任务: ${CRON_JOB}"
else
    # 确保 cron 服务运行
    CRON_SERVICE="cron"
    if ! systemctl is-active --quiet cron 2>/dev/null; then
        if systemctl is-active --quiet crond 2>/dev/null; then
            CRON_SERVICE="crond"
        fi
    fi
    systemctl enable "$CRON_SERVICE" 2>/dev/null || systemctl enable crond 2>/dev/null || true
    systemctl start "$CRON_SERVICE" 2>/dev/null || systemctl start crond 2>/dev/null || true

    # 添加 cron 任务（幂等：先移除已有的同名任务再添加）
    # 注意：crontab -l 在无 crontab 时返回非零，需 || true 防止 set -e 退出
    ( crontab -l 2>/dev/null | grep -vF "docker image prune" || true ; echo "$CRON_JOB" ) | crontab -
    info "已配置 cron 定时任务：每天凌晨 3 点清理超过 7 天的无引用镜像"
    info "任务内容: ${CRON_JOB}"
fi

# ============================================================
# 完成总结
# ============================================================
echo ""
echo -e "${GREEN}============================================================${NC}"
echo -e "${GREEN}              所有配置步骤已完成！${NC}"
echo -e "${GREEN}============================================================${NC}"
echo ""
echo -e "${YELLOW}【后续操作建议】${NC}"
echo "  1. 重新登录 deploy 用户使 docker 组权限生效："
echo "       su - deploy"
echo "       docker ps  # 验证 docker 可用"
echo ""
echo "  2. 验证 SSH 密钥登录（在本地机器执行）："
echo "       ssh -i <private_key> deploy@<server_ip>"
echo ""
echo "  3. 验证端口分配脚本："
echo "       su - deploy -c '/home/deploy/allocate_port.sh'"
echo ""
echo "  4. 验证防火墙规则："
echo "       firewalld: firewall-cmd --list-ports"
echo "       ufw:       ufw status"
echo ""
echo -e "${YELLOW}【重要提醒】${NC}"
echo "  - SSH 已配置为仅允许 deploy 用户密钥登录（禁用密码和 root 登录）"
echo "  - 请确保 deploy 的 SSH 公钥已正确配置，否则将无法远程登录！"
echo "  - 端口范围 31001-39999 已开放，用于应用端口模式访问"
echo ""
echo -e "${YELLOW}【安全建议】${NC}"
echo "  - 公网服务器建议使用 --rootless 选项安装 Docker Rootless 模式"
echo "  - 容器启动时已配置资源限制（--memory=512m --cpus=1.0）"
echo "  - 已配置日志限制（max-size=10m, max-file=3）"
echo "  - 建议在 Nginx 网关配置 HTTPS 和访问认证"
echo ""

# ============================================================
# 使用说明（文档）
# ============================================================
# 
# 【脚本使用方法】
#   chmod +x setup_server.sh
#   
#   方式一：通过参数传入公钥（必需）
#     ./setup_server.sh --pubkey "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAI..."
#   
#   方式二：通过文件传入公钥（必需）
#     ./setup_server.sh --pubkey-file /path/to/id_ed25519.pub
#   
#   查看帮助
#     ./setup_server.sh --help
#
#   公网环境推荐（启用 Docker Rootless 模式）
#     ./setup_server.sh --pubkey-file ~/.ssh/id_ed25519.pub --rootless
#
# 【前置条件】
#   1. 以 root 用户运行（sudo ./setup_server.sh）
#   2. Docker 已安装并可正常运行（docker info 无报错）
#   3. 操作系统：CentOS/RHEL 7+ 或 Ubuntu 18.04+ 或 Debian 10+
#   4. 系统已安装基本工具：useradd, sed, grep, systemctl
#   5. 建议安装 jq（用于合并 Docker daemon.json 配置，未安装时自动降级为覆盖模式）
#
# 【各步骤说明】
#   Step 1: 创建 deploy 用户
#     - 用户名 deploy，shell /bin/bash
#     - 禁止密码登录（passwd -l）
#     - 不加入 wheel/sudo 组（最小权限原则）
#     - 如用户已存在则跳过创建，仅确保配置正确
#
#   Step 2: 配置 SSH 密钥认证
#     - 创建 /home/deploy/.ssh 目录（权限 700）
#     - 写入公钥到 authorized_keys（权限 600）
#     - 所有者设为 deploy:deploy
#     - 必须通过 --pubkey 或 --pubkey-file 参数提供公钥
#
#   Step 3: 设置 Docker 权限
#     - 默认模式：将 deploy 用户加入 docker 组
#     - Rootless 模式（--rootless）：deploy 用户运行独立 Docker daemon
#       · 安装 uidmap/dbus-user-session（Ubuntu）或 shadow-utils（CentOS）
#       · 通过 dockerd-rootless-setuptool.sh 安装 rootless docker
#       · 启用 linger 确保用户服务在非登录时运行
#     - 验证组成员身份（默认模式）
#     - 注意：需重新登录 deploy 用户使权限生效
#
#   Step 4: 配置 SSH 安全基线
#     - AllowUsers deploy（保留现有用户，追加 deploy）
#     - PermitRootLogin no（禁止 root SSH 登录）
#     - PasswordAuthentication no（禁用密码认证）
#     - PubkeyAuthentication yes（启用密钥认证）
#     - MaxAuthTries 3（限制最大认证尝试次数）
#     - 不覆盖已有配置，采用检查后追加/更新方式
#     - 修改前自动备份 sshd_config
#     - 修改后验证语法再重启服务
#
#   Step 5: 创建部署目录结构
#     - /home/deploy/apps（部署目录）
#     - 所有者 deploy:deploy，权限 755
#
#   Step 6: 设置防火墙规则
#     - 自动检测 firewalld（CentOS/RHEL）或 ufw（Ubuntu/Debian）
#     - 开放端口范围 31001-39999/tcp（应用端口）
#     - 开放端口 22/tcp（SSH）
#     - 两者都未安装时输出手动配置提示
#
#   Step 7: 创建原子性端口分配脚本
#     - 脚本路径：/home/deploy/allocate_port.sh
#     - 使用 flock 文件锁（/tmp/port_alloc.lock）保证原子性
#     - 端口范围 31001-39999
#     - 查询 docker ps 已用端口，分配最小可用端口
#     - 使用 sed 替代 grep -oP 保证跨平台兼容性
#     - 脚本权限 755，所有者 deploy:deploy
#     - 注意：Docker --format 参数使用 {{.Ports}} Go 模板语法
#
#   Step 8: 配置 Docker 日志限制
#     - 创建/更新 /etc/docker/daemon.json
#     - log-driver: json-file
#     - log-opts: max-size=10m, max-file=3
#     - 已有配置时先备份再合并（需 jq，无 jq 则覆盖）
#     - 重启 Docker 服务使配置生效
#     - 配置 cron 定时清理：每天凌晨 3 点清理超过 7 天的无引用镜像
#       cron 任务：0 3 * * * /usr/bin/docker image prune -f --filter 'until=168h'
#
# 【注意事项】
#   1. 执行后需重新登录 deploy 用户使 docker 组权限生效
#   2. SSH 安全配置将限制可 SSH 登录的用户，root 直接登录被禁止
#   3. PasswordAuthentication 设为 no，确保在配置公钥前不要断开现有 SSH 连接
#   4. 如需保留现有用户（如 devsu），请使用 --keep-users 参数
#   5. Docker 服务重启可能短暂影响正在运行的容器
#   6. cron 任务以 root 身份运行（需要 docker 权限）
#   7. 脚本支持幂等执行，可重复运行不会出错
#   8. 每次修改 sshd_config 和 daemon.json 前都会自动备份
#   9. 容器安全限制已默认启用（在 deploy.md 的容器启动命令中配置）：
#        --pids-limit=100      （进程数限制）
#        --security-opt no-new-privileges  （禁止权限提升）
#        --cap-drop ALL        （移除所有 Linux capabilities）
#  10. 如需 Docker Rootless 模式（更安全），使用 --rootless 参数
#
# 【回滚方法】
#   如需回滚配置，请按以下步骤操作：
#
#   1. 删除 deploy 用户及目录：
#        userdel -r deploy
#
#   2. 恢复 sshd_config：
#        # 查找备份文件
#        ls /etc/ssh/sshd_config.bak.*
#        # 恢复（选择最近的备份）
#        cp /etc/ssh/sshd_config.bak.YYYYMMDDHHMMSS /etc/ssh/sshd_config
#        systemctl restart sshd
#
#   3. 移除防火墙规则：
#        # firewalld:
#        firewall-cmd --permanent --remove-port=31001-39999/tcp
#        firewall-cmd --reload
#        # ufw:
#        ufw delete allow 31001:39999/tcp
#
#   4. 恢复 Docker 配置：
#        # 查找备份文件
#        ls /etc/docker/daemon.json.bak.*
#        # 恢复（选择最近的备份）
#        cp /etc/docker/daemon.json.bak.YYYYMMDDHHMMSS /etc/docker/daemon.json
#        systemctl restart docker
#
#   5. 删除端口分配脚本：
#        rm -f /home/deploy/allocate_port.sh
#        rm -f /tmp/port_alloc.lock
#
#   6. 移除 cron 定时任务：
#        crontab -l | grep -v 'docker image prune' | crontab -
#
#   7. 重启相关服务：
#        systemctl restart sshd docker
#
# ============================================================
