# 验收核实手册（2026-12-04）

> **用途**：G2（12-04 18:00）分模块测试时照抄执行；每项都有「命令 → 期望输出 → 怎么判失败」。
> **不替代契约**：字段、口径、退出码以 `docs/PROJECT_SPEC.md` 为准；本文件只写「怎么验」。
> **读数基准**：下表所有「当前读数」来自 2026-12-04 12:20 的 WSL 实测（Ubuntu 26.04 / Docker 29.1.3 / Compose 2.40.3，仓库为 `rc1-integration` 的干净 clone）。

---

## 1 先把环境跑起来（5 条命令）

```bash
# 在 WSL 里（不要在 /mnt/d 上跑容器，9p 挂载会让日志权限出问题）
rm -rf ~/logops-t && git clone -b rc1-integration /mnt/d/桌面/大三上/linux/logops ~/logops-t
cd ~/logops-t && ./init.sh          # 建目录、生成 .env、chmod 777 data/logs
./deploy.sh                          # 六步：校验→构建→启动→等 healthy→触发访问→出报告
curl -s -o /dev/null -w '%{http_code}\n' localhost:8080/
```

三条前提，不满足会得到「看起来像 bug」的假失败：

| 前提 | 检查 | 不满足的表现 |
|---|---|---|
| WSL 的 8080 空闲 | `ss -ltn \| grep :8080` 无输出 | 容器卡在 `created`，`deploy.sh` 超时 90s 后 down |
| 日志目录可写 | `ls -ld data/logs` 是 `drwxrwxrwx` | 容器 `restarting`，`error.log` Permission denied |
| 在 Linux 侧跑 | `uname -s` = Linux | check.sh 内存项跳过、`ss` 不存在 |

> Windows 上同时开着 `logops-web-1` 时，WSL 的 8080 会被 Docker Desktop 的代理占住——**先 `docker compose down` 再跑 WSL**。

---

## 2 核心指标（这 9 个数决定验收成败）

| # | 指标 | 命令 | 期望 | 当前读数 |
|---|---|---|---|---|
| 1 | 全量测试 | `./tests/run-tests.sh all` | 0 失败，输出三个数 | **82 通过 / 0 失败 / 0 跳过**，rc=0 |
| 2 | 分节通过数 | 同上，看各节 | m1 7 / m2 43 / m3 8 / m4 11 / m5 13 | 7+43+8+11+13=82 |
| 3 | 四类占比合计 | `awk -F'\|' '/^## 1 总览/,/^## 2/' out/report.md \| awk -F'\|' '$2 ~ /(2xx\|3xx\|4xx\|5xx)/{gsub(/[% ]/,"",$4);s+=$4} END{printf "%.2f\n",s}'` | `100.00` | 10 万行：`100.00`（89.95+2.91+5.05+2.09） |
| 4 | 10 万行耗时 | `time ./analyze.sh --log data/logs/access-sample.log --out /tmp/big` | < 30s | `1.497s` |
| 5 | CSV 结构 | `wc -l < out/summary.csv` | `12`（1 表头 + 11 键） | 12 |
| 6 | 一键部署总时长 | `time ./deploy.sh` | ≤ 10 分钟 | 干净 clone 首次 `14s`，复跑 `8.7s` |
| 7 | 巡检正常退出码 | `./check.sh; echo $?` | `0`，四项都打印实测值 | 磁盘 1% / 内存 64% / 容器 running / 端口 8080 |
| 8 | 巡检告警退出码 | `docker compose stop web; ./check.sh; echo $?` | `1`，`alert.log` 新增 | rc=1，alert.log 10→12 行 |
| 9 | 镜像体积 | `docker images logops-web:1.0 --format '{{.Size}}'` | < 300MB | `73.7MB` |

---

## 3 功能表（按模块分工，逐条可照抄）

> 命令列里的 `\|` 是 Markdown 表格转义，**在 GitHub / VS Code 预览里显示为 `|`**，从渲染页复制即可；若直接复制本文件源码，请把 `\|` 换回 `|`。
> 每条命令都在 2026-12-04 实跑过，「期望」列是实测值，不是推断值。

### M1 `init.sh` — 负责人 yy（scripts-a）

