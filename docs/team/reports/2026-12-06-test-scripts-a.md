# 2026-12-06 测试报告 —— scripts-a（yy）

> 一句话结论：M1 `init.sh` + M5 `deploy.sh` 共 9 条（Y1—Y9），通过 9、失败 0、跳过 0；基线 `all` 87 通过 0 失败 0 跳过；发现 2 个问题，最严重的是 T-scripts-a-1。

## 1 功能认知

**模块与位置**：M1 `init.sh` 读 `.env.example` 生成 `.env` 和可写日志目录；M5 `deploy.sh` 读 `.env` 与 `access.log`，调 `analyze.sh` 产出 `out/report.md` / `summary.csv`，由 nginx 在 `/report/` 对外提供。上游是模板与端口配置，下游是 M2 分析与静态托管。

**实现思路（带行号）**：
1. `main()` 用 `case` 分流，`--help` 退 0、未知参数退 2 —— `init.sh:163`
2. `make_dirs()` 建目录、`chmod 777` 日志目录、已有 `*.log` 归一化 666 —— `init.sh:82`、`init.sh:95`
3. `gen_pw()` 用 dd+tr+cut 生成 16 位密码，`sed` 写入后 `chmod 600` —— `init.sh:35`、`init.sh:128`
4. `ensure_env()` 判 `.env` 存在则只提示缺字段并跳过 —— `init.sh:119`、`init.sh:103`
5. `deploy.sh` 六步：前置→build→up→等 healthy→触发访问并等日志增长→analyze —— `deploy.sh:103`、`deploy.sh:122`、`deploy.sh:131`、`deploy.sh:137`、`deploy.sh:161`、`deploy.sh:189`

**关键决策（含否掉的方案）**：
- 选「端口被本项目占用则继续」，没选「一律 die」—— `deploy.sh:111-116` 先判占用再 `compose ps` 确认是自己的 web；Y6 实测打印「由本项目 web 占用（重复部署，继续）」且 rc=0，一律拦会让第二次部署必失败。
- 选「access.log 行数必须比基线增长」，没选「文件非空」—— `deploy.sh:168` 取基线、`deploy.sh:182` 判 `lines > base`；Y6 实测 `100002 → 100003`，上一轮日志还在，非空判据会把没落盘算成功。
- 选「build 失败保留旧容器 / analyze 失败保留服务」，没选「任何失败都 down」—— `deploy.sh:125`、`deploy.sh:192`；只有 healthy 超时才 down 且不带 -v（`deploy.sh:157`），保住卷里日志。

**我判断该改 / 不该改**：`init.sh:95` 把已有日志 chmod 666 合理，本轮不改 chown 101——容器可能以 uid 101 建文件，宿主改属主会越权；代价是同机任意用户可写，已记 D-06 待裁决。

**我不碰什么**：不碰 `analyze.sh`（lsy）、`Dockerfile`/`nginx.conf`/`compose.yml`（zy）、`check.sh`/`conf/crontab`（rxa）、`tests/run-tests.sh`/`README.md`（zww）；别处问题只记 T-scripts-a-n 写第 6 节，由 lead 转交。

**必答三问**：
1. 第二次为何不动 `.env`？`init.sh:119` 的 `[[ -f "$ENV_FILE" ]]` 命中即打印「已存在，跳过」并 return，写文件的 `cp`/`sed`（`init.sh:127-128`）不执行；Y3 两个 md5 一致并打印 `SAME`。
2. 六步与失败差异见上：第 3 步 build 失败保留旧容器，第 4 步不 healthy 才 down（不带 -v，卷与 bind mount 日志保留）。
3. 第 5 步为何「比基线增长」而非「非空」：重复部署时上一轮日志仍在（`deploy.sh:168`），非空会把没落盘的请求算成功；实测新增 1 行才判过。

## 2 测试计划

