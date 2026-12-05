#!/usr/bin/env bash
# tests/run-tests.sh —— 阶段性回归测试
#
# 目的：每写完一个脚本就把它纳入这里，后续开发前先跑一遍，
#       确保"后面的代码建在能跑的地基上"，而不是建在一堆没验证的假设上。
#
# 用法：./tests/run-tests.sh          # 全部
#       ./tests/run-tests.sh m2       # 只跑某一节
# 退出码：0 全部通过；1 有失败
#
# 注意：本脚本刻意不启用 set -e —— 单个用例失败要继续跑完，才能一次看到全部问题。
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
TMP="$(mktemp -d)"
# shellcheck disable=SC2329  # 由 trap 调用，shellcheck 不追踪间接调用
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

PASS=0
FAIL=0
SKIP=0
ONLY="${1:-all}"

case "$ONLY" in
    all|m1|m2|m3|m4|m5) ;;
    *)
        printf '用法: %s [all|m1|m2|m3|m4|m5]\n' "$0" >&2
        exit 2
        ;;
esac

ok()   { PASS=$((PASS + 1)); printf '  [PASS] %s\n' "$1"; }
bad()  { FAIL=$((FAIL + 1)); printf '  [FAIL] %s\n         期望: %s\n         实际: %s\n' "$1" "$2" "$3"; }
skip() { SKIP=$((SKIP + 1)); printf '  [SKIP] %s\n' "$1"; }

assert_eq() {
    if [[ "$2" == "$3" ]]; then ok "$1"; else bad "$1" "$2" "$3"; fi
}

csv_val() {
    awk -F, -v k="$2" '$1 == k { print $2; exit }' "$1" 2>/dev/null
}

# 报告头部表（| 项 | 值 |）里取某一行的值
hdr_val() {
    awk -F'|' -v k="$2" '$2 ~ k { gsub(/ /, "", $3); print $3; exit }' "$1" 2>/dev/null
}

# 报告第 1 节四类占比之和。分母写错时（分母用总行数而非有效请求数）会小于 100（D-01）
pct_sum() {
    awk -F'|' '/^## 1 总览/,/^## 2/' "$1" 2>/dev/null \
        | awk -F'|' '$2 ~ /(2xx|3xx|4xx|5xx)/ { gsub(/[% ]/, "", $4); s += $4 } END { printf "%.2f", s }'
}

want() {
    [[ "$ONLY" == "all" || "$ONLY" == "$1" ]]
}

# ---------------------------------------------------------------- M1 init.sh
if want m1; then
    printf '\n=== M1 init.sh ===\n'
    if ! docker info >/dev/null 2>&1; then
        skip "init.sh 全部用例（docker 守护进程不可用）"
    else
        W="$TMP/init"
        mkdir -p "$W"
        cp init.sh .env.example "$W/"

        RUN_LOG="$TMP/init-first.log"
        ( cd "$W" && ./init.sh > "$RUN_LOG" 2>&1 )
        RC=$?
        assert_eq "首次执行退出码" 0 "$RC"
        if [[ "$RC" -ne 0 ]]; then
            printf '         init.sh 完整输出（用于定位）:\n'
            sed 's/^/           /' "$RUN_LOG"
        fi

        if [[ -f "$W/.env" ]]; then
            ok ".env 已生成"
        else
            bad ".env 已生成" "存在" "缺失"
        fi

        PW_LEN="$(awk -F= '/^DB_PASSWORD=/{ print length($2) }' "$W/.env" 2>/dev/null)"
        assert_eq "密码长度" 16 "$PW_LEN"

        # 只有 .env 真的存在时才比较 sha，否则 "两个空 sha 相等" 会造成假通过
        if [[ -f "$W/.env" ]]; then
            H1="$(sha256sum "$W/.env" 2>/dev/null | cut -d' ' -f1)"
            ( cd "$W" && ./init.sh >/dev/null 2>&1 ); assert_eq "二次执行退出码" 0 "$?"
            H2="$(sha256sum "$W/.env" 2>/dev/null | cut -d' ' -f1)"
            assert_eq "二次执行不改 .env" "$H1" "$H2"
        else
            bad "二次执行退出码" "0" "首次未生成 .env，无法进入二次执行"
            bad "二次执行不改 .env" "文件存在且 sha 不变" ".env 不存在，无从比较"
        fi

        ( cd "$W" && ./init.sh --help >/dev/null 2>&1 ); assert_eq "--help 退出码" 0 "$?"
        ( cd "$W" && ./init.sh --bogus >/dev/null 2>&1 ); assert_eq "未知参数退出码" 2 "$?"
    fi
