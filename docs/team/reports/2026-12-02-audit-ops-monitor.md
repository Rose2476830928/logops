# 12-02 审计与展演计划 —— ops-monitor（rxa）

> 阶段：audit（接口冻结后的工作计划 + 展演形式）。负责文件：`check.sh`、`conf/crontab`、`tools/genlogs.sh`、m5 测试节。
> 环境说明：本机 Windows 无 WSL/Docker，实跑复核在 ECS（Ubuntu 22.04.5，Docker 29.9.2，Compose v5.6.1）；本机只做静态检查（`bash -n`、`shellcheck` 需在 Linux 侧跑）。

## 1 功能认知

- **我负责**：`check.sh`（四项巡检判定 + 告警落盘 + 退出码）、`conf/crontab`（定时任务模板，只给模板不自动安装）、`tools/genlogs.sh`（确定性样例日志生成器）、`tests/run-tests.sh` 的 m5 测试节。
- **我不碰**：`analyze.sh`（lsy）、`compose.yml`/`Dockerfile`/`conf/nginx.conf`（zy）、`init.sh`/`deploy.sh`（yy）、测试框架本身（zww）。跨文件改动先提 Issue，不在自己 PR 里顺手改。
- **阈值与服务名只从 `.env` 读**：`.env.example:11` `WEB_PORT=8080`、`:17` `WEB_SERVICE=web`、`:22` `DISK_THRESHOLD=80`、`:23` `MEM_THRESHOLD=90`；脚本内不写死端口、服务名、阈值（规约 §5.1-5）。
- **判定口径（PROPOSED，未冻结前不写死比较符）**：磁盘 `df -P / | awk 'NR==2{gsub(/%/,"",$5);print $5}'`；内存 `free | awk '/^Mem:/{printf "%d",$3/$2*100}'`（无 `free` 时用 `/proc/meminfo` 的 `MemAvailable` 兜底）；容器 `docker compose ps --all --format '{{.Service}} {{.State}}' | awk -v s="$WEB_SERVICE" '$1==s{print $2}'`，只认 service 名不认容器名；端口优先 `ss -ltn`，无 `ss` 用 `netstat` 兜底，再退 `docker compose port`。
- **我的判断**：阈值数值 80/90 已在 `.env.example` 冻结，可以直接读；但比较符（`>` 还是 `>=`）仍挂在 D-10，复核判定分支前必须先拿到结论，不替组长拍板。另外 `LOG_MAX_SIZE`/`LOG_MAX_FILE` 只约束容器 json 日志，不是 `access.log` 轮转，我不在巡检里做日志清理。

### 1.1 必答三问（规约 §4 ops-monitor）

**① `alert.log` 一行长什么样，字段从哪来**

格式：`ISO时间 [类型] 实测 x 阈值 y`（与基线 `check.sh` 的 `record_alert` 一致）。示例（待真机触发后替换为原始输出）：

```text
2026-12-02T15:30:01+08:00 [磁盘] 实测 92% 阈值 80%
2026-12-02T15:30:01+08:00 [容器] 实测 exited 阈值 running
```

- 时间：脚本内 `date -Is` 生成（取不到时回退 `date`）；
- 类型：`磁盘` / `内存` / `容器` / `端口`，对应四个判定函数，落盘时包一层 `[]`；
- 实测值：磁盘/内存取现场百分比（带 `%`）；容器取 compose 查到的状态（如 `running`/`exited`/`absent`）；端口取监听状态；
- 阈值：磁盘/内存为 `.env` 读到的 `DISK_THRESHOLD`/`MEM_THRESHOLD`（带 `%`）；容器固定 `running`；端口为 `${WEB_PORT} 监听`。
- 追加写 `data/logs/alert.log`，不覆盖；`.env` 缺失时用默认值并警告，不报错退出。

**② cron 与交互环境的三个差异**

1. **PATH 不同**：交互 shell 带用户登录 PATH，cron 的 PATH 很短，外部命令（`df`/`free`/`ss`/`docker`/`awk`）可能找不到；crontab 头部要显式写 `SHELL=/bin/bash`、`PATH=...`，脚本内需要外部命令先 `command -v`。
2. **工作目录不同**：交互时在仓库根，cron 起手目录是用户家目录；每条任务必须 `cd <仓库根> &&` 开头，脚本自身再 `cd "$(dirname "$0")"` 兜底。
3. **环境变量不同**：交互时 `.env` 可能已被 source，cron 不加载 `.bashrc`/`.profile`；脚本自己读 `.env`，缺省值兜底；`env -i` 模拟干净环境复跑。
- 附带一条：crontab 里 `%` 是换行分隔符，`date +\%F` 必须转义；stdout/stderr 重定向到 `data/logs/cron-*.log`。