| # | 功能 | 判定标准 | 命令 | 期望 | 常见失败原因 |
|---|---|---|---|---|---|
| 1.1 | 首次初始化 | 生成 `.env`、建 `data/logs` `out` | `rm -rf /tmp/i && mkdir /tmp/i && cp init.sh .env.example /tmp/i/ && (cd /tmp/i && ./init.sh)` | rc=0，`.env` 存在 | 缺 docker → rc=1（这是对的） |
| 1.2 | 幂等 | 二次执行不报错、`.env` 不变 | `H1=$(sha256sum /tmp/i/.env); (cd /tmp/i && ./init.sh); H2=$(sha256sum /tmp/i/.env); [ "$H1" = "$H2" ]` | 相等 | 被 `cp` 覆盖或 `sed` 重写密码 |
| 1.3 | 密码长度 | 16 位 | `awk -F= '/^DB_PASSWORD=/{print length($2)}' .env` | `16` | 随机源不足 |
| 1.4 | 退出码 | `--help`→0，未知参数→2 | `./init.sh --help; echo $?; ./init.sh --bogus; echo $?` | `0` / `2` | 参数分支写成 1 |
| 1.5 | 不打印密码 | 输出里没有明文 | `./init.sh 2>&1 \| grep -c "$(awk -F= '/^DB_PASSWORD/{print $2}' .env)"` | `0` | 调试语句残留 |

### M2 `analyze.sh` — 负责人 lsy（scripts-b）

| # | 功能 | 判定标准 | 命令 | 期望 | 常见失败 |
|---|---|---|---|---|---|
| 2.1 | 六类指标齐全 | `report.md` 有 6 个二级标题 | `grep -c '^## [1-5] ' out/report.md` | `5`（总览+TOP+状态码+5xx+小时） | 少节 |
| 2.2 | TOP N 生效 | `--top 2` 只出 2 行 | `./analyze.sh --log tests/fixtures/tiny.log --top 2 --out /tmp/t && awk '/## 2 TOP/,/## 3/' /tmp/t/report.md \| grep -c '^\| [0-9]'` | `2` | 忽略参数 |
| 2.3 | 坏行不污染 | 坏行只计 `unparsed_lines` | `printf 'garbage\n%s\n' "$(head -1 tests/fixtures/tiny.log)" > /tmp/b.log && ./analyze.sh --log /tmp/b.log --out /tmp/b && grep unparsed /tmp/b/summary.csv` | `unparsed_lines,1` | 坏行进统计 |
| 2.4 | 占比分母（D-01） | 四类合计 100.00% | 见指标 3 | `100.00` | 分母用总行数→50.00 |
| 2.5 | 覆盖时段（D-03） | 多天日志报出起止 | 造两行 23/11 与 24/11 → `grep 覆盖时段 /tmp/d3/report.md` | 含两个日期 | 无此行 |
| 2.6 | 状态码列序（D-02） | 表头与首行语义一致 | `grep -m1 '^| 状态码' out/report.md`；首行应为 `\| 200 \| 次数 \| x%` | 状态码在最左 | 列错位 |
| 2.7 | 峰值与小时表一致（D-04） | 小时表最大值 = `peak_hour_count` | 见 m2「D-04 小时表最大值等于峰值次数」 | 相等 | 两套坏行判定 |
| 2.8 | .gz 与明文一致 | 两份 `summary.csv` 完全相同 | `gzip -c tiny.log > t.gz && ./analyze.sh --log t.gz --out /tmp/gz && diff out/summary.csv /tmp/gz/summary.csv` | 无差异 | 未接 gzip |
| 2.9 | 参数与退出码 | 缺 `--log`→2，文件不存在→1 | `./analyze.sh; echo $?; ./analyze.sh --log nope --out /tmp/x; echo $?` | `2` / `1` | 混用 1 和 2 |

### M3 `Dockerfile` + `conf/nginx.conf` — 负责人 zy（container-image）