fi

# ------------------------------------------------------------ M2 analyze.sh
if want m2 || want all; then
    printf '\n=== M2 analyze.sh ===\n'
    LOG="tests/fixtures/tiny.log"

    if [[ ! -f "$LOG" ]]; then
        bad "测试样本存在" "tests/fixtures/tiny.log" "缺失"
    else
        OUT="$TMP/m2"
        mkdir -p "$OUT"

        ./analyze.sh --help >/dev/null 2>&1; assert_eq "--help 退出码" 0 "$?"
        ./analyze.sh >/dev/null 2>&1; assert_eq "缺 --log 退出码" 2 "$?"
        ./analyze.sh --log "$LOG" --top 0 --out "$OUT" >/dev/null 2>&1; assert_eq "--top 0 退出码" 2 "$?"
        ./analyze.sh --log "$LOG" --top abc --out "$OUT" >/dev/null 2>&1; assert_eq "--top 非数字退出码" 2 "$?"
        ./analyze.sh --log "$TMP/nope.log" --out "$OUT" >/dev/null 2>&1; assert_eq "文件不存在退出码" 1 "$?"

        ./analyze.sh --log "$LOG" --top 10 --out "$OUT" >/dev/null 2>&1; assert_eq "正常分析退出码" 0 "$?"

        CSV="$OUT/summary.csv"
        assert_eq "总请求数" 8 "$(csv_val "$CSV" total_requests)"
        assert_eq "独立 IP" 5 "$(csv_val "$CSV" unique_ips)"
        assert_eq "TOP1 URL" "/a" "$(csv_val "$CSV" top_url | tr -d '"')"
        assert_eq "TOP1 次数" 4 "$(csv_val "$CSV" top_url_count)"
        assert_eq "2xx 次数" 3 "$(csv_val "$CSV" status_2xx)"
        assert_eq "3xx 次数" 1 "$(csv_val "$CSV" status_3xx)"
        assert_eq "4xx 次数" 1 "$(csv_val "$CSV" status_4xx)"
        assert_eq "5xx 次数" 3 "$(csv_val "$CSV" status_5xx)"
        assert_eq "峰值小时" 10 "$(csv_val "$CSV" peak_hour)"
        assert_eq "峰值次数" 3 "$(csv_val "$CSV" peak_hour_count)"
        assert_eq "无法解析行" 0 "$(csv_val "$CSV" unparsed_lines)"

        if [[ -f "$OUT/report.md" ]]; then
            ok "report.md 已生成"
        else
            bad "report.md 已生成" "存在" "缺失"
        fi
        assert_eq "report 5xx 明细条数" 3 "$(awk '/## 4 5xx/,/## 5 /' "$OUT/report.md" 2>/dev/null | grep -c '^| `')"
        assert_eq "report TOP 表行数" 5 "$(awk '/## 2 TOP/,/## 3 状态码/' "$OUT/report.md" 2>/dev/null | grep -c '^| [0-9]')"
        assert_eq "report 小时行数" 4 "$(awk '/## 5 按小时/,0' "$OUT/report.md" 2>/dev/null | grep -c '^| [0-9][0-9]:00')"

        # D-02 回归断言：状态码分布表的列序（表头 + 首行三列语义）
        assert_eq "report 第3节表头" "| 状态码 | 次数 | 占比 |" "$(grep -m1 '^| 状态码' "$OUT/report.md")"
        d2_row="$(awk -F'|' '/^## 3 状态码分布/ {f=1; next} f && $2 ~ / *[0-9]+ *$/ {print; exit}' "$OUT/report.md")"
        d2_code="$(printf '%s\n' "$d2_row" | awk -F'|' '{gsub(/ /, "", $2); print $2}')"
        d2_cnt="$(printf '%s\n' "$d2_row" | awk -F'|' '{gsub(/ /, "", $3); print $3}')"
        d2_pct_int="$(printf '%s\n' "$d2_row" | awk -F'|' '{gsub(/ /, "", $4); sub(/\..*/, "", $4); sub(/%/, "", $4); print $4}')"
        if [[ "$d2_code" =~ ^[0-9][0-9][0-9]$ && "$d2_cnt" -le "$(csv_val "$CSV" total_requests)" && "$d2_pct_int" -le 100 ]]; then
            ok "report 第3节首行三列语义（状态码三位数 / 次数≤总数 / 占比≤100）"
        else
            bad "report 第3节首行三列语义（状态码三位数 / 次数≤总数 / 占比≤100）" "| 状态码 | 次数 | 占比 | 的合理取值" "$d2_row"
        fi

        # .gz 输入必须与明文结果完全一致（summary.csv 不含路径信息，可比整文件）
        gzip -c "$LOG" > "$TMP/tiny.log.gz"
        OUT_GZ="$TMP/m2gz"; mkdir -p "$OUT_GZ"
        ./analyze.sh --log "$TMP/tiny.log.gz" --out "$OUT_GZ" >/dev/null 2>&1
        assert_eq ".gz 退出码" 0 "$?"
        assert_eq ".gz 总请求数" 8 "$(csv_val "$OUT_GZ/summary.csv" total_requests)"
        assert_eq ".gz 独立 IP" 5 "$(csv_val "$OUT_GZ/summary.csv" unique_ips)"
        assert_eq ".gz 与明文 summary 完全一致" "" "$(diff "$CSV" "$OUT_GZ/summary.csv" 2>&1)"

        # 后缀大小写不敏感：.GZ 曾被当纯文本读，六类指标全 0、退出码却是 0（假结果，D-12）
        cp "$TMP/tiny.log.gz" "$TMP/tiny.GZ"
        OUT_GZU="$TMP/m2gzu"; mkdir -p "$OUT_GZU"
        ./analyze.sh --log "$TMP/tiny.GZ" --out "$OUT_GZU" >/dev/null 2>&1
        assert_eq ".GZ 退出码" 0 "$?"
        assert_eq ".GZ 总请求数" 8 "$(csv_val "$OUT_GZU/summary.csv" total_requests)"
        assert_eq ".GZ 与明文 summary 完全一致" "" "$(diff "$CSV" "$OUT_GZU/summary.csv" 2>&1)"

        # 后缀写着 .gz、内容却是明文：必须报错退出 1，不能静默出全 0 报告。
        # 退出码 1 不够——文件不存在也是 1，所以必须同时断言报错文案，
        # 否则 cp 失败、源文件缺失时这条会"因为别的原因返回 1"而假通过。
        cp "$LOG" "$TMP/fake.gz"
        ./analyze.sh --log "$TMP/fake.gz" --out "$TMP/m2fake" > "$TMP/fake.out" 2>&1
        assert_eq "伪装 .gz 的明文退出码" 1 "$?"
        assert_eq "伪装 .gz 的报错可读" 1 "$(grep -c '不是 gzip' "$TMP/fake.out")"

        # 空日志不能崩，且各项为 0
        : > "$TMP/empty.log"
        OUT_E="$TMP/m2e"; mkdir -p "$OUT_E"
        ./analyze.sh --log "$TMP/empty.log" --out "$OUT_E" >/dev/null 2>&1
        assert_eq "空日志退出码" 0 "$?"
        assert_eq "空日志总请求数" 0 "$(csv_val "$OUT_E/summary.csv" total_requests)"
        assert_eq "空日志峰值小时" "-" "$(csv_val "$OUT_E/summary.csv" peak_hour)"

        # --top 生效
        OUT_T="$TMP/m2t"; mkdir -p "$OUT_T"
        ./analyze.sh --log "$LOG" --top 2 --out "$OUT_T" >/dev/null 2>&1
        assert_eq "--top 2 的 TOP 表行数" 2 "$(awk '/## 2 TOP/,/## 3 状态码/' "$OUT_T/report.md" 2>/dev/null | grep -c '^| [0-9]')"

        # 坏行不能污染统计，且要如实计数
        printf 'garbage line\n%s\n' "$(head -1 "$LOG")" > "$TMP/bad.log"
        OUT_B="$TMP/m2b"; mkdir -p "$OUT_B"
        ./analyze.sh --log "$TMP/bad.log" --out "$OUT_B" >/dev/null 2>&1
        assert_eq "坏行场景退出码" 0 "$?"
        assert_eq "坏行场景总请求数" 2 "$(csv_val "$OUT_B/summary.csv" total_requests)"
        assert_eq "坏行计数" 1 "$(csv_val "$OUT_B/summary.csv" unparsed_lines)"

        # D-01 回归：占比分母必须是有效请求数（TOTAL-BAD=1），
        # 旧代码用总行数做分母，四类合计只有 50.00%
        assert_eq "D-01 坏行场景四类占比合计" 100.00 "$(pct_sum "$OUT_B/report.md")"
        assert_eq "D-01 坏行场景头部有效请求数" 1 "$(hdr_val "$OUT_B/report.md" '有效请求数')"
        # 分母改的是报告口径，CSV 的 total_requests 语义仍是"总行数"，不能跟着改
        assert_eq "D-01 坏行场景 CSV 总请求数不变" 2 "$(csv_val "$OUT_B/summary.csv" total_requests)"

        # D-03 回归：覆盖时段要报出两个日期，小时表仍按小时合并不拆日期
        printf '%s\n' \
            '1.1.1.1 - - [23/Nov/2026:09:15:00 +0800] "GET /a HTTP/1.1" 200 100 "-" "UA"' \
            '1.1.1.1 - - [23/Nov/2026:09:45:00 +0800] "GET /b HTTP/1.1" 200 100 "-" "UA"' \
            '2.2.2.2 - - [24/Nov/2026:09:05:00 +0800] "GET /a HTTP/1.1" 404 100 "-" "UA"' \
            '2.2.2.2 - - [24/Nov/2026:09:55:00 +0800] "GET /c HTTP/1.1" 500 100 "-" "UA"' \
            '3.3.3.3 - - [24/Nov/2026:21:00:00 +0800] "GET /d HTTP/1.1" 200 100 "-" "UA"' \
            > "$TMP/d03.log"
        OUT_D3="$TMP/m2d3"; mkdir -p "$OUT_D3"
        ./analyze.sh --log "$TMP/d03.log" --out "$OUT_D3" >/dev/null 2>&1
        assert_eq "D-03 两天日志退出码" 0 "$?"
        assert_eq "D-03 覆盖时段起于第一天的 09 点" "[23/Nov/2026:09:15:00" \
            "$(awk -F'|' '/覆盖时段/ { split($3, a, "~"); gsub(/^ +| +$/, "", a[1]); print a[1]; exit }' "$OUT_D3/report.md")"
        assert_eq "D-03 覆盖时段止于第二天的 21 点" "[24/Nov/2026:21:00:00" \
            "$(awk -F'|' '/覆盖时段/ { split($3, a, "~"); gsub(/^ +| +$/, "", a[2]); print a[2]; exit }' "$OUT_D3/report.md")"
        assert_eq "D-03 跨天小时表仍合并" 2 \
            "$(awk '/^## 5 按小时/,0' "$OUT_D3/report.md" 2>/dev/null | grep -c '^| [0-9][0-9]:00')"

        # D-04 回归：坏行不得污染小时表——坏行所在小时恰好独占最大值时，
        # 旧代码（NF>=4 单独判定）会算出小时表最大值 2 与峰值 1 的矛盾报告
        printf '%s\n' \
            '1.1.1.1 - - [24/Nov/2026:10:00:00 +0800] "GET /a HTTP/1.1" 200 100 "-" "UA"' \
            '1.1.1.1 - - [24/Nov/2026:12:00:00 +0800] "GET /x HTTP/1.1" 20000 1 "-" "UA"' \
            '2.2.2.2 - - [24/Nov/2026:12:30:00 +0800] "GET /x HTTP/1.1" abc 1 "-" "UA"' \
            > "$TMP/d04.log"
        OUT_D4="$TMP/m2d4"; mkdir -p "$OUT_D4"
        ./analyze.sh --log "$TMP/d04.log" --top 3 --out "$OUT_D4" >/dev/null 2>&1
        assert_eq "D-04 场景退出码" 0 "$?"
        max_hr="$(awk -F'|' '/^## 5 按小时/ {f=1; next} f && $2 ~ / *[0-9][0-9]:00 */ {gsub(/ /, "", $3); if ($3+0 > m+0) m=$3} END {print m+0}' "$OUT_D4/report.md")"
        assert_eq "D-04 小时表最大值等于峰值次数" "$(csv_val "$OUT_D4/summary.csv" peak_hour_count)" "$max_hr"
    fi
