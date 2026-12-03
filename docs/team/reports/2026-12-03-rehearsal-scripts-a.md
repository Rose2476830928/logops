# 彩排工作计划与展演形式 —— scripts-a（yy，2026-12-03）

## 1 功能认知

- **本阶段我负责**（规约 §8，rc1 之前）：写 M1/deploy 测试计划与 fixture；rc1 之后接管 deploy/M1 问题修复 + m1/deploy 断言。归属证据 = 1 份测试报告 + 1 个测试/修复代码 PR（≥2 条断言）+ 在别人 PR 里留 1 条评审。
- **我不碰什么**：`analyze.sh`（lsy）、`Dockerfile`/`conf/nginx.conf`/`compose.yml`（zy）、`check.sh`/`conf/crontab`（rxa）、`tests/run-tests.sh` 框架与 README（zww）、`docs/team/guides/`（只读）。`init.sh` 字段校验与 `deploy.sh` 只是本地未合入改动，不在本 PR 内。
- **必答题对应的代码事实**（行号在 main `a1a00f6` 核实存在）：
  - `init.sh:104-107` —— 第二次不动 `.env` 的保证在 **104 行** `[[ -f "$ENV_FILE" ]]`：命中即走 105 打印「已存在，跳过」、106 调 `check_env_keys`、107 `return 0`；生成分支（110-115 的 `cp`/`sed`/`chmod`）根本不执行。
  - `init.sh:88-100` —— `check_env_keys` 只读模板逐键 `grep`，缺字段只 `warn`，不写文件。这是「不动」的边界。
  - `init.sh:18`、`148-149` —— 退出码口径：依赖/环境错 `die`→1，`--help`→0，未知参数→2；错误统一 `[ERROR] <步骤>: <原因>` 到 stderr。
  - `.env.example:11,13,17,22,23,26,27,33` —— 端口、服务名、阈值、日志滚动、密码都从模板读，脚本内不写死。
- **我的判断（该改/不该改）**：`init.sh:81` 的 `chmod 777` 本轮**不改**（D-06 未裁决，改 `chown 101` 要动挂载口径）；`deploy.sh` 失败回滚只用 `docker compose down`，**禁止 `down -v`**。两条写成测试判定标准，不在本 PR 改代码。

## 2 实现计划/测试计划

### 2.1 测试计划（5 步，每步命令 + 期望 + 依赖）

| # | 步骤 | 可复制命令 | 期望结果 | 依赖 |
|---|---|---|---|---|
| 1 | 同步工作区 | `git switch main && git pull --ff-only` | Fast-forward；全量断言 51/51（m1 7 + m2 36 + m3 8），不是 47 | 无 |
| 2 | 静态自检 | `bash -n init.sh deploy.sh && shellcheck -x init.sh deploy.sh` | 零告警、exit 0；执行位 `100755`、行尾 LF | 本地 deploy.sh |
| 3 | M1 基线复跑 | `./tests/run-tests.sh m1; echo "exit=$?"` | 7 通过 / 0 失败 / 0 跳过；`SKIP` 不算 PASS | daemon 可用 |
| 4 | M1 幂等断言 | 对同一 `.env` 跑两次 `./init.sh`，比较 `sha256sum` | 二次输出「已存在，跳过」，sha 不变；在删掉 104 行分支的旧代码上必须红 | 步骤 3 |
| 5 | deploy 失败矩阵 | 分别造缺 `.env`、daemon 停、端口占用、`config` 失败 | 各步 `exit=1` 且打印 `[ERROR] <步骤>: <原因>`；`down` 后容器停、卷与 `data/logs` 保留 | Rose 的 compose 基线 |

- 失败退路：断言红先查 `docker logs --tail 50 web`；`SKIP` 说明 daemon 不可用，先 `sudo service docker start`。
- 反向路径（规约 §5.3）：删掉 `init.sh:104` 的存在判断后，二次执行会覆盖 `.env`，步骤 4 的断言必须失败。

### 2.2 展演形式（为讲稿铺垫）

