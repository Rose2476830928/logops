# 11-30 接口冻结报告 —— ops-monitor（rxa，2026-11-30）

## 1 功能认知

- **我负责**：`check.sh`（巡检判定 + 告警日志 + 退出码）、`conf/crontab`（定时任务模板，不自动安装）、`tools/genlogs.sh`（样例日志生成器）。**边界：我不碰** `analyze.sh`（lsy）、`compose.yml`/`Dockerfile`/`conf/nginx.conf`（zy）、`init.sh`/`deploy.sh`（yy）。
- **关键行为**：
  - `PROJECT_SPEC.md:373-376` 四项判定——磁盘取 `df -P /` 第 2 行第 5 列去 `%`，内存取 `free` 的 `Mem:` 行 `$3/$2*100` 取整，容器查 `docker compose ps --status running` 是否含 `WEB_SERVICE`，端口查 `ss -ltn` 是否监听 `WEB_PORT`；阈值与服务名一律从 `.env` 读，不写死。
  - `PROJECT_SPEC.md:380-383` 退出码与首错不退——全正常 `0`，任一告警 `1`；四项跑完再退出，一次报全；`.env` 缺失时用默认值并警告，不报错退出。`1` 的含义是"有告警"，不是"脚本坏了"，两者靠 `alert.log` 区分，cron 里不能把 `1` 当失败任务。
- **我的判断**：阈值数值 80/90 已在 `.env.example` 冻结，可以直接用；**比较符（`>` 还是 `>=`）暂不写死**，等 D-10 冻结结论再填比较那一行。另外 `LOG_MAX_SIZE` 只约束 json 容器日志，不是 `access.log` 的轮转（`SPEC:339`），我不在巡检里做日志轮转。

## 2 实现计划

| # | 步骤 | 判定命令 | 期望 | 依赖 |
|---|---|---|---|---|
| 1 | 骨架就位：读 `.env`（缺省值兜底）、四个空判定函数、`--help`、退出码 | `bash -n check.sh && ./check.sh; echo "exit=$?"` | 语法通过；服务正常时 `exit=0` | 无（M4 前可做） |
| 2 | 填四项判定；真跑一次告警分支：`docker stop web` → `./check.sh` | `tail -1 data/logs/alert.log` | `exit=1`；日志新增 `ISO时间 类型 实测值 阈值` 一行 | M4 起好 `web` 容器；D-10 比较符 |
| 3 | 写 `conf/crontab` 模板：`@REPO@` 占位，安装时 `sed` 替换；`env -i` 模拟 cron | `env -i /bin/bash -c 'cd "$(pwd)" && ./check.sh'; echo "exit=$?"` | 退出码与交互环境一致；未执行 `crontab <file>` | D-11 是否保留日报条目 |
| 4 | 写 `tools/genlogs.sh`：固定 seed、含 ≥1 坏行、多日期多小时 | `tools/genlogs.sh --lines 100 --days 2 --out /tmp/sample.log && wc -l /tmp/sample.log` | 可生成、可复跑；耗时如实记录，不设拍脑袋上限 | 无 |

## 3 待协商统一事项

| 编号 | 议题 | 我的建议 | 不定的后果 | 谁表态 |
|---|---|---|---|---|
| D-10 | 阈值比较符：严格大于 `>` 还是含等于 `>=` | 按 SPEC 建议用 `>`，恰好等于阈值不告警，避免边界误报 | 边界值口径不一致，验收时阈值判定解释不通 | 组长 + scripts-a |
| D-11 | cron 是否挂"每天出报告"条目（`5 1 * * *`） | 挂；巡检条目 `*/5` 必做，日报条目裁决后保留或删除 | 不挂则项目目标①"每天自动出报告"缺一条定时任务 | 组长 + lsy |
| NEW-ops-monitor-1 | 样例日志是否入库（约 9.3MB，超 1MB 红线） | 不入库，仅在脚本注释/报告里说明生成命令；不往 `data/logs/` 写 | 入库会污染真实统计，且被 `.gitignore` 静默忽略 | 组长 + zww |
| NEW-ops-monitor-2 | cron 安装说明写进 README 还是 deploy 提示 | 写进 README 的巡检小节；脚本本身只打印命令，不自动装 | 越权改用户 crontab；演示时遗漏安装步骤 | 组长 + yy |

## 4 验证证据

基线在 ECS（Ubuntu 22.04.5，Docker 29.9.2，Compose v5.6.1）已复跑，结果为基线 47 项断言全过；本次骨架尚未在真机执行四项判定。

```bash
bash ./tests/run-tests.sh all
```

```text
结果：47 通过，0 失败，0 跳过
```

> 骨架的 `bash -n`、`shellcheck`、`./check.sh` 实跑与 `docker stop` 告警用例，待 M4 容器就绪后在同一环境补跑，输出贴进下节点报告；本机为 Windows、无 WSL/Docker，不在本机实跑。

## 5 四类标注

| 结论 | 类别 |
|---|---|
| 基线 47 项断言在 ECS 全过 | ①已验证通过 |
| `check.sh` / `tools/genlogs.sh` 骨架已建，四项判定与生成逻辑为占位 | ②已实现未充分验证 |
| `conf/crontab` 模板尚未编写 | ③尚未实现 |
| D-10 比较符、D-11 日报条目、样例日志入库方式、cron 说明位置 | ④设计待裁决 |