fi

# ------------------------------------------------------------- M3 Dockerfile
if want m3; then
    printf '\n=== M3 Dockerfile ===\n'
    if ! docker info >/dev/null 2>&1; then
        skip "M3 全部用例（docker 守护进程不可用）"
    else
        IMG="logops-web:test"
        docker build -q -t "$IMG" . >/dev/null 2>&1
        assert_eq "docker build 退出码" 0 "$?"

        SIZE="$(docker images "$IMG" --format '{{.Size}}' 2>/dev/null)"
        case "$SIZE" in
            *GB*)
                bad "镜像体积" "<300MB" "$SIZE" ;;
            *MB*)
                if [[ "$(printf '%s' "$SIZE" | sed 's/MB//' | cut -d. -f1)" -lt 300 ]]; then
                    ok "镜像体积 $SIZE（< 300MB）"
                else
                    bad "镜像体积" "<300MB" "$SIZE"
                fi ;;
            *)
                ok "镜像体积 $SIZE" ;;
        esac

        C="logops-m3"
        docker rm -f "$C" >/dev/null 2>&1
        docker run -d --name "$C" -p 18099:8080 "$IMG" >/dev/null 2>&1
        assert_eq "容器启动退出码" 0 "$?"

        ST=""
        for _ in $(seq 1 20); do
            ST="$(docker inspect --format '{{.State.Health.Status}}' "$C" 2>/dev/null)"
            [[ "$ST" == "healthy" ]] && break
            sleep 1
        done
        assert_eq "健康状态" healthy "$ST"

        assert_eq "whoami 非 root" nginx "$(docker exec "$C" whoami 2>/dev/null)"

        if command -v curl >/dev/null 2>&1; then
            assert_eq "首页 HTTP 200" 200 "$(curl -sS -o /dev/null -w '%{http_code}' http://localhost:18099/ 2>/dev/null)"
            assert_eq "healthz 返回 ok" ok "$(curl -sS http://localhost:18099/healthz 2>/dev/null)"
            # 探活请求不得进入访问日志，否则 analyze 的访问量会虚增
            sleep 2
            assert_eq "日志中无 healthz" 0 "$(docker logs "$C" 2>&1 | grep -c healthz)"
        else
            skip "HTTP 与日志相关用例（缺少 curl）"
        fi

        docker rm -f "$C" >/dev/null 2>&1
    fi