| # | 功能 | 判定标准 | 命令 | 期望 | 常见失败 |
|---|---|---|---|---|---|
| 3.1 | 可构建 | 构建成功且 <300MB | `docker build -q -t logops-web:test . && docker images logops-web:test --format '{{.Size}}'` | rc=0，`73.7MB` | 体积暴涨 |
| 3.2 | 非 root | 容器内 `whoami` = nginx | `docker compose exec -T web whoami` | `nginx` | 缺 USER |
| 3.3 | 容器内端口 | `listen 8080` 且无其他 listen | `grep -n 'listen' conf/nginx.conf` | 只有 `36: listen 8080;`（第 3 行是注释） | 改成 80 → 非 root 绑定失败 |
| 3.4 | 探活不写日志 | `/healthz` 不进 access.log | `curl -s localhost:8080/healthz; sleep 1; grep -c healthz data/logs/access.log` | `0` | 漏 `access_log off` |
| 3.5 | 报告可浏览 | `/report/` 返回 200 | `curl -s -o /dev/null -w '%{http_code}' localhost:8080/report/` | `200` | 卷没挂或 alias 写错 |

### M4 `compose.yml` — 负责人 zy

| # | 功能 | 判定标准 | 命令 | 期望 | 常见失败 |
|---|---|---|---|---|---|
| 4.1 | 配置合法 | 无 warning | `docker compose config >/dev/null; echo $?` | `0` | 写了 `version:` |
| 4.2 | 服务名与端口 | `web`；`published: "8080"` | `docker compose config --services`；`docker compose config \| grep -A3 'ports:'` | `web`；含 `published: "8080"` | 硬编码端口 |
| 4.3 | 日志卷 rw | 日志卷 4 行窗口内**没有** `read_only` | `docker compose config \| grep -A4 'target: /var/log/nginx' \| grep -c read_only` | `0` | 照抄 `:ro` → 容器起不来 |
| 4.4 | 报告卷 ro | 只读挂载 | `docker compose config \| grep -c 'read_only: true'` | `1` | — |
| 4.5 | 重启策略 | `unless-stopped` | `docker compose config \| grep -c 'restart: unless-stopped'` | `1` | 写成 `always` |
| 4.6 | 健康检查 | 不重复定义、状态 healthy | `docker compose config \| grep -c healthcheck`；`docker inspect -f '{{.State.Health.Status}}' $(docker compose ps -q web)` | `0`；`healthy` | 重复定义导致覆盖镜像探针 |
| 4.7 | 持久化 | 重启后日志仍在 | `docker compose restart && sleep 3 && wc -l < data/logs/access.log` | >0 | 未挂载 |

### M5 `check.sh` / `deploy.sh` / `conf/crontab` — 负责人 rxa（ops-monitor）

| # | 功能 | 判定标准 | 命令 | 期望 | 常见失败 |
|---|---|---|---|---|---|
| 5.1 | 正常巡检 | rc=0 且四项都打印实测值 | `./check.sh; echo $?` | 4 行 `[OK]` + `巡检结论: 四项正常` | 首错即退（只打印 1 项） |
| 5.2 | 容器告警 | rc=1，alert.log 增行 | `docker compose stop web; ./check.sh; echo $?` | `1`，新增 `[容器] 实测 exited 阈值 running` | 用容器名而非 service 名 |
| 5.3 | 端口告警 | 停容器后端口也告警 | 同上，看 alert.log | 出现 `[端口] 实测 未监听` | 只看 `docker port` 映射，误判为监听 |
| 5.4 | 全部判定跑完 | 容器告警后仍继续判端口 | 同上 | alert.log 同时有 `[容器]` 与 `[端口]` | `set -e` 被 grep 返回值带走 |
| 5.5 | 阈值只读 .env | 把阈值调到必超即告警 | `sed -i 's/^DISK_THRESHOLD=.*/DISK_THRESHOLD=0/' .env && ./check.sh; echo $?` | `1`（磁盘 1% > 0）；测完改回 80 | 硬编码 80 |
| 5.6 | env -i 可跑 | cron 最小环境退出码一致 | `env -i /bin/bash -c "cd $PWD && ./check.sh"; echo $?` | `0` | 依赖交互 shell 的 PATH |
| 5.7 | crontab 模板 | `@REPO@` 占位、`%` 转义、不自动装 | `grep -cE '^[0-9*].*cd @REPO@ &&' conf/crontab`；`grep -c 'date +\\%F' conf/crontab`；`crontab -l \| grep -c logops` | `2`；`1`；`0` | 直接写死路径 / `%` 未转义 |
| 5.8 | deploy 正常路径 | 六步跑通并打印地址 | `time ./deploy.sh` | rc=0，末两行是访问地址与报告地址 | — |
| 5.9 | 失败保留旧容器 | build 失败不动容器 | `echo 'RUN exit 1' >> Dockerfile && ./deploy.sh; echo $?; docker compose ps --format '{{.State}}'` | `1` + `running` | 失败就 down |
| 5.10 | 不 healthy 才 down | 90s 超时 → down + 日志 | `sed -i 's/listen 8080;/listen 99999;/' conf/nginx.conf && ./deploy.sh` | rc=1，`data/logs/deploy-fail.log` 有 nginx 报错 | 用 `down -v` 删卷 |
| 5.11 | analyze 失败不停机 | 服务仍运行 | `chmod 555 out && chmod 444 out/* && ./deploy.sh` | rc=1，容器仍 `running` | 连带 down |