| # | 步骤 | 可复制命令 | 期望 | 依赖 |
|---|---|---|---|---|
| 1 | 基线门禁 | `./tests/run-tests.sh all; echo rc=$?` | 87 通过 0 失败 0 跳过，rc=0 | 依赖装齐、镜像可用 |
| 2 | 首次部署 | `time ./deploy.sh` | rc=0，总用时 ≤10min | init 已生成 .env、100000 行日志 |
| 3 | 参数/幂等 | `./init.sh --help`/`--bogus`；两次 `md5sum .env` | rc=0/2、`SAME` | 步骤 2 |
| 4 | 必红 | `mv .env /tmp/env.bak; ./deploy.sh; echo rc=$?` | rc=1，提示缺 .env | 步骤 2 |
| 5 | 自愈 | `docker compose stop web; ./deploy.sh` | rc=0，`Up (healthy)` | 步骤 2 |

## 3 问题索引（详情见第 6 节）

| 编号 | 一句话 | 严重度 | 状态 |
|---|---|---|---|
| T-scripts-a-1 | 手册 Y8 命令 `\| tail -2; echo $?` 取到 tail 的 rc，必红用例永远显示 rc=0 | P1 | OPEN |
| T-scripts-a-2 | 手册 Y6 期望 14—27s，实测热缓存复跑 3s、冷启 11s，口径未区分 | P2 | OPEN |

## 4 验证证据

| 编号 | 用例 | 命令 | 期望 | 实际 | 退出码 | 判定 | 证据 |
|---|---|---|---|---|---|---|---|
| 4.1 | 基线 | `./tests/run-tests.sh all` | 87/0/0 | 87 通过 0 失败 0 跳过 | 0 | PASS | /tmp/baseline-evidence.txt |
| 4.2 | help/参数错 | `./init.sh --help`; `./init.sh --bogus` | 0/2 | 用法说明 / 未知参数 | 0/2 | PASS | Y1/Y2 |
| 4.3 | 幂等 | 两次 md5 + `diff` | SAME | `SAME` | 0 | PASS | Y3 |
| 4.4 | 密码长度 | `awk -F= '/^DB_PASSWORD=/{print length($2)}' .env` | 16 | 16 | 0 | PASS | Y4 |
| 4.5 | 密码不外泄 | `grep -c 'DB_PASSWORD=' data/logs/init-report.txt` | 0 | 0 | 0 | PASS | Y5 |
| 4.6 | 冷启动 | `time ./deploy.sh`（P4 首次） | ≤10min | 总用时 11s | 0 | PASS | /tmp/deploy-evidence.txt |
| 4.7 | 热启动 | `time ./deploy.sh`（Y6） | 0，六步齐全 | real 3.090s，六步齐全 | 0 | PASS | Y6 |
| 4.8 | 首页 | `curl -s -o /dev/null -w '%{http_code}\n' localhost:8080/` | 200 | 200 | 0 | PASS | Y7 |
| 4.9 | 必红缺配置 | `mv .env /tmp/env.bak; ./deploy.sh` | 1 + 报错 | 缺 .env 报错原文 | 1 | PASS | Y8 / /tmp/y8.log |
| 4.10 | 自愈 | `docker compose stop web; ./deploy.sh` | 0 + healthy | Up 7 seconds (healthy) | 0 | PASS | Y9 |

**Y6 原始输出（含 real 与 rc）**：

```text
[19:29:00] == 1/6 前置校验 ==
[19:29:00] 端口 8080 由本项目 web 占用（重复部署，继续）
[19:29:00] == 2/6 构建镜像 logops-web:1.0 ==
[19:29:01] image logops-web:1.0 Built
[19:29:01] == 3/6 启动服务 ==
[19:29:01] == 4/6 等待 healthy（上限 90s）==
[19:29:01] healthy，用时 1s
[19:29:01] == 5/6 触发访问并等访问日志 ==
[19:29:01] 首页 200，access.log 新增 1 行（100002 → 100003）
[19:29:01] == 6/6 生成分析报告 ==
[19:29:02] 完成: /root/logops/out/report.md, /root/logops/out/summary.csv (总请求 100003, 独立 IP 50001)
[19:29:02] 部署完成，总用时 3s
访问地址: http://localhost:8080/
报告地址: http://localhost:8080/report/

real    0m3.090s
rc=0
```