fi

# ---------------------------------------------------------------- M4 compose.yml
if want m4; then
    printf '\n=== M4 compose.yml ===\n'
    if [[ -f compose.yml ]]; then rc=0; else rc=1; fi
    assert_eq "compose.yml 存在" 0 "$rc"

    docker compose config --quiet >/dev/null 2>&1
    assert_eq "compose config 退出码" 0 "$?"
    assert_eq "服务名 web" 1 "$(docker compose config --services 2>/dev/null | grep -cx web)"
    assert_eq "日志卷挂到 /var/log/nginx" 1 "$(docker compose config 2>/dev/null | grep -c 'target: /var/log/nginx')"
    assert_eq "报告卷只读" 1 "$(docker compose config 2>/dev/null | grep -c 'read_only: true')"
    assert_eq "重启策略 unless-stopped" 1 "$(docker compose config 2>/dev/null | grep -c 'restart: unless-stopped')"

    if ! docker info >/dev/null 2>&1; then
        skip "M4 运行用例（docker 守护进程不可用）"
    else
        PORT="$(awk -F= '/^WEB_PORT=/{print $2}' .env 2>/dev/null)"
        PORT="${PORT:-8080}"

        docker compose up -d >/dev/null 2>&1
        assert_eq "compose up 退出码" 0 "$?"

        ST=""
        for _ in $(seq 1 30); do
            ST="$(docker inspect -f '{{.State.Health.Status}}' "$(docker compose ps -q web 2>/dev/null)" 2>/dev/null)"
            [[ "$ST" == "healthy" ]] && break
            sleep 1
        done
        assert_eq "web 健康状态" healthy "$ST"

        if command -v curl >/dev/null 2>&1; then
            assert_eq "首页 HTTP 200" 200 "$(curl -sS -o /dev/null -w '%{http_code}' "http://localhost:${PORT}/" 2>/dev/null)"
        else
            skip "首页 HTTP 用例（缺少 curl）"
        fi

        if [[ -s data/logs/access.log ]]; then rc=0; else rc=1; fi
        assert_eq "access.log 有内容" 0 "$rc"
        docker compose restart >/dev/null 2>&1
        if [[ -s data/logs/access.log ]]; then rc=0; else rc=1; fi
        assert_eq "restart 后日志仍在" 0 "$rc"
        docker compose down >/dev/null 2>&1
    fi
