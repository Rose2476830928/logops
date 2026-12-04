#!/usr/bin/env bash
# check.sh —— 巡检：磁盘 / 内存 / 容器 / 端口 四项判定，全部跑完再退出
#
# 退出码：0 全部正常 / 1 有告警（或依赖、环境不满足）/ 2 参数错误
# 告警日志：data/logs/alert.log，一行一条，格式 "ISO时间 [类型] 实测 x 阈值 y"
# 设计取舍见 docs/PROJECT_SPEC.md 第 12 章（D-10 已 ACCEPTED，2026-12-04）。
set -euo pipefail
cd "$(dirname "$0")"

# cron 的 PATH 通常只有 /usr/bin:/bin，而 docker 常在 /usr/local/bin；
# 仅在 PATH 缺失时给默认值，已有 PATH 只做追加，不覆盖用户在跑的环境
PATH="${PATH:-/usr/local/bin:/usr/bin:/bin}:/usr/local/bin:/usr/sbin:/sbin"
export PATH

REPO_ROOT="$(pwd)"
ENV_FILE="$REPO_ROOT/.env"
LOG_DIR="$REPO_ROOT/data/logs"
ALERT_LOG="$LOG_DIR/alert.log"

# 默认值只在 .env 缺字段时生效；出现降级必须打印 [WARN]，不能悄悄当成正常
WEB_PORT=8080
WEB_INNER_PORT=8080
WEB_SERVICE=web
DISK_THRESHOLD=80
MEM_THRESHOLD=90

ALERT=0   # 0 正常 / 1 已告警。不用 ((ALERT++))：set -e 下后缀自增返回旧值 0 时退出码为 1，会中断脚本
OKS=0     # 真正测到的项数
SKIPS=0   # 测不了的项数；结论里必须与实际相符，跳过项不能算进"正常"
DAEMON_OK=""  # 缓存 docker info 的结果：Windows Docker Desktop 上单次约 20s，不能调两遍

log()  { printf '[%s] %s\n' "$(date +%T)" "$*"; }
warn() { printf '[WARN] %s\n' "$*" >&2; }
die()  { printf '[ERROR] %s: %s\n' "$1" "${2:-}" >&2; exit 1; }

usage() {
    cat <<'EOF'
用法: ./check.sh

无参数运行。依次判定磁盘、内存、容器、端口四项；任一告警退出 1。
告警追加写入 data/logs/alert.log，格式 "ISO时间 [类型] 实测 x 阈值 y"。
退出码: 0 全部正常 / 1 有告警或依赖缺失 / 2 参数错误

  -h, --help   显示本帮助并退出
EOF
}

# .env 的值可能含 =（密码），所以取第一个 = 之后的所有内容
env_get() {
    local key="$1" def="$2" val
    val="$(awk -F= -v k="$key" '$1 == k { sub(/^[^=]*=/, ""); print; exit }' "$ENV_FILE" 2>/dev/null || true)"
    if [[ -z "$val" ]]; then
        printf '%s' "$def"
    else
        printf '%s' "$val"
    fi
}

load_env() {
    if [[ ! -f "$ENV_FILE" ]]; then
        warn "未找到 .env，全部使用默认值（请先执行 ./init.sh）"
        return 0
    fi
    WEB_PORT="$(env_get WEB_PORT "$WEB_PORT")"
    WEB_INNER_PORT="$(env_get WEB_INNER_PORT "$WEB_INNER_PORT")"
    WEB_SERVICE="$(env_get WEB_SERVICE "$WEB_SERVICE")"
    DISK_THRESHOLD="$(env_get DISK_THRESHOLD "$DISK_THRESHOLD")"
    MEM_THRESHOLD="$(env_get MEM_THRESHOLD "$MEM_THRESHOLD")"

    # 阈值必须是整数：写成 80% 或空值会让 -gt 直接报错退出，巡检就失去意义了
    local k
    for k in DISK_THRESHOLD MEM_THRESHOLD; do
        [[ "${!k}" =~ ^[0-9]+$ ]] || die "读取" "$k 不是整数：${!k}（.env 请写 80 这样的纯数字）"
    done
}

