#!/usr/bin/env bash
# init.sh —— logops 初始化：检查依赖、建目录、从模板生成 .env（幂等）
# 可选 --prepare：把依赖、运行时残留、基础镜像、端口一次性铺好（换机器时用）
# 退出码：0 成功（含"已存在，跳过"）｜1 依赖或环境不满足｜2 参数错误
set -euo pipefail
cd "$(dirname "$0")"

SCRIPT_NAME="$(basename "$0")"
REPO_ROOT="$(pwd)"
LOG_DIR="$REPO_ROOT/data/logs"
OUT_DIR="$REPO_ROOT/out"
CONF_DIR="$REPO_ROOT/conf"
ENV_FILE="$REPO_ROOT/.env"
ENV_TPL="$REPO_ROOT/.env.example"
PW_LEN=16

PREPARE=0
OFFLINE=0
PURGE=0
PREP_LOG=()

log()  { printf '[%s] %s\n' "$(date +%T)" "$*"; }
warn() { printf '[WARN] %s\n' "$*" >&2; }
die()  { printf '[ERROR] %s: %s\n' "$1" "${2:-}" >&2; exit 1; }

usage() {
    cat <<'EOF'
用法: ./init.sh [--prepare [--offline] [--purge]]

无参数运行：检查依赖 → 建目录 → 从 .env.example 生成 .env（幂等，重复执行不覆盖）。

  -h, --help   显示本帮助并退出
      --prepare   先做一次环境铺设：查依赖（缺则 apt 安装）、清本项目容器与网络、
                  查基础镜像、查端口；随后照常初始化
      --offline   配合 --prepare：不联网、不安装，只体检并给出补救命令
      --purge     配合 --prepare：把 .env 与 out/、data/logs/ 的运行产物归档到
                  .prepare-backup/<时间戳>/ 后再重建（可回溯，不直接删）

退出码: 0 成功 / 1 依赖或环境不满足 / 2 参数错误
EOF
}

need() {
    command -v "$1" >/dev/null 2>&1 || die "依赖" "缺少命令: $1"
}

# ---------------------------------------------------------------- 基础工具

env_get() {
    # 从 .env 取键值；没有就退回 .env.example，再没有用默认值
    local key="$1" def="${2:-}" f val=""
    for f in "$ENV_FILE" "$ENV_TPL"; do
        [[ -r "$f" ]] || continue
        val="$(awk -F= -v k="$key" '$1 == k { sub(/^[^=]*=/, ""); print; exit }' "$f" 2>/dev/null || true)"
        [[ -n "$val" ]] && break
    done
    printf '%s' "${val:-$def}"
}

p_ok()   { PREP_LOG+=("[OK]   $*");        log "$*"; }
p_warn() { PREP_LOG+=("[WARN] $*");        warn "$*"; }
p_fail() { PREP_LOG+=("[FAIL] $*");        printf '[ERROR] %s\n' "$*" >&2; }

gen_pw() {
    # dd + tr + cut：不依赖 openssl；不用 `tr | head`，避免 pipefail 下的 SIGPIPE(141)
    # 1024 字节：可打印字母数字约占 24%，过滤后约 240 字符，远多于 PW_LEN
    dd if=/dev/urandom bs=1024 count=1 2>/dev/null \
        | LC_ALL=C tr -dc 'A-Za-z0-9' \
        | cut -c1-"$PW_LEN"
}

