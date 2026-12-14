#!/usr/bin/env bash
# deploy.sh —— 一键部署：前置校验 → 构建 → 启动 → 等健康 → 触发访问并等日志 → 出报告 → 打印地址
#
# 退出码：0 成功 / 1 环境不满足或某步失败 / 2 参数错误
# 失败处理见 docs/PROJECT_SPEC.md §14.2：build 失败保留旧容器；不 healthy 才 down（不带 -v）；
# analyze 失败保留服务——服务是好的，只是报告没出来，停机只会扩大故障范围。
set -euo pipefail
cd "$(dirname "$0")"

# cron/无登录环境可能没有完整 PATH
PATH="${PATH:-/usr/local/bin:/usr/bin:/bin}:/usr/local/bin:/usr/sbin:/sbin"
export PATH

REPO_ROOT="$(pwd)"
ENV_FILE="$REPO_ROOT/.env"
LOG_DIR="$REPO_ROOT/data/logs"
OUT_DIR="$REPO_ROOT/out"

WEB_PORT=8080
WEB_INNER_PORT=8080
WEB_SERVICE=web
IMAGE_TAG=1.0
WEB_UID=101            # nginx:alpine 里 nginx 用户的 UID；换基础镜像要同步改这里
HEALTH_TIMEOUT=90      # 秒；healthcheck start-period 5s + interval 10s，留足余量
LOG_WAIT=15            # 秒；curl 之后等 access.log 落盘
STEP_START=0

log()  { printf '[%s] %s\n' "$(date +%T)" "$*"; }
die()  { printf '[ERROR] %s: %s\n' "$1" "${2:-}" >&2; exit 1; }

usage() {
    cat <<'EOF'
用法: ./deploy.sh [--backup | --restore <备份文件>]

无参数：六步部署 —— 前置校验 → compose build → up -d → 等 healthy（≤90s）
→ 触发一次访问并等 access.log 落盘 → analyze.sh 出报告 → 打印访问地址。
退出码: 0 成功 / 1 某步失败 / 2 参数错误

  -h, --help          显示本帮助并退出
      --backup        只做数据备份：.env + data/logs + out 打成 tar.gz，附 .sha256
      --restore <文件>  从备份恢复（会先自动备份当前数据，再校验并解包）

说明：本项目没有数据库，所以"全量备份"的对象是 .env、日志与报告；恢复演练同口径。
EOF
}

begin_step() { STEP_START=$SECONDS; log "== $1 =="; }
end_step()   { log "   ($1 用时 $((SECONDS - STEP_START))s)"; }

env_get() {
    local key="$1" def="$2" val
    val="$(awk -F= -v k="$key" '$1 == k { sub(/^[^=]*=/, ""); print; exit }' "$ENV_FILE" 2>/dev/null || true)"
    if [[ -z "$val" ]]; then printf '%s' "$def"; else printf '%s' "$val"; fi
}

load_env() {
    [[ -f "$ENV_FILE" ]] || die "前置" "缺少 .env，先执行 ./init.sh"
    WEB_PORT="$(env_get WEB_PORT "$WEB_PORT")"
    WEB_INNER_PORT="$(env_get WEB_INNER_PORT "$WEB_INNER_PORT")"
    WEB_SERVICE="$(env_get WEB_SERVICE "$WEB_SERVICE")"
    IMAGE_TAG="$(env_get IMAGE_TAG "$IMAGE_TAG")"
    [[ "$WEB_PORT" =~ ^[0-9]+$ ]] || die "前置" "WEB_PORT 不是整数：${WEB_PORT}"
}

port_in_use() {
    local port="$1"
    if command -v ss >/dev/null 2>&1; then
        ss -ltn 2>/dev/null | awk -v p=":${port}" '$4 ~ (p "$") { f = 1 } END { exit(f ? 0 : 1) }'
        return $?
    fi
    if command -v netstat >/dev/null 2>&1; then
        netstat -an 2>/dev/null | awk -v p=":${port}" '$0 ~ p && $0 ~ /LISTEN/ { f = 1 } END { exit(f ? 0 : 1) }'
        return $?
    fi
    return 1
}