**Y8 原始输出（必红，含 rc=1）**：

```text
=== Y8 ===
rc=1
[19:29:02] == 1/6 前置校验 ==
[ERROR] 前置: 缺少 .env，先执行 ./init.sh
```

## 5 四类标注

| 交付物 | 标注 | 证据 |
|---|---|---|
| `init.sh` 参数分流、目录权限、密码生成、幂等跳过 | ①已验证 | Y1—Y5 原始输出与 rc |
| `deploy.sh` 六步成功路径、缺 .env 必红、stop 后自愈 | ①已验证 | Y6—Y9 原始输出与 rc |
| 首次冷启动耗时 | ①已验证 | `/tmp/deploy-evidence.txt` 总用时 11s |
| build 失败保留旧容器 / healthy 超时 down / analyze 失败保留服务 | ②已实现未充分验证 | `deploy.sh:125`、`deploy.sh:157`、`deploy.sh:192` 代码在，本轮未逐条造失败 |
| 零镜像冷启动、真实 cron 5 分钟周期 | 未覆盖：只用热缓存 / 未覆盖：真实周期 | 镜像已 pull 未删缓存；cron 属手册 §3.1 范围外 |
| `data/logs` 777 是否改 chown 101、Y6 计时口径 11s/3s | ④设计待裁决 | D-06（`init.sh:82`）；T-scripts-a-2 |

## 6 问题清单（集中展示）

### T-scripts-a-1 手册 Y8 命令取错退出码，必红用例显示成 rc=0
- **现象与复现**：手册 `:653` 写作 `./deploy.sh 2>&1 | tail -2; echo "rc=$?"`，实测恒打印 `rc=0`；改成 `./deploy.sh >/tmp/y8.log 2>&1; echo $?` → `rc=1` 且 `[ERROR] 前置: 缺少 .env`。
- **期望 vs 实际**：期望 `rc=1`（必红），手册写法实际 `rc=0`。
- **定位过程**：手册原句跑出 rc=0 → 与 `deploy.sh:54` 的 `die "前置"` 矛盾 → 拆开管道单独取 rc → 确认 `$?` 被 `tail` 覆盖。
- **根因（三层）**：直接原因是 `$?` 取管道末命令 `tail` 的码（0）；触发条件是任何 `cmd | tail` 后紧跟 `echo $?`、且前段失败末段成功；系统性原因是手册把"取输出"与"取退出码"写进同一管道，没有 `${PIPESTATUS[0]}` 或重定向规范，评审未查必红用例的 rc 来源。
- **影响与修复**：掩盖必红四条之一的判定，影响验收第 3 项；建议手册统一改为 `./cmd >/tmp/x.log 2>&1; echo rc=$?; tail -2 /tmp/x.log`，并在 §3.3 加"rc 必须取自被测命令"。
- **状态**：OPEN（转 lead / test-docs）

### T-scripts-a-2 Y6 计时口径未区分冷启动与热缓存复跑
- **现象与复现**：手册 `:651` 写 Y6 期望 `14—27s`；`grep real` → `0m3.090s`，`grep 总用时` → `11s`，均远低于 10 分钟上限。
- **期望 vs 实际**：期望 14—27s，实际冷启 11s / 热复跑 3.09s。
- **定位过程**：Y6 输出 `image logops-web:1.0 Built` 且各层 `CACHED` → 镜像已缓存、容器已 healthy → 判为热启动。
- **根因（三层）**：直接原因是手册把"首次部署"耗时写成 Y6 期望，而 Y6 在 P4 之后执行；触发条件是任何先跑过 `deploy.sh` 再跑 Y6 的场景（B.1 要求先做 P1—P4）；系统性原因是用例表只有单一期望耗时列，未区分冷/热，且把验收上限（10 分钟）与典型实测值（14—27s）混写。
- **影响与修复**：只影响计时表述，不影响验收第 12 项（已满足）；建议 §B.1 把 Y6 期望改为「rc=0；冷启约 11s / 热复跑约 3s，均 ≤10min」并说明差异。
- **状态**：OPEN（转 lead）