**③ `exit 1` 是什么含义，cron 里怎么区分"告警"和"脚本坏了"**

- 退出码约定（规约 §5.1-3）：成功 `0`；**巡检任一告警 `1`**；参数错 `2`；依赖/环境错 `1`。这里要分清两种 `1`：
  - **业务告警**：四项判定跑完，确实有一项超阈值/不在 running/未监听 → `exit 1`，且 `alert.log` 有对应行；
  - **脚本坏了**：缺命令、读不到必要文件、判定命令本身失败 → 也是非 0，但 `alert.log` 没有业务行，错误走 stderr（`[ERROR] <步骤>: <原因>`）。
- cron 侧区分：先看 `alert.log` 有没有新增业务行——有行是告警，没行再去 `cron-*.log` 看 stderr；不能把 `exit 1` 一律当成任务失败重跑。首错不退：四类故障同时存在时一次报全，`alert.log` 出现多行，不是报一行就退出。

## 2 实现/测试计划

| # | 步骤 | 可复制命令 | 期望 | 依赖 |
|---|---|---|---|---|
| 1 | 同步基线、静态检查已有脚本 | `git switch main && git pull --ff-only`；`bash -n check.sh conf/crontab`；`shellcheck -x check.sh` | 语法通过、shellcheck 零告警；工作区先对齐 main 最新断言数（旧分支 47 项不可作数） | 无 |
| 2 | 复核基线四项判定，真机触发告警分支 | `set -a; . ./.env; set +a`；`docker stop web && ./check.sh; echo "exit=$?"`；`tail -3 data/logs/alert.log`；`docker start web` | 停容器后 `exit=1`；`alert.log` 追加一行 `[容器] 实测 exited 阈值 running` 格式 | M4 `web` 容器就绪；D-10 比较符结论 |
| 3 | 复核 `conf/crontab` 模板，干净环境复跑 | `env -i /bin/bash -c "cd $(pwd) && ./check.sh"; echo "exit=$?"`；`crontab -l 2>/dev/null \| grep -c logops` | `env -i` 下退出码与交互一致；本机未执行 `crontab <file>`，grep 计数 0 | D-11 是否保留日报条目 |
| 4 | 补 `tools/genlogs.sh` 生成逻辑（基线尚无此文件） | `tools/genlogs.sh --lines 100 --days 2 --out /tmp/sample.log && wc -l /tmp/sample.log` | 行数与 `--lines` 一致、固定 seed 可复跑、含 ≥1 坏行；不写 `data/logs/` | 无 |
| 5 | 补 m5 断言：反向路径 + 首错不退双故障 | `./tests/run-tests.sh m5; echo "exit=$?"` | 现有停容器 exit 1、`env -i` 用例通过；新增反向路径与双故障两行告警断言；断言用 `assert_eq "描述" "常量期望" "实际"` | 步骤 2/3 完成 |

## 3 问题 / 待协商

| 编号 | 现象 | 复现命令 | 期望 vs 实际 | 建议 | 归属 |
|---|---|---|---|---|---|
| D-10 | 阈值比较符未定：严格大于 `>` 还是含等于 `>=` | 构造磁盘占用恰为 80% 的样本跑判定 | 期望边界口径全队一致；实际比较符还没冻结 | 按 SPEC 建议用 `>`，恰好等于阈值不告警，避免边界误报 | 组长 + scripts-a |
| D-11 | cron 是否挂"每天出报告"条目（`5 1 * * *`） | 查 `conf/crontab` 模板条目 | 期望对齐项目目标①"每天自动出报告"；实际日报条目待裁决 | 巡检 `*/5` 必做；日报条目裁决后保留或删除 | 组长 + lsy |
| NEW-ops-monitor-1 | 样例日志是否入库（约 9.3MB，超 1MB 红线） | `tools/genlogs.sh --lines 100000 ...` 后查仓库体积 | 期望不污染真实统计；实际 `data/logs/` 被 `.gitignore` 静默忽略 | 不入库，只在脚本注释/报告里写生成命令 | 组长 + zww |
| NEW-ops-monitor-2 | cron 安装说明写进 README 还是 deploy 提示 | 查 README 巡检小节 | 期望演示时不遗漏安装步骤；实际位置未定 | 写进 README 巡检小节；脚本只打印命令，不自动装 | 组长 + yy |
| （待编号） | 本机 Windows 无 WSL/Docker，无法在本机实跑巡检与告警分支 | `docker info` / `wsl -l -v` | 期望本机可复跑；实际命令不可用，告警用例只能上 ECS 真机补 | 静态检查在本机，真机复核统一走 ECS；报告证据只贴 ECS 原始输出 | 本人（环境限制，非代码缺陷） |