# 容器内 nginx 以 UID 101 运行。要判的是"nginx 要写的两个文件"能否写：
#   access.log / error.log（conf/nginx.conf:9 与 :28）
# 不能把 data/logs/*.log 全扫一遍——alert.log、cron-check.log、deploy-fail.log 都是宿主脚本
# 自己写的，属主是运行部署的人，容器根本不需要写它们，误拦会让第二次部署直接失败（DEV-008）。
# 判"能否写"也不能只看 other 位：属主就是 101 时 owner 位够用（nginx 自建的 access.log 是 101:644）。
check_log_perm() {
    [[ "$(uname -s)" == "Linux" ]] || return 0
    local f mode uid
    for f in "$LOG_DIR/access.log" "$LOG_DIR/error.log"; do
        [[ -e "$f" ]] || continue
        mode="$(stat -c '%a' "$f" 2>/dev/null || true)"
        uid="$(stat -c '%u' "$f" 2>/dev/null || true)"
        [[ -n "$mode" && -n "$uid" ]] || continue
        [[ "$uid" == "$WEB_UID" ]] && continue          # 属主是容器用户，owner 位生效
        if (( (8#$mode & 8#002) == 0 )); then
            die "前置" "日志文件 ${f#"$REPO_ROOT"/} 属主 ${uid}、权限 ${mode}，容器内 nginx(${WEB_UID}) 无法写入。修复：chmod 666 ${f#"$REPO_ROOT"/} 后重跑"
        fi
    done
}

preflight() {
    begin_step "1/6 前置校验"
    load_env
    command -v docker >/dev/null 2>&1 || die "前置" "缺少命令: docker"
    command -v curl >/dev/null 2>&1 || die "前置" "缺少命令: curl（第 5 步用它触发真实访问）"
    docker compose version >/dev/null 2>&1 || die "前置" "docker compose 不可用"
    docker info >/dev/null 2>&1 || die "环境" "docker 守护进程不可连（先启动 Docker Desktop 或 sudo systemctl start docker）"
    mkdir -p "$LOG_DIR" "$OUT_DIR"
    check_log_perm
    if port_in_use "$WEB_PORT"; then
        # 端口被占要区分"是本项目在跑"还是"别人的进程"：前者是重复部署，允许继续
        if ! docker compose ps --status running --services 2>/dev/null | grep -qx "$WEB_SERVICE"; then
            die "前置" "端口 ${WEB_PORT} 已被其他进程占用（不是本项目的 $WEB_SERVICE 服务）"
        fi
        log "端口 ${WEB_PORT} 由本项目 $WEB_SERVICE 占用（重复部署，继续）"
    fi
    end_step "前置"
}

build_image() {
    begin_step "2/6 构建镜像 logops-web:${IMAGE_TAG}"
    # build 失败时不动已在跑的容器：旧版本还能对外服务
    if ! docker compose build; then
        die "构建" "镜像构建失败，已保留原有容器（未执行 down/stop）"
    fi
    # 体积对所有镜像都打印：多阶段构建的收益就是拿这个数对比出来的
    log "   镜像体积: $(docker images "logops-web:${IMAGE_TAG}" --format '{{.Size}}' | head -1)"
    end_step "构建"
}

start_service() {
    begin_step "3/6 启动服务"
    docker compose up -d || die "启动" "docker compose up -d 失败"
    end_step "启动"
}

wait_healthy() {
    begin_step "4/6 等待 healthy（上限 ${HEALTH_TIMEOUT}s）"
    local cid st i
    cid="$(docker compose ps -q "$WEB_SERVICE" 2>/dev/null || true)"
    # up -d 返回成功不代表容器已创建完成，更不代表健康；先确认有容器
    if [[ -z "$cid" ]]; then
        die "健康检查" "未取到 $WEB_SERVICE 的容器 ID（docker inspect 为空）"
    fi
    st=""
    for (( i = 1; i <= HEALTH_TIMEOUT; i++ )); do
        st="$(docker inspect -f '{{.State.Health.Status}}' "$cid" 2>/dev/null || echo unknown)"
        if [[ "$st" == "healthy" ]]; then
            log "   healthy，用时 ${i}s"
            end_step "健康检查"
            return 0
        fi
        sleep 1
    done
    # 到这一步容器确定不可用，才允许 down；不带 -v，卷与 bind mount 里的日志必须留着
    docker logs --tail 100 "$cid" > "$LOG_DIR/deploy-fail.log" 2>&1 || true
    docker compose down --remove-orphans >/dev/null 2>&1 || true
    die "健康检查" "容器在 ${HEALTH_TIMEOUT}s 内未 healthy（最后状态 ${st}），已 down 并写入 ${LOG_DIR#"$REPO_ROOT"/}/deploy-fail.log"
}

verify_access() {
    begin_step "5/6 触发访问并等访问日志"
    local code lines i
    code="$(curl -sS -o /dev/null -w '%{http_code}' "http://localhost:${WEB_PORT}/" 2>/dev/null || true)"
    [[ "$code" == "200" ]] || die "访问验证" "GET http://localhost:${WEB_PORT}/ 返回 ${code:-无响应}"
    lines=0
    for (( i = 1; i <= LOG_WAIT; i++ )); do
        lines="$(wc -l < "$LOG_DIR/access.log" 2>/dev/null || echo 0)"
        [[ "${lines:-0}" -gt 0 ]] && break
        sleep 1
    done
    if [[ "${lines:-0}" -le 0 ]]; then
        die "访问验证" "首页 200 但 ${LOG_DIR#"$REPO_ROOT"/}/access.log 仍为空（检查日志卷与目录权限）"
    fi
    log "   首页 200，access.log ${lines} 行"
    end_step "访问验证"
}

run_analyze() {
    begin_step "6/6 生成分析报告"
    # analyze 失败不 down：服务本身没问题，只是报告没出来
    if ! ./analyze.sh --log "$LOG_DIR/access.log" --out "$OUT_DIR"; then
        die "分析" "报告生成失败，服务保持运行（未执行 down）"
    fi
    end_step "分析"
}

# 看板是纯静态页：直接 fetch 同目录的 summary.csv，不需要后端、不新增服务
publish_dash() {
    [[ -f "$REPO_ROOT/conf/dashboard.html" ]] || return 0
    # out 在容器里是只读挂载，这里由宿主机写文件，容器只负责把它发出去
    if cp "$REPO_ROOT/conf/dashboard.html" "$OUT_DIR/dashboard.html" 2>/dev/null; then
        log "   看板: /report/dashboard.html"
    else
        log "   [WARN] 看板复制失败（out 不可写？），跳过"
    fi
}

backup_data() {
    local ts dst base
    ts="$(date +%Y%m%d-%H%M%S)"
    mkdir -p "$REPO_ROOT/backup"
    dst="$REPO_ROOT/backup/logops-data-${ts}.tar.gz"
    base="$(basename "$dst")"
    [[ -d "$REPO_ROOT/data/logs" || -d "$REPO_ROOT/out" ]] \
        || die "备份" "没有可备份的数据（data/logs 与 out 都不存在）"
    # 只打三类：配置、日志、报告；容器镜像与 compose 状态不进备份（可由代码重建）
    tar -czf "$dst" -C "$REPO_ROOT" .env data/logs out 2>/dev/null \
        || die "备份" "打包失败：$dst"
    ( cd "$REPO_ROOT/backup" && sha256sum "$base" > "${base}.sha256" )
    log "备份完成: backup/${base}（$(du -h "$dst" | cut -f1)）"
    log "校验文件: backup/${base}.sha256"
    log "恢复演练: ./deploy.sh --restore backup/${base}"
}

restore_data() {
    local f="$1" base
    [[ -n "$f" ]] || die "参数" "--restore 需要一个备份文件路径"
    [[ -f "$f" ]] || die "恢复" "备份文件不存在：$f"
    base="$(basename "$f")"
    # 先自备份：恢复错了还能回到恢复前
    log "恢复前先备份当前数据"
    backup_data >/dev/null || log "   [WARN] 当前数据为空，跳过自备份"
    if [[ -f "$f.sha256" ]]; then
        ( cd "$(dirname "$f")" && sha256sum -c "${base}.sha256" ) \
            || die "恢复" "校验失败：${base}.sha256 与文件不匹配"
        log "校验通过: ${base}.sha256"
    else
        log "   [WARN] 没有 ${base}.sha256，跳过校验（不推荐）"
    fi
    tar -xzf "$f" -C "$REPO_ROOT" || die "恢复" "解包失败：$f"
    # 解包后的属主是"执行恢复的人"，容器内 uid101 不一定能写；
    # 不归一权限，下一次部署会被前置校验拦下（这正是它该拦的）
    chmod 777 "$LOG_DIR" 2>/dev/null || true
    local g
    for g in "$LOG_DIR/access.log" "$LOG_DIR/error.log"; do
        [[ -e "$g" ]] && chmod 666 "$g" 2>/dev/null || true
    done
    log "恢复完成: .env / data/logs / out 已回滚（日志权限已归一）"
    log "复核: wc -l data/logs/*.log; ls out/"
}

main() {
    if [[ $# -gt 0 ]]; then
        case "$1" in
            -h|--help) usage; exit 0 ;;
            --backup) load_env 2>/dev/null || true; backup_data; exit 0 ;;
            --restore) shift
                if [[ $# -lt 1 ]]; then
                    printf '[ERROR] 参数: --restore 需要备份文件路径\n' >&2
                    usage
                    exit 2
                fi
                load_env 2>/dev/null || true
                restore_data "$1"
                exit 0 ;; 
            *) printf '[ERROR] 参数: 未知参数 %s\n' "$1" >&2; usage; exit 2 ;;
        esac
    fi
    local total_start=$SECONDS
    log "开始部署: $REPO_ROOT"
    preflight
    build_image
    start_service
    wait_healthy
    verify_access
    run_analyze
    publish_dash
    log "部署完成，总用时 $((SECONDS - total_start))s"
    printf '访问地址: http://localhost:%s/\n' "$WEB_PORT"
    printf '报告地址: http://localhost:%s/report/\n' "$WEB_PORT"
    printf '看板地址: http://localhost:%s/report/dashboard.html\n' "$WEB_PORT"
    exit 0
}

main "$@"
