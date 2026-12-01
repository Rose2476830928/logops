#!/usr/bin/env bash
# check.sh —— logops 巡检：磁盘 / 内存 / 容器 / 端口四项判定，异常写 alert.log 并退出 1
# 退出码：0 正常（含无告警）｜1 有告警｜2 参数错误
# 契约：docs/PROJECT_SPEC.md §12；阈值与服务名只读 .env，不写死。
set -euo pipefail
cd "$(dirname "$0")"

REPO_ROOT="$(pwd)"
ENV_FILE="$REPO_ROOT/.env"
ALERT_LOG="$REPO_ROOT/data/logs/alert.log"

# ---- 巡检阈值与服务标识（默认值兜底；正式值以 .env 为准）----
DISK_THRESHOLD="${DISK_THRESHOLD:-80}"
MEM_THRESHOLD="${MEM_THRESHOLD:-90}"
WEB_SERVICE="${WEB_SERVICE:-web}"
WEB_PORT="${WEB_PORT:-8080}"

ALERT=0   # 0 正常；任一判定置 1

log()  { printf '[%s] %s\n' "$(date +%T)" "$*"; }
warn() { printf '[WARN] %s\n' "$*" >&2; }
die()  { printf '[ERROR] %s: %s\n' "$1" "${2:-}" >&2; exit 1; }

usage() {
    cat <<'EOF'
用法: ./check.sh

无参数运行。巡检磁盘 / 内存 / 容器 / 端口，异常追加到 data/logs/alert.log。
退出码: 0 正常 / 1 有告警 / 2 参数错误

  -h, --help   显示本帮助并退出
EOF
}

# 从 .env 读入阈值与服务名；文件缺失时用上面的默认值并警告，不报错退出。
load_env() {
    if [[ -f "$ENV_FILE" ]]; then
        set -a
        # shellcheck disable=SC1090
        . "$ENV_FILE"
        set +a
        DISK_THRESHOLD="${DISK_THRESHOLD:-80}"
        MEM_THRESHOLD="${MEM_THRESHOLD:-90}"
        WEB_SERVICE="${WEB_SERVICE:-web}"
        WEB_PORT="${WEB_PORT:-8080}"
    else
        warn "缺少 .env，使用内置默认值（磁盘 ${DISK_THRESHOLD}% / 内存 ${MEM_THRESHOLD}% / 服务 ${WEB_SERVICE} / 端口 ${WEB_PORT}）"
    fi
}

# 记录一条告警，追加到 alert.log；格式：ISO时间 类型 实测值 阈值。
record_alert() {
    local type="$1" measured="$2" threshold="$3"
    mkdir -p "$(dirname "$ALERT_LOG")"
    printf '%s [%s] 实测 %s 阈值 %s\n' "$(date -Is)" "$type" "$measured" "$threshold" >> "$ALERT_LOG"
    ALERT=1
}

# TODO(M5-impl): 磁盘判定——df -P / 取第 2 行第 5 列去 %，大于 DISK_THRESHOLD 告警（D-10 比较符以冻结结论为准）。
check_disk() {
    :
}

# TODO(M5-impl): 内存判定——free 取 Mem: 行，$3/$2*100 取整，大于 MEM_THRESHOLD 告警。
check_mem() {
    :
}

# TODO(M5-impl): 容器判定——docker compose ps --status running 找 WEB_SERVICE，不在 running 告警。
check_container() {
    :
}

# TODO(M5-impl): 端口判定——ss -ltn 找 :WEB_PORT，未监听告警。
check_port() {
    :
}

main() {
    if [[ $# -gt 0 ]]; then
        case "$1" in
            -h|--help) usage; exit 0 ;;
            *) printf '[ERROR] 参数: 未知参数 %s\n' "$1" >&2; usage; exit 2 ;;
        esac
    fi

    load_env
    check_disk
    check_mem
    check_container
    check_port

    if [[ "$ALERT" -eq 1 ]]; then
        log "巡检完成：存在告警，详见 $ALERT_LOG"
        exit 1
    fi
    log "巡检完成：四项判定均正常"
    exit 0
}

main "$@"