# 告警既写 stderr 也写 alert.log；写日志失败只警告，不改变判定结论
record_alert() {
    local kind="$1" actual="$2" limit="$3" line
    ALERT=1
    line="$(date -Is 2>/dev/null || date) [${kind}] 实测 ${actual} 阈值 ${limit}"
    printf '[ALERT] %s\n' "$line" >&2
    if mkdir -p "$LOG_DIR" 2>/dev/null && printf '%s\n' "$line" >> "$ALERT_LOG" 2>/dev/null; then
        return 0
    fi
    warn "告警日志写入失败: $ALERT_LOG"
    return 0
}

ok_line() { OKS=$((OKS + 1)); printf '[OK]   %-6s %s\n' "$1" "$2"; }
skip_line() { SKIPS=$((SKIPS + 1)); warn "$1"; }

# docker info 在 Windows Docker Desktop 上单次约 20s，两次调用能占掉巡检一半时间
daemon_ok() {
    if [[ -z "$DAEMON_OK" ]]; then
        if docker info >/dev/null 2>&1; then DAEMON_OK=1; else DAEMON_OK=0; fi
    fi
    [[ "$DAEMON_OK" == "1" ]]
}

# ---- 1 磁盘 ----
# 判仓库所在分区，不判根分区：仓库放在 /home、数据盘或 WSL 的 /mnt/c 时，
# `df -P /` 看的是另一块盘。实测 WSL 下 / 使用 1%、仓库所在 /mnt/c 使用 91%，
# 原实现会把"日志盘快满"报成正常（漏报比误报更难发现）。
check_disk() {
    local pct mnt
    if ! command -v df >/dev/null 2>&1; then
        skip_line "缺少 df，跳过磁盘判定（本次不构成告警）"
        return 0
    fi
    pct="$(df -P "$REPO_ROOT" 2>/dev/null | awk 'NR == 2 { gsub(/%/, "", $5); print $5 }' || true)"
    mnt="$(df -P "$REPO_ROOT" 2>/dev/null | awk 'NR == 2 { print $6 }' || true)"
    mnt="${mnt:-?}"
    if [[ ! "$pct" =~ ^[0-9]+$ ]]; then
        skip_line "df 输出无法解析，跳过磁盘判定：$(df -P "$REPO_ROOT" 2>/dev/null | sed -n '2p')"
        return 0
    fi
    if [[ "$pct" -gt "$DISK_THRESHOLD" ]]; then
        record_alert "磁盘" "${pct}%" "${DISK_THRESHOLD}%"
    else
        ok_line "磁盘" "${mnt} 使用 ${pct}%（阈值 ${DISK_THRESHOLD}%，严格大于才告警）"
    fi
}

# ---- 2 内存 ----
check_mem() {
    local pct=""
    if command -v free >/dev/null 2>&1; then
        pct="$(free 2>/dev/null | awk '/^Mem:/ { printf "%d", $3 / $2 * 100 }' || true)"
    elif [[ -r /proc/meminfo ]]; then
        # 没有 free 时用 MemAvailable 兜底，口径与 free 的 used 略有差异，报告里要写清。
        # 必须要求 MemAvailable 真的存在：MSYS(Git Bash) 的 /proc/meminfo 只有 MemFree，
        # 缺这一行时 awk 会算成 (t-0)/t = 100%，把 Windows 报成内存打满（见 DEV-006）
        pct="$(awk '
            /^MemTotal:/     { t = $2 }
            /^MemAvailable:/ { a = $2; has = 1 }
            END { if (t > 0 && has) printf "%d", (t - a) / t * 100 }
        ' /proc/meminfo 2>/dev/null || true)"
    fi
    if [[ ! "$pct" =~ ^[0-9]+$ ]]; then
        skip_line "内存占用实测失败（无 free，且 /proc/meminfo 缺 MemAvailable；Windows Git Bash 即此情况），本项跳过"
        return 0
    fi
    if [[ "$pct" -gt "$MEM_THRESHOLD" ]]; then
        record_alert "内存" "${pct}%" "${MEM_THRESHOLD}%"
    else
        ok_line "内存" "使用 ${pct}%（阈值 ${MEM_THRESHOLD}%）"
    fi
}

