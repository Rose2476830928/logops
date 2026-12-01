#!/usr/bin/env bash
# genlogs.sh —— 样例访问日志生成器，供全组造测试数据（核对、告警用例、落盘验证）
# 接口: tools/genlogs.sh --lines 100000 --days 2 --out /tmp/sample.log
# 要求: 确定性（固定 seed，同参数同输出）；含 ≥1 条坏行；多日期多小时；不写进 data/logs/
set -euo pipefail
cd "$(dirname "$0")/.."

LINES=100000
DAYS=2
OUT=""
SEED=20261130   # 固定种子：保证两次生成逐行一致，便于 10 万行零误差核对
: "$SEED"       # TODO(M5-impl): 生成逻辑落地后删除本行

usage() {
    cat <<'EOF'
用法: tools/genlogs.sh [--lines N] [--days N] [--out <file>]

  --lines N   生成总行数（默认 100000）
  --days N    覆盖最近 N 天（默认 2）
  --out FILE  输出文件（必填，默认空）；不要指向 data/logs/
  -h,--help   显示本帮助并退出
EOF
}

log()  { printf '[%s] %s\n' "$(date +%T)" "$*"; }
die()  { printf '[ERROR] %s: %s\n' "$1" "${2:-}" >&2; exit 1; }

# 解析参数；未知参数、值非法 -> usage 到 stderr 并 exit 2。
parse_args() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --lines) LINES="${2:-}"; shift 2 ;;
            --days)  DAYS="${2:-}";  shift 2 ;;
            --out)   OUT="${2:-}";   shift 2 ;;
            -h|--help) usage; exit 0 ;;
            *) printf '[ERROR] 参数: 未知参数 %s\n' "$1" >&2; usage; exit 2 ;;
        esac
    done
    [[ "$LINES" =~ ^[0-9]+$ ]] || die "参数" "--lines 必须是整数"
    [[ "$DAYS"  =~ ^[0-9]+$ ]] || die "参数" "--days 必须是整数"
    [[ -n "$OUT" ]] || die "参数" "--out 必填"
}

# 生成一行合法 combined 日志；时间在 [今天-DAYS+1, 今天] 之间按固定序列铺开。
# TODO(M5-impl): 用固定种子的伪随机序列取 IP / 路径 / 状态码 / 字节数；
#                 日期按天轮换、小时跨多时段，保证多日期多小时分布。
gen_one_line() {
    local idx="$1" day="$2" hour="$3"
    : "$idx" "$day" "$hour"   # TODO(M5-impl): 生成逻辑落地后删除本行
}

main() {
    parse_args "$@"

    # 红线：样例日志不进 data/logs/（该目录内容不入库，且会污染真实统计）。
    case "$OUT" in
        */data/logs/*|data/logs/*) die "路径" "样例日志不要写入 data/logs/" ;;
    esac

    mkdir -p "$(dirname "$OUT")"

    # TODO(M5-impl): 循环生成 LINES 行；至少插入 1 条坏行（如截断的请求串）。
    # 确定性：日期/序号由 idx 与 SEED 推导，不依赖当前时间的随机余量。
    :

    log "生成完成：$LINES 行，覆盖 $DAYS 天 -> $OUT"
}

main "$@"