check_platform() {
    case "$REPO_ROOT" in
        /mnt/[a-z]/*)
            warn "仓库位于 Windows 挂载盘（$REPO_ROOT）"
            warn "容器卷权限与非 root 写入可能异常，chmod 也不会生效"
            warn "建议把仓库放到 Linux 侧（如 ~/logops）后再跑容器"
            ;;
    esac
}

# ---------------------------------------------------------------- 依赖

dep_docker()  { command -v docker >/dev/null 2>&1; }
dep_compose() { command -v docker >/dev/null 2>&1 && docker compose version >/dev/null 2>&1; }
dep_shellcheck() { command -v shellcheck >/dev/null 2>&1; }
dep_ss()      { command -v ss >/dev/null 2>&1 || command -v netstat >/dev/null 2>&1; }

dep_detail() {
    # 打印一句可读的版本信息，装没装都能说清楚
    case "$1" in
        docker)     docker --version 2>/dev/null | sed -n '1p' || true ;;
        compose)    docker compose version --short 2>/dev/null || true ;;
        shellcheck) shellcheck --version 2>/dev/null | awk '/^version:/{print $2; exit}' || true ;;
        ss)         printf 'ss 或 netstat\n' ;;
    esac
}

install_deps() {
    # 只处理 Ubuntu/Debian 的 apt；别的发行版给命令，不猜包管理器
    local -a missing=("$@") pkgs=() sudo_cmd=()
    local m
    [[ ${#missing[@]} -eq 0 ]] && return 0

    if [[ "$OFFLINE" == 1 ]]; then
        p_warn "离线模式：跳过安装（缺 ${missing[*]}）"
        return 1
    fi
    if ! command -v apt-get >/dev/null 2>&1; then
        p_warn "当前系统没有 apt-get，无法自动安装：${missing[*]}"
        return 1
    fi
    for m in "${missing[@]}"; do
        case "$m" in
            docker)     pkgs+=(docker.io) ;;
            compose)    pkgs+=(docker-compose-v2) ;;
            shellcheck) pkgs+=(shellcheck) ;;
            ss)         pkgs+=(iproute2) ;;
        esac
    done

    if [[ "$EUID" -ne 0 ]]; then
        if ! command -v sudo >/dev/null 2>&1; then
            p_warn "非 root 且没有 sudo，请用 root 执行或手动安装：apt install -y ${pkgs[*]}"
            return 1
        fi
        if ! sudo -n true 2>/dev/null; then
            # 非交互环境里 sudo 会卡住，直接给命令让人贴
            p_warn "sudo 需要密码（非交互环境不能自动安装）"
            p_warn "请手动执行: sudo apt install -y ${pkgs[*]}"
            return 1
        fi
        sudo_cmd=(sudo -n)
    fi

    log "安装: ${pkgs[*]}"
    if "${sudo_cmd[@]}" apt-get install -y --no-install-recommends "${pkgs[@]}" >/dev/null 2>&1; then
        p_ok "安装完成: ${pkgs[*]}"
        return 0
    fi
    p_warn "apt 安装失败（可能需要先 sudo apt-get update，或网络不可用）"
    p_warn "请手动执行: sudo apt-get update && sudo apt install -y ${pkgs[*]}"
    return 1
}

fix_compose_plugin() {
    # 常见坑：compose 插件装在自定义 DOCKER_CONFIG 里，换个用户或 env -i 就找不到
    local bin d
    bin="$(command -v docker-compose 2>/dev/null || true)"
    [[ -n "$bin" ]] || return 0
    for d in /usr/libexec/docker/cli-plugins /usr/lib/docker/cli-plugins; do
        [[ -d "$d" ]] || continue
        [[ -e "$d/docker-compose" ]] && return 0
    done
    d=/usr/libexec/docker/cli-plugins
    [[ -d "$d" ]] || return 0
    if [[ "$EUID" -eq 0 ]]; then
        ln -sf "$bin" "$d/docker-compose" 2>/dev/null && p_ok "已补齐 compose 插件: $d/docker-compose"
    elif sudo -n true 2>/dev/null; then
        sudo -n ln -sf "$bin" "$d/docker-compose" 2>/dev/null && p_ok "已补齐 compose 插件: $d/docker-compose"
    else
        p_warn "compose 插件不在系统路径，请手动: sudo ln -sf $bin $d/docker-compose"
    fi
}

check_engine() {
    if ! docker info >/dev/null 2>&1; then
        p_warn "docker 守护进程不可用，尝试启动"
        if [[ "$EUID" -eq 0 ]]; then
            systemctl start docker 2>/dev/null || true
        elif sudo -n true 2>/dev/null; then
            sudo -n systemctl start docker 2>/dev/null || true
        fi
        if docker info >/dev/null 2>&1; then
            p_ok "docker 守护进程已启动"
        else
            p_warn "启动失败：请手动启动（sudo systemctl start docker，或打开 Docker Desktop 并开启 WSL 集成）"
        fi
    fi
    if [[ "$EUID" -ne 0 ]] && ! id -nG 2>/dev/null | tr ' ' '\n' | grep -qx docker; then
        p_warn "当前用户不在 docker 组：sudo usermod -aG docker $USER 后需重新登录（本次可能仍要 sudo）"
    fi
}

# ---------------------------------------------------------------- 运行时与数据

clean_runtime() {
    local proj ids
    proj="$(basename "$REPO_ROOT")"
    if [[ -f "$REPO_ROOT/compose.yml" ]] && dep_compose; then
        docker compose down --remove-orphans >/dev/null 2>&1 || true
        p_ok "运行时: docker compose down（本项目，保留 bind 数据）"
    fi
    ids="$(docker ps -aq --filter "label=com.docker.compose.project=$proj" 2>/dev/null || true)"
    if [[ -n "$ids" ]]; then
        # shellcheck disable=SC2086  # 容器 ID 里没有空白，拆词是安全的
        docker rm -f $ids >/dev/null 2>&1 || true
        p_ok "运行时: 清理本项目残留容器"
    else
        p_ok "运行时: 无残留容器"
    fi
}

check_port() {
    local port; port="$(env_get WEB_PORT 8080)"
    if dep_ss && { ss -ltn 2>/dev/null || netstat -an 2>/dev/null; } | grep -q "[:.]${port} "; then
        p_warn "端口 ${port} 已被占用：确认是不是旧容器，或改 .env 的 WEB_PORT（不改脚本）"
    else
        p_ok "端口 ${port} 空闲"
    fi
}

check_image() {
    local img="nginx:1.27-alpine"
    if docker image inspect "$img" >/dev/null 2>&1; then
        p_ok "镜像: $img 已在本地"
        return 0
    fi
    if [[ "$OFFLINE" == 1 ]]; then
        p_warn "镜像: 缺 $img（离线不拉取）；请 docker load -i nginx-1.27-alpine.tgz"
        return 0
    fi
    if docker pull "$img" >/dev/null 2>&1; then
        p_ok "镜像: $img 拉取成功"
        return 0
    fi
    # 拉取失败九成是 DNS 被污染：registry-1.docker.io 解析到假 IP，脚本救不了网络
    local dns
    dns="$(getent hosts registry-1.docker.io 2>/dev/null | awk '{print $1; exit}' || true)"
    p_warn "镜像: 拉取失败（registry-1.docker.io 解析到 ${dns:-未知}）"
    if [[ -n "${REGISTRY_MIRROR:-}" ]]; then
        configure_mirror || true
        if docker pull "$img" >/dev/null 2>&1; then
            p_ok "镜像: 经加速器拉取成功（$REGISTRY_MIRROR）"
            return 0
        fi
        p_warn "镜像: 配了加速器仍失败，检查 ${REGISTRY_MIRROR} 是否可用"
        return 0
    fi
    p_warn "三条修复路径（任选一条，然后重跑 ./init.sh --prepare）："
    p_warn "  1) 配加速器：REGISTRY_MIRROR=https://<你的ID>.mirror.aliyuncs.com ./init.sh --prepare"
    p_warn "  2) 换 DNS：  sudo sh -c 'echo nameserver 223.5.5.5 > /etc/resolv.conf'"
    p_warn "  3) 带镜像：  别的机器 docker save nginx:1.27-alpine | gzip > nginx.tgz，这里 docker load -i nginx.tgz"
}

configure_mirror() {
    # 只在 /etc/docker/daemon.json 不存在时写入，避免覆盖别人的配置
    local f=/etc/docker/daemon.json run=()
    if [[ -e "$f" ]]; then
        p_warn "已存在 $f，不自动改写。请手动加入：\"registry-mirrors\": [\"$REGISTRY_MIRROR\"] 后 sudo systemctl restart docker"
        return 1
    fi
    if [[ "$EUID" -eq 0 ]]; then
        run=()
    elif sudo -n true 2>/dev/null; then
        run=(sudo -n)
    else
        p_warn "写 $f 需要 root 或免密 sudo，请手动执行上面的第 1 条"
        return 1
    fi
    "${run[@]}" mkdir -p /etc/docker
    printf '{\n  "registry-mirrors": ["%s"]\n}\n' "$REGISTRY_MIRROR" | "${run[@]}" tee "$f" >/dev/null
    "${run[@]}" systemctl daemon-reload 2>/dev/null || true
    if "${run[@]}" systemctl restart docker 2>/dev/null; then
        p_ok "已写入 $f 并重启 docker（mirror: $REGISTRY_MIRROR）"
    else
        p_warn "已写入 $f，但重启 docker 失败：请手动 sudo systemctl restart docker"
        return 1
    fi
}

purge_state() {
    # 归档而不是删除：出问题能捞回来
    local ts dst n=0 f
    ts="$(date +%Y%m%d-%H%M%S)"
    dst="$REPO_ROOT/.prepare-backup/$ts"
    mkdir -p "$dst"
    if [[ -f "$ENV_FILE" ]]; then
        cp -p "$ENV_FILE" "$dst/.env"
        rm -f "$ENV_FILE"
        p_ok "复位: .env 已归档到 .prepare-backup/$ts/.env"
    fi
    shopt -s nullglob
    for f in "$LOG_DIR"/* "$OUT_DIR"/*; do
        case "$f" in *.gitkeep) continue ;; esac
        mv "$f" "$dst/" 2>/dev/null || continue
        n=$((n + 1))
    done
    shopt -u nullglob
    p_ok "复位: out/ 与 data/logs/ 的 ${n} 项运行产物已归档（.gitkeep 保留）"
}

write_prepare_report() {
    local f="$LOG_DIR/prepare-report.txt" line
    mkdir -p "$LOG_DIR"
    {
        printf 'date: %s\n' "$(date -Is 2>/dev/null || date)"
        printf 'repo: %s\n' "$REPO_ROOT"
        printf 'mode: prepare%s%s\n' "$([[ "$OFFLINE" == 1 ]] && printf ' offline')" "$([[ "$PURGE" == 1 ]] && printf ' purge')"
        for line in "${PREP_LOG[@]}"; do printf '%s\n' "$line"; done
    } > "$f"
    log "准备报告: ${f#"$REPO_ROOT"/}"
}

prepare_env() {
    local -a missing=() probes=(docker compose shellcheck ss)
    local m

    log "== 环境准备（--prepare）=="
    PREP_LOG=()

    # 1) 依赖体检
    for m in "${probes[@]}"; do
        case "$m" in
            docker)     dep_docker && p_ok "依赖: docker $(dep_detail docker)" || missing+=(docker) ;;
            compose)    dep_compose && p_ok "依赖: docker compose $(dep_detail compose)" || missing+=(compose) ;;
            shellcheck) dep_shellcheck && p_ok "依赖: shellcheck $(dep_detail shellcheck)" || missing+=(shellcheck) ;;
            ss)         dep_ss && p_ok "依赖: ss/netstat 可用" || missing+=(ss) ;;
        esac
    done

    # 2) 缺什么装什么；装完再确认一遍
    if [[ ${#missing[@]} -gt 0 ]]; then
        install_deps "${missing[@]}" || true
        # compose 装了但插件路径不对时，补一个软链
        dep_compose || fix_compose_plugin
        missing=()
        for m in "${probes[@]}"; do
            case "$m" in
                docker)     dep_docker || missing+=(docker) ;;
                compose)    dep_compose || missing+=(compose) ;;
                shellcheck) dep_shellcheck || missing+=(shellcheck) ;;
                ss)         dep_ss || missing+=(ss) ;;
            esac
        done
        if [[ ${#missing[@]} -gt 0 ]]; then
            p_fail "依赖仍不满足: ${missing[*]}"
        fi
    fi

    # 3) 引擎与权限（docker 可用时才查，否则没意义）
    if dep_docker; then
        check_engine
        clean_runtime
        check_image
        check_port
    fi

    # 4) 可选复位
    if [[ "$PURGE" == 1 ]]; then
        purge_state
    fi

    write_prepare_report

    # 5) 依赖没补齐就按原约定退出 1，让调用方一眼看到
    if [[ ${#missing[@]} -gt 0 ]]; then
        die "依赖" "环境准备未完成，缺: ${missing[*]}"
    fi
}

# ---------------------------------------------------------------- 初始化主体

check_deps() {
    local c os_type
    for c in bash docker awk sed grep mktemp date; do
        need "$c"
    done
    docker compose version >/dev/null 2>&1 \
        || die "依赖" "docker compose 不可用：Ubuntu 上执行 sudo apt install docker-compose-v2；若用 Docker Desktop，确认 WSL 集成已开启"
    docker info >/dev/null 2>&1 \
        || die "依赖" "docker 守护进程未运行：先启动 Docker Desktop，或执行 sudo systemctl start docker"
    # 防止 PATH 命中 Windows 的 docker.exe（WSL interop 会把 Windows PATH 追加进来）
    os_type="$(docker version --format '{{.Server.Os}}' 2>/dev/null || true)"
    [[ "$os_type" == "linux" ]] \
        || die "依赖" "docker 引擎不是 Linux（Server.Os=${os_type:-unknown}），请检查 PATH 里的 docker 指向"
}

make_dirs() {
    local d
    for d in "$LOG_DIR" "$OUT_DIR" "$CONF_DIR"; do
        if [[ -d "$d" ]]; then
            log "目录已存在，跳过: ${d#"$REPO_ROOT"/}"
        else
            mkdir -p "$d"
            log "创建目录: ${d#"$REPO_ROOT"/}"
        fi
    done
    [[ -f "$LOG_DIR/.gitkeep" ]] || : > "$LOG_DIR/.gitkeep"
    [[ -f "$OUT_DIR/.gitkeep" ]] || : > "$OUT_DIR/.gitkeep"
    # 容器内 nginx 以非 root 运行，需要可写日志目录；取舍见 docs/risks.md R15
    if chmod 777 "$LOG_DIR" 2>/dev/null; then
        log "日志目录权限: 777（供容器内非 root 进程写入）"
    else
        warn "无法修改 $LOG_DIR 权限，容器可能无法写日志"
    fi
}

check_env_keys() {
    # .env 已存在时只提示缺字段，不修改文件——保证"重复执行不改 .env"
    local miss="" key
    while IFS= read -r line; do
        [[ "$line" =~ ^([A-Z_][A-Z0-9_]*)= ]] || continue
        key="${BASH_REMATCH[1]}"
        grep -q "^${key}=" "$ENV_FILE" || miss="$miss $key"
    done < "$ENV_TPL"
    if [[ -n "$miss" ]]; then
        warn "已有 .env 缺少字段:$miss"
        warn "为不覆盖你的配置，脚本不会自动补；请手动补齐后重跑（模板见 .env.example）"
    fi
}

ensure_env() {
    local pw
    if [[ -f "$ENV_FILE" ]]; then
        log ".env 已存在，跳过（不覆盖已有配置）"
        check_env_keys
        return 0
    fi
    [[ -f "$ENV_TPL" ]] || die "初始化" "缺少模板文件 .env.example"
    cp "$ENV_TPL" "$ENV_FILE"
    pw="$(gen_pw)"
    [[ ${#pw} -eq $PW_LEN ]] || die "初始化" "随机密码生成失败（长度 ${#pw}，期望 $PW_LEN）"
    sed -i "s|^DB_PASSWORD=.*|DB_PASSWORD=${pw}|" "$ENV_FILE"
    chmod 600 "$ENV_FILE"
    log ".env 已生成（DB_PASSWORD 为 ${PW_LEN} 位随机值，不打印内容）"
}

awk_info() {
    if awk --version >/dev/null 2>&1; then
        awk --version 2>&1 | sed -n '1p'
    else
        awk -W version 2>&1 | sed -n '1p'
    fi
}

write_report() {
    local f="$LOG_DIR/init-report.txt" sc
    sc="未安装"
    if command -v shellcheck >/dev/null 2>&1; then
        sc="$(shellcheck --version | awk '/^version:/{print $2}' | sed -n '1p')"
    fi
    {
        printf 'date: %s\n' "$(date -Is 2>/dev/null || date)"
        printf 'repo: %s\n' "$REPO_ROOT"
        printf 'kernel: %s\n' "$(uname -srm)"
        printf 'bash: %s\n' "$BASH_VERSION"
        printf 'awk: %s\n' "$(awk_info)"
        printf 'shellcheck: %s\n' "${sc:-未安装}"
        printf 'docker: %s\n' "$(docker --version)"
        printf 'compose: %s\n' "$(docker compose version --short 2>/dev/null || docker compose version | sed -n '1p')"
    } > "$f"
    log "环境报告: ${f#"$REPO_ROOT"/}"
}

main() {
    local arg
    for arg in "$@"; do
        case "$arg" in
            -h|--help) usage; exit 0 ;;
            --prepare) PREPARE=1 ;;
            --offline) OFFLINE=1 ;;
            --purge)   PURGE=1 ;;
            *) printf '[ERROR] 参数: 未知参数 %s\n' "$arg" >&2; usage; exit 2 ;;
        esac
    done
    if [[ "$PURGE" == 1 && "$PREPARE" != 1 ]]; then
        printf '[ERROR] 参数: --purge 只能与 --prepare 一起用\n' >&2
        usage
        exit 2
    fi

    log "开始初始化: $REPO_ROOT"
    check_platform
    if [[ "$PREPARE" == 1 ]]; then
        prepare_env
    fi
    check_deps
    make_dirs
    ensure_env
    write_report
    log "初始化完成（$SCRIPT_NAME）"
}

main "$@"