fi

# ------------------------------------------------------------ M5 check.sh + crontab
if want m5; then
    printf '\n=== M5 check.sh ===\n'
    if [[ -f check.sh ]]; then rc=0; else rc=1; fi
    assert_eq "check.sh 存在" 0 "$rc"
    if [[ -x check.sh ]]; then rc=0; else rc=1; fi
    assert_eq "check.sh 可执行" 0 "$rc"

    ./check.sh --help >/dev/null 2>&1; assert_eq "check.sh --help 退出码" 0 "$?"
    ./check.sh --bogus >/dev/null 2>&1; assert_eq "check.sh 未知参数退出码" 2 "$?"

    if [[ -f conf/crontab ]]; then rc=0; else rc=1; fi
    assert_eq "conf/crontab 存在" 0 "$rc"
    # 只数可执行行：注释里的安装示例也含 @REPO@，数总数会把文档当实现
    assert_eq "crontab 两条任务都用 @REPO@ 占位" 2 "$(grep -cE '^[0-9*].*cd @REPO@ &&' conf/crontab 2>/dev/null)"
    assert_eq "crontab 日报行的 % 已转义" 1 "$(grep -c 'date +\\%F' conf/crontab 2>/dev/null)"

    if ! docker info >/dev/null 2>&1; then
        skip "M5 运行用例（docker 守护进程不可用）"
    else
        docker compose up -d >/dev/null 2>&1
        ST=""
        for _ in $(seq 1 40); do
            ST="$(docker inspect -f '{{.State.Health.Status}}' "$(docker compose ps -q web 2>/dev/null)" 2>/dev/null)"
            [[ "$ST" == "healthy" ]] && break
            sleep 1
        done

        AL="data/logs/alert.log"
        # 磁盘/内存是否告警取决于跑测试的机器（本机仓库所在盘 91%，正常路径必然告警）。
        # 断言"服务正常 -> rc=0"只该验证容器与端口两项，所以先把两个阈值调到 100，
        # 让磁盘/内存不参与判定，避免"机器满了"被当成"代码坏了"；告警路径由 5.5 单独验。
        ENV_BAK="$TMP/env.bak"
        cp .env "$ENV_BAK" 2>/dev/null || true
        sed -i -e 's/^DISK_THRESHOLD=.*/DISK_THRESHOLD=100/' -e 's/^MEM_THRESHOLD=.*/MEM_THRESHOLD=100/' .env
        ./check.sh >/dev/null 2>&1
        assert_eq "服务正常时巡检退出码" 0 "$?"
        if [[ -f "$ENV_BAK" ]]; then cp "$ENV_BAK" .env; fi

        B_AL="$(wc -l < "$AL" 2>/dev/null || echo 0)"
        docker compose stop web >/dev/null 2>&1
        ./check.sh >/dev/null 2>&1
        assert_eq "停容器后巡检退出码" 1 "$?"
        A_AL="$(wc -l < "$AL" 2>/dev/null || echo 0)"
        assert_eq "停容器后 alert.log 至少新增 1 行" yes \
            "$([[ "${A_AL:-0}" -gt "${B_AL:-0}" ]] && echo yes || echo no)"
        # 只看本轮新增的行：alert.log 是追加文件，tail -n 5 会混进上一次运行的告警
        NEW_AL="$(tail -n +"$(( ${B_AL:-0} + 1 ))" "$AL" 2>/dev/null || true)"
        # 实测值可能是 exited / restarting / created，取决于检查时刻容器的状态：
        # 只认 exited 会让"日志权限不对导致 restarting"的机器上出现假失败（2026-12-05 实测）
        assert_eq "alert.log 记录容器告警（类型+实测+阈值）" 1 \
            "$(printf '%s\n' "$NEW_AL" | grep -cE '\[容器\] 实测 (exited|restarting|created|paused) 阈值 running')"

        docker compose start web >/dev/null 2>&1
        for _ in $(seq 1 40); do
            ST="$(docker inspect -f '{{.State.Health.Status}}' "$(docker compose ps -q web 2>/dev/null)" 2>/dev/null)"
            [[ "$ST" == "healthy" ]] && break
            sleep 1
        done
        assert_eq "告警后服务已恢复 healthy" healthy "$ST"

        # cron 环境的 PATH 只有 /usr/bin:/bin；最小环境里 docker 不可见时无法判定，
        # 这种情况必须 skip 而不是判过（Windows Git Bash 即此情况）
        if env -i /bin/bash -c 'command -v docker' >/dev/null 2>&1; then
            # 只比"一致"，不比"是否为 0"：本机磁盘占用高时前台本身就会告警 rc=1，
            # 拿 0 当期望值会把机器状态判成代码缺陷（2026-12-05 实测）
            ./check.sh >/dev/null 2>&1; FG_RC=$?
            env -i /bin/bash -c "cd '$PWD' && ./check.sh" >/dev/null 2>&1
            assert_eq "env -i 巡检退出码与前台一致" "$FG_RC" "$?"
        else
            skip "env -i 用例（最小 PATH 下 docker 不可见，无法判定）"
        fi
    fi
fi

printf '\n----------------------------------------\n'
printf '结果: %d 通过, %d 失败, %d 跳过\n' "$PASS" "$FAIL" "$SKIP"
if [[ "$ONLY" != "all" && $((PASS + FAIL + SKIP)) -eq 0 ]]; then
    printf '[FAIL] 节 %s 未执行任何用例（未实现或节名未接入）\n' "$ONLY" >&2
    exit 1
fi
if [[ "$FAIL" -gt 0 ]]; then
    exit 1
fi
exit 0