---

## 4 手动看结果：四个入口

| 看什么 | 怎么看 | 正常长什么样 |
|---|---|---|
| 服务活着 | 浏览器 `http://localhost:8080/` | 「logops 日志分析服务 / 服务状态：运行中」 |
| 报告 | 浏览器 `http://localhost:8080/report/` | 目录列表含 `report.md`、`summary.csv`，点开可读中文 |
| 报告内容 | `out/report.md` | 头部表 9 行（含**有效请求数**、**覆盖时段**）+ 5 个二级节 + 峰值结论一句 |
| 机器可读 | `out/summary.csv` | 12 行，键名固定 11 个，Excel 直接打开不乱码 |
| 告警历史 | `data/logs/alert.log` | 每行 `ISO时间 [类型] 实测 x 阈值 y`，只追加不覆盖 |
| 访问日志 | `data/logs/access.log` | 每行 9 字段；`/healthz` 不出现 |
| cron 输出 | `data/logs/cron-check.log` | 只有安装 crontab 后才有；每 5 分钟一段 |

---

## 5 必须能「红」的四条（防止假绿）

只跑通正常路径不算测过。以下四条每条都要看到失败：

```bash
docker compose stop web && ./check.sh; echo $?            # 期望 1，alert.log 增行
./analyze.sh --log /nonexistent --out /tmp/x; echo $?     # 期望 1
./analyze.sh --top 0 --log tests/fixtures/tiny.log --out /tmp/x; echo $?   # 期望 2
bash -n ./*.sh && shellcheck -x ./*.sh                    # 期望 rc=0，任何告警都要修
```

---

## 6 分工与产出

| 角色 | 负责模块 | 要交的测试报告 | 必答问题（submission-spec §4） |
|---|---|---|---|
| yy | M1、deploy 的 M1 相关 | `2026-12-04-test-scripts-a.md` | init 二次为何不动 `.env`；deploy 每步失败后容器/卷/日志状态 |
| lsy | M2 | `2026-12-04-test-scripts-b.md` | 四类占比为何必须 100%；分母改成了什么 |
| zy | M3、M4 | `2026-12-04-test-container-image.md` | 日志卷为何不能 `:ro`；healthcheck 与 restart 各管什么 |
| rxa | M5 巡检 | `2026-12-04-test-ops-monitor.md` | alert.log 一行长什么样；cron 与交互环境三个差异 |
| zww | 框架、README、矩阵统稿 | `2026-12-04-test-test-docs.md` | 82 项怎么来的；空节为何必须非 0 |
| Rose | 集成与合并 | — | 见 run-log |

问题编号用 `T-<role>-<n>`；每条带复现命令与「期望 vs 实际」。报告路径 `docs/team/reports/2026-12-04-test-<role>.md`。

---

## 7 这一版**没有**覆盖的（别当成已验）

1. **真实 cron 周期**：只验了模板语法与 `env -i` 可跑，没装进 crontab 等 5 分钟。
2. **Windows 原生跑 m1/m3**：Windows 上 `analyze.sh` 退出时会卡在 Git Bash 的 safe-delete 包装，m1/m3 只在 WSL 取过读数。
3. **零镜像冷启动**：只测了删掉应用镜像与 nginx 基础镜像后的 14s，没在完全无缓存的新机器上测。
4. **URL 含空格**（D-07）：契约承认不处理，未测。
5. **并发/压测**：没做，`worker_processes auto` 未验证吞吐。