# ---- 3 容器 ----
# 只认 service 名，不认容器名：compose 生成的容器名是 <project>-<service>-<idx>（DEV-005）
check_container() {
    local state
    if ! command -v docker >/dev/null 2>&1; then
        die "依赖" "缺少命令: docker"
    fi
    if ! daemon_ok; then
        die "环境" "docker 守护进程不可连（先启动 Docker Desktop 或 sudo systemctl start docker）"
    fi
    state="$(docker compose ps --all --format '{{.Service}} {{.State}}' 2>/dev/null \
        | awk -v s="$WEB_SERVICE" '$1 == s { print $2; exit }' || true)"
    state="${state:-absent}"
    if [[ "$state" != "running" ]]; then
        record_alert "容器" "$state" "running"
    else
        ok_line "容器" "$WEB_SERVICE 状态 ${state}"
    fi
}

# ---- 4 端口 ----
check_port() {
    local hit=""
    if command -v ss >/dev/null 2>&1; then
        hit="$(ss -ltn 2>/dev/null | awk -v p=":${WEB_PORT}" '$4 ~ (p "$") { print "ss " $4; exit }' || true)"
    fi
    if [[ -z "$hit" ]] && command -v netstat >/dev/null 2>&1; then
        # Windows 的 netstat 输出 "TCP 0.0.0.0:8080 ... LISTENING"，Linux 是 "LISTEN"
        hit="$(netstat -an 2>/dev/null | awk -v p=":${WEB_PORT}" '$0 ~ p && $0 ~ /LISTEN/ { print "netstat " $2; exit }' || true)"
    fi
    if [[ -z "$hit" ]]; then
        if command -v docker >/dev/null 2>&1 && daemon_ok; then
            # 最后兜底：端口映射存在说明 compose 认为它在监听，但证明不了 bind 成功
            hit="$(docker compose port "$WEB_SERVICE" "$WEB_INNER_PORT" 2>/dev/null | grep -m1 . || true)"
            [[ -n "$hit" ]] && warn "端口判定降级为读取 compose 端口映射（未能直接观测监听）：$hit"
        fi
    fi
    if [[ -z "$hit" ]]; then
        record_alert "端口" "未监听" "${WEB_PORT} 监听"
    else
        ok_line "端口" "${WEB_PORT} 已监听（${hit}）"
    fi
}

main() {
    if [[ $# -gt 0 ]]; then
        case "$1" in
            -h|--help) usage; exit 0 ;;
            *) printf '[ERROR] 参数: 未知参数 %s\n' "$1" >&2; usage; exit 2 ;;
        esac
    fi
    load_env
    log "巡检开始: $REPO_ROOT（阈值 磁盘 ${DISK_THRESHOLD}% / 内存 ${MEM_THRESHOLD}%）"
    check_disk
    check_mem
    check_container
    check_port
    if [[ "$ALERT" -ne 0 ]]; then
        log "巡检结论: 有告警（详见 ${ALERT_LOG#"$REPO_ROOT"/}）"
        exit 1
    fi
    # 跳过项不能算成"正常"：没测到的部分要说出来，否则就是假绿
    if [[ "$SKIPS" -gt 0 ]]; then
        log "巡检结论: ${OKS} 项正常，${SKIPS} 项跳过（见上方 WARN，判定不完整）"
        exit 0
    fi
    log "巡检结论: 四项正常"
    exit 0
}

main "$@"