- **用什么指令**（现场逐条敲，边敲边念「看哪一行」）：`bash -n`/`shellcheck` → `./tests/run-tests.sh m1` → `sha256sum .env` 前后对比 → `./init.sh` 两次 → `./deploy.sh --help` → `docker compose config`（compose 合入后）。
- **以什么形式展示**：Ubuntu 终端实操为主，报告第 4 节原始输出为辅；网络异常时用提前录好的 60 秒兜底视频。报告里不放截图（规约 §3 模块 4）。
- **需要讲解哪些内容**（对应 scripts-a 必答三问）：① `init.sh` 第二次为什么不动 `.env`、哪一行保证（`init.sh:104`）；② deploy 六步每步失败后容器/卷/日志各是什么状态（依赖/解析/端口/config → 容器未启动，卷日志不动；`build` → 悬空镜像；`up`/healthy/curl → `trap` 调 `down`，容器停、卷与日志保留）；③「10 分钟」怎么计时（起点 `./deploy.sh` 启动，终点 curl 首页 200 且 `analyze.sh` 产出 `out/summary.csv`，`T1-T0 ≤ 600` 秒），实测多少（compose 未合入，暂无实测值，标③）。
- **讲稿长度**：约 3—4 分钟，四段——职责与边界 / 三必答题 / 现场演示 / 证据与风险。

## 3 问题/待协商

| 编号 | 现象 | 复现命令 | 期望 vs 实际 | 建议 | 归属 |
|---|---|---|---|---|---|
| T-scripts-a-1 | m1 节依赖 daemon，缺 daemon 时整节 SKIP 但 exit 0 | `./tests/run-tests.sh m1; echo "exit=$?"` | 期望 SKIP 明确报出；实际 SKIP 计 0 失败 | 展演时先确认 daemon，SKIP 不当 PASS | yy |
| T-scripts-a-2 | `main` 无 `deploy.sh`/`compose.yml`，六步失败矩阵无法真机验证 | `ls deploy.sh compose.yml` | 期望文件存在；实际二者均不存在，exit=2 | 待 Rose 合入 compose、本人提 deploy 代码 PR 后再补 | yy + Rose |
| D-06 | 日志目录权限：777 还是 chown 101 | 只读 `init.sh:81` 与 `conf/nginx.conf` | 期望定口径；实际未 ACCEPTED | 本轮保留 777，改 chown 101 要联动挂载 | yy + 组长 |
| NEW-scripts-a-1 | 「10 分钟」计时起点是否含镜像 build | 读 `deploy.sh`（本地未合入） | 期望明确；实际未裁决 | 建议含 build，从进程启动到 analyze 产出 | 组长 |

> 开发问题按 `DEV-NNN` 记账到 `docs/team/dev-issues.md`；该文件在 main 尚不存在，待 zww/Rose 建立后同步编号。

## 4 验证证据

以下为本次在 main `a1a00f6` 文件内容上执行的命令与原始输出，未截图、未手打；命令可在 WSL 仓库复跑：

```bash
$ git rev-parse --short main
a1a00f6
exit=0

$ grep -nE 'if \[\[ -f "\$ENV_FILE" \]\]|已存在，跳过|check_env_keys|return 0' init.sh
104:    if [[ -f "$ENV_FILE" ]]; then
105:        log ".env 已存在，跳过（不覆盖已有配置）"
106:        check_env_keys
107:        return 0
exit=0

$ grep -nE '^(WEB_PORT|WEB_INNER_PORT|WEB_SERVICE|DISK_THRESHOLD|MEM_THRESHOLD|LOG_MAX_SIZE|LOG_MAX_FILE|DB_PASSWORD)=' .env.example
11:WEB_PORT=8080
13:WEB_INNER_PORT=8080
17:WEB_SERVICE=web
22:DISK_THRESHOLD=80
23:MEM_THRESHOLD=90
26:LOG_MAX_SIZE=10m
27:LOG_MAX_FILE=3
33:DB_PASSWORD=
exit=0

$ ls deploy.sh compose.yml
ls: cannot access 'deploy.sh': No such file or directory
ls: cannot access 'compose.yml': No such file or directory
exit=2
```

- M1 节在 `tests/run-tests.sh` 内有 7 条断言（读代码数出），11-30 曾实测 7/0/0；本报告未复跑，标②。
- deploy 六步失败矩阵、10 分钟实测：未执行，标③。

## 5 四类标注

| 结论 | 类别 |
|---|---|
| `init.sh:104-107` 幂等分支、`:18/:148-149` 退出码、`.env.example` 字段位置 | ①已验证（读代码 + 行号，见第 4 节输出） |
| M1 节 7 条断言、11-30 实测 7/0/0、daemon 可用 | ②已实现未充分验证（本报告未复跑） |
| deploy 六步失败矩阵、10 分钟实测、m1/deploy ≥2 条新断言 | ③未实现（deploy.sh 与 compose.yml 不在 main） |
| D-06、NEW-scripts-a-1；T-scripts-a-2 的 rc1 后复现 | ④待裁决 / 待验证 |