> 上条环境类开发问题暂不占用 DEV 编号：`docs/team/dev-issues.md` 台账尚未合入 main，且 DEV-001～005 已被基线占用；待台账合入后按 `DEV-NNN` 补登，报告里只引编号，不展开过程。

## 4 验证证据

基线读数来自规约 §9.1（12-02 14:50 复跑）：`origin/main` 全量 **51/51**、exit 0（m1 7 + m2 36 + m3 8）；本地工作区在旧分支时全量只报 47（m2 旧 32 项），开工前必须先 `git pull --ff-only` 对齐 main。

```bash
bash ./tests/run-tests.sh all
```

```text
结果：51 通过，0 失败，0 跳过（ECS，origin/main 626d295）
```

> 基线脚本的 `bash -n`、`shellcheck`、`docker stop` 告警用例、`env -i` 模拟、m5 断言，待基线分支合入 main、M4 容器就绪后在 ECS 补跑，原始命令+输出+退出码贴进下一节点报告；未跑过的项标"未验证"，不写"应该通过"。

## 5 展演形式与讲解提纲（为讲稿铺垫）

**现场演示形式**：以 ECS 真机终端为主，不做花哨页面；巡检结果用 `alert.log` 文本 + 退出码说话，配一张 PPT 截图页放开发/部署/测试过程中遇到的问题（见下）。

**讲解顺序（对应 8 分钟演示里我的片段）**：

1. **职责边界**：一句话讲清我只管巡检/调度/样例日志，分析归 lsy、镜像归 zy，避免演示时越界串台。
2. **正常态**：跑 `./check.sh; echo "exit=$?"`，展示 `exit=0`、`alert.log` 无新增行；说明四项判定各用哪条命令、阈值从哪来。
3. **告警态（核心）**：`docker stop web` 再跑一次，展示 `exit=1` 和 `alert.log` 新增行；逐字段讲 1.1-① 的一行格式；再 `docker start web` 恢复。
4. **cron 差异**：对照 1.1-② 讲 PATH/工作目录/环境变量三处差异，演示 `env -i` 干净环境复跑结果一致；说明 `%` 转义、绝对路径、模板不自动安装。
5. **退出码区分**：对照 1.1-③ 讲业务告警与脚本坏了怎么靠 `alert.log` 有无业务行 + stderr 区分。
6. **样例日志**：`genlogs.sh` 生成一批多日期多小时、含坏行的样本，说明它只喂分析测试、不进真实统计。

**过程问题 PPT 素材规划**：把开发/部署/测试中遇到的问题按"现象截图 → 报错原文 → 定位命令 → 修复/结论"四格整理，每页一个问题；素材来源包括本机连 GitHub 偶发重置、本机无 Docker 改走 ECS、cron 环境差异、告警分支触发前后对比。截图只留原始报错与命令输出，不打码关键路径；待真机复现后补 ECS 侧截图。

**需要提前准备的命令清单**（演示前在 ECS 跑熟）：正常态/告警态/`env -i`/首错不退双故障/`genlogs.sh` 生成/`run-tests.sh m5`，每条都记好退出码与预期输出，现场不临时翻脚本。

## 6 四类标注

| 结论 | 类别 |
|---|---|
| 基线 51/51 在 ECS 复跑通过（规约 §9.1 读数）；`.env.example` 端口/服务名/阈值行号已在最新 main 核对一致 | ①已验证 |
| 基线 `check.sh` 四项判定、`conf/crontab` 模板、m5 基础断言已在 `feat`/`test` 分支落地，但尚未合入 main，告警分支、`env -i` 用例未在本机真机复跑 | ②未充分验证 |
| `tools/genlogs.sh` 逐行生成逻辑；m5 反向路径与首错不退双故障断言；本机真机告警用例 | ③未实现 |
| D-10 比较符、D-11 日报条目、样例日志入库方式、cron 说明位置 | ④待裁决 |
