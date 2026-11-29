# logops 实现说明与学习指引

> 给谁看：要改代码的组员、要答辩的全员。  
> 怎么用：第 2 章看整体与现状，第 3—4 章对照代码读，第 5—7 章按需查，第 8 章防"改一处崩三处"，第 11 章对着练答辩。  
> 与其他文档的分工：本文讲**怎么实现、代码在哪一行**；`docs/PROJECT_SPEC.md` 是**冻结的技术契约**；`AGENTS.md` 是**代码风格与开发约束**；协作方案 v2.1 管**人员与流程**；`docs/risks.md` 记**坑**；`docs/requirements.md` 是**课程要求原文**（最高外部验收依据）。

## 0 状态标记约定

全文用四种标记，看到标记就知道这句话是"事实"还是"计划"：

| 标记 | 含义                     | 判定依据                              |
| -- | ---------------------- | --------------------------------- |
| ✅  | 已实现，且本轮（2026-11-29）复核过 | 有本轮实跑输出，或读代码可逐行确认                 |
| 🟡 | 已实现，本轮未复核              | 代码在库，但验证依赖本机未就绪的环境（如 docker 守护进程） |
| ⬜  | 未开发                    | 文件不存在或只有骨架                        |
| ❓  | 待确认 / 待验证              | 团队未裁决，或本机无法验证                     |

**规则：报告与答辩里不许把 ⬜ 说成 ✅，也不许把 🟡 说成"已验证通过"。**

## 1 项目背景与课程目标

### 1.1 要解决的问题

学院课程网站每周要出一份访问报告：总访问量、独立 IP、TOP10 页面、5xx 分布、访问高峰。现在的做法是登录服务器手工 `tail` 日志、复制粘贴进 Excel，一次两小时，换台机器就复现不了。

本项目把它变成"一条命令交付"：五个 Shell 脚本 + 一组容器，串起 初始化 → 分析 → 部署 → 巡检 的闭环。

### 1.2 四条验收目标（课程 1.1，逐条对照）

| # | 目标    | 判定方式                                         | 当前状态                  |
| - | ----- | -------------------------------------------- | --------------------- |
| ① | 环境可复现 | clone 后 `./init.sh` + `./deploy.sh`，10 分钟内跑通 | init 侧 ✅，deploy 侧 ⬜   |
| ② | 分析可信任 | `analyze.sh` 指标与手工 `grep`/`awk` 误差为 0        | 🟡（见 3.2 与 4.2 的口径问题） |
| ③ | 服务可托管 | 容器化部署，重启后自动恢复，`compose ps` 显示 healthy        | 镜像侧 🟡，编排侧 ⬜          |
| ④ | 运行可观测 | 巡检脚本 + cron 告警，异常留下 `alert.log`              | ⬜                     |

### 1.3 交付物与评分构成（课程 7、8 章）

- 现场展示 15 分钟 = 演示 8 分钟 + 提问 7 分钟，**从 clone 开始，中途不切 PPT**；
- 设计报告固定 8 节（7.5）；验收清单 14 项（8.1）；
- 评分：过程与协作 25 / 功能实现 40（M1—M4 各 6，M5 与集成 16）/ 现场展示 25 / 文档 10。

> 这组数字决定了两件事：**M5 与集成占 16 分，比任何单个模块都重**；**过程与协作 25 分靠 Git 记录说话**，所以后文所有流程要求都不是形式主义。

## 2 整体架构与数据流

### 2.1 一句话架构

五个 Shell 脚本 + 一组容器，单向数据流：日志进 → 指标出 → 静态页展示 → 定时巡检。

### 2.2 数据流（标出每一段是否已实现）

```text
nginx 容器（非 root / nginx 用户，监听 8080）                        ✅ M3
   │  access_log /var/log/nginx/access.log（combined 兼容格式）
   ▼
data/logs/access.log        ← compose 卷挂载（必须可写）             ⬜ M4
   │
   ├─► analyze.sh ──► out/report.md      六类指标的可读报告           ✅ M2
   │              └─► out/summary.csv    11 行数据（metric,value）           ✅ M2
   │                       │
   │                       ▼
   │                 nginx /report/ → /usr/share/nginx/html/report    ✅ 配置就绪 / ⬜ 挂载待做
   │
   └─► check.sh（cron 调用）──► data/logs/alert.log   阈值告警        ⬜ M5

deploy.sh：build → up → 轮询等 healthy → 调 analyze.sh → 打印地址      ⬜ M5
crontab：每天出报告 + 定时巡检（两个任务，见 9.4）                     ⬜ M5
```

> 注意箭头上标的模块号：**能"读代码"的只有 M1/M2/M3**，M4/M5 目前是设计，不是实现。答辩时把两者说混，是"把计划当成果"，评委一问 `cat compose.yml` 就露。

### 2.3 模块依赖与关键路径

```text
M3 Dockerfile ✅ ──► M4 compose.yml ⬜ ★关键路径 ──► M5 deploy.sh ⬜
                              │                    └─► M5 check.sh ⬜（只依赖服务名）
M1 init.sh ✅ ────────────────┘
M2 analyze.sh ✅ ─────────────┘
```

- **M4 是关键路径**：`deploy.sh` 要等 compose 能起、`check.sh` 要等服务名定死，M4 晚一天全线晚一天。
- **M5 的 `check.sh` 可在接口冻结后并行**（只依赖 `WEB_SERVICE=web` 与容器命名规则）。
- **`deploy.sh` 必须等 M4 接口确定**才能集成，否则就是猜着写。

## 3 真实开发状态（2026-11-29 核实）

### 3.1 代码盘点

| 模块 | 文件                                             | 行数           | 状态 | 证据                                                   |
| -- | ---------------------------------------------- | ------------ | -- | ---------------------------------------------------- |
| M1 | `init.sh`、`.env.example`                       | 161 / 33     | 🟡 | 代码完整；本机 docker daemon 未运行，幂等用例本轮 SKIP 未复跑            |
| M2 | `analyze.sh`                                   | 309          | ✅  | 本轮实跑 `tests/run-tests.sh m2`：**32 通过 / 0 失败 / 0 跳过** |
| M3 | `Dockerfile`、`conf/nginx.conf`、`.dockerignore` | 42 / 61 / 15 | 🟡 | 配置完整；本机无 daemon，镜像构建与探活本轮未复跑                         |
| M4 | `compose.yml`                                  | —            | ⬜  | 文件不存在                                                |
| M5 | `check.sh`、`deploy.sh`、`conf/crontab`          | —            | ⬜  | 文件不存在                                                |
| 辅助 | `tests/fixtures/tiny.log`、`tests/run-tests.sh` | 8 行 / 215    | ✅  | 8 行固件逐行可手工核算                                         |

### 3.2 "47 项测试通过"到底指什么

**47 是 M1—M3 基线的断言总数，不是项目的最终测试总数。**

| 节               | 断言数    | 触发条件                | 本轮状态                                 |
| --------------- | ------ | ------------------- | ------------------------------------ |
| M1 `init.sh`    | 7      | 需要 `docker info` 成功 | 🟡 SKIP（daemon 未运行）                  |
| M2 `analyze.sh` | 32     | 纯文本处理，无需 docker     | ✅ 32/32 通过（4 分 15 秒，Git Bash fork 慢） |
| M3 `Dockerfile` | 8      | 需要 build + run      | 🟡 SKIP（daemon 未运行）                  |
| 合计              | **47** | —                   | 本轮可复现 32                             |

三点必须记住：

1. `docker info` 失败时脚本走 `skip` 分支，M1/M3 的 15 项**不会执行**——看到"0 失败"不等于"全过"，要看跳过数。
2. M4/M5 完成后**还要各加一节**，总数会变（预计 M4 8—12 项、M5 10—14 项）❓待定。
3. **47 项没有覆盖 `report.md` 的状态码分布表**——那张表存在已复现的列错位缺陷（4.2 第 ⑤ 条）。测试全绿不等于报告正确。

### 3.3 已复现的 M2 缺陷（本轮只登记，不改代码）

用三份自造日志在本轮实测，输出见 `out/`：

| 编号   | 现象                          | 复现输入                            | 实测输出                                                                |
| ---- | --------------------------- | ------------------------------- | ------------------------------------------------------------------- |
| D-01 | 状态码分布表**列错位**               | `tiny.log`                      | 表体为 `\| 3 \| 200 \| 2500.00% \|`——状态码列显示次数、次数列显示状态码、占比拿状态码当分子       |
| D-02 | `total_requests` 实为**非空行数** | 1 条有效 + 1 条 `garbage line here` | `total_requests=2`、`unparsed_lines=1`；2xx=1 但占比显示 50.00%，四类合计只有 50% |
| D-03 | 按小时聚合**跨日期合并**              | 24 日 10:00 与 25 日 10:30 各一条     | 小时表只有一行 `10:00 \| 2`                                                |
| D-04 | 峰值小时与小时表**自相矛盾**            | 2 条有效（10 点）+ 3 条坏行（11 点）        | 小时表 `11:00 = 3`、`10:00 = 2`，但结论写"峰值时段：10 点，共 2 次"                   |

D-04 的根因值得单独记：`calc_core` 里 `hour[]` 只在**通过校验后**累加（第 96 行 `next` 之后），而 `calc_details` 里小时统计用的是 `NF >= 4`（第 127 行）**独立一条规则**，不过滤坏行。两处口径不同，同一份报告里自然打架。

### 3.4 文档与代码的不一致（本轮已修 / 待修）

| 文档                        | 原表述                               | 事实                                  | 处置                  |
| ------------------------- | --------------------------------- | ----------------------------------- | ------------------- |
| `README.md`               | "当前为仓库初始化占位版本，脚本尚未实现"             | M1—M3 已实现                           | ❓本轮未改（属测试与文档负责人交付物） |
| `AGENTS.md` 1 节           | "当前状态（2026-11-19 仓库初始化）… 尚未 push" | 已有 21 个提交、远端同步                      | ❓本轮未改，列入待修清单        |
| `docs/workflow.md` 5.3    | "组长（在 bypass list 里）能直推"          | 规则集 `bypass_actors` 为空，无人可绕过        | 已在 v2.1 与 SPEC 更正   |
| `docs/workflow.md` 1、2.3  | "推送一律用 SSH"                       | HTTPS + PAT 同样可用                    | 已在 v2.1 更正          |
| `docs/collaboration.md` 七 | "远程仍为空"                           | 早已 push，`refs/heads/main = 596cc51` | ❓待修（一句话）            |
| 协作方案 v2.0 0.2             | "冲突时以 AGENTS.md 为准"               | 课程要求 > 技术契约 > 实现规约                  | 已在 v2.1 更正          |

## 4 M1—M5 职责与依赖

| 模块 | 职责（一句话）                         | 文件                                    | 输入                     | 输出                                                   | 依赖       | 状态 |
| -- | ------------------------------- | ------------------------------------- | ---------------------- | ---------------------------------------------------- | -------- | -- |
| M1 | 把裸 clone 变成可跑：查依赖、建目录、生成 `.env` | `init.sh`、`.env.example`              | 无                      | `.env`、`data/logs/`、`out/`、`conf/`、`init-report.txt` | 无        | 🟡 |
| M2 | 日志进、六类指标出                       | `analyze.sh`                          | `--log` 指定文件（支持 `.gz`） | `report.md`、`summary.csv`                            | 无（不需要容器） | ✅  |
| M3 | 造一个非 root、带健康检查的 web 镜像         | `Dockerfile`、`conf/nginx.conf`        | 构建上下文（仅 `conf/`）       | `logops-web` 镜像                                      | 无        | 🟡 |
| M4 | 一条命令起停服务，日志落盘，端口受控              | `compose.yml`                         | 镜像、`.env`              | 运行中的 `web` 服务、`data/logs/access.log`                 | M3       | ⬜  |
| M5 | 一键部署 + 定时巡检 + 定时出报告             | `check.sh`、`deploy.sh`、`conf/crontab` | `.env`、M1/M2/M4 的产物    | 可访问页面、`alert.log`、定时报告                               | M1、M2、M4 | ⬜  |

### 4.1 M2 的六类指标与产物对应关系

**六类指标 ≠ 五节报告 ≠ 十一个 CSV 字段**，三者是三个不同的切面，混着讲必然出错。

| 课程要求的六类指标   | `report.md` 落在哪                           | `summary.csv` 落成哪些键                 |
| ----------- | ----------------------------------------- | ----------------------------------- |
| ① 总请求数      | 表头 `总请求数` + `## 1 总览` 首行                  | `total_requests`                    |
| ② 独立 IP     | 表头 `独立 IP`                                | `unique_ips`                        |
| ③ TOP N URL | `## 2 TOP N URL`（完整 N 行）                  | 只有 TOP1：`top_url`、`top_url_count`   |
| ④ 状态码分布     | `## 3 状态码分布`（逐码）+ `## 1 总览`（按 2/3/4/5 归类） | 只有归类汇总：`status_2xx/3xx/4xx/5xx`     |
| ⑤ 5xx 明细    | `## 4 5xx 明细（按 URL）`                      | **无**（CSV 不承载明细）                    |
| ⑥ 按小时请求趋势   | `## 5 按小时请求趋势`（24 行柱状）+ 峰值结语              | 只有派生值：`peak_hour`、`peak_hour_count` |
| —（附加）       | 表头 `无法解析行`                                | `unparsed_lines`                    |

于是 `summary.csv` 是 **11 行数据 + 1 行表头**，其中 9 项是"独立可复核"的指标，另 2 项（`peak_hour_count`、`unparsed_lines`）是派生值／质量指标——`docs/risks.md` 那张"9 项零误差"表是这么来的，**不是漏了 2 项**。

## 5 Shell：本项目真用到的写法

只讲代码里出现的，不讲语法大全。每条都能在文件里指到行号。

### 5.1 骨架三行：为什么是这三行

```bash
#!/usr/bin/env bash      # ① 不写死 /bin/bash：Ubuntu 与 macOS 路径不同
set -euo pipefail        # ② -e 出错即停；-u 未定义变量报错；-o pipefail 管道任一段失败即失败
cd "$(dirname "$0")"     # ③ 锚定仓库根：cron 的 cwd 不是仓库根
```

- `init.sh:1,4,5`、`analyze.sh:11,12` 都是这三行。
- `-e` 的坑：`[[ 条件 ]] && 命令` 作为函数最后一句时，条件为假会让整个函数返回 1，在 `set -e` 下把脚本带走。所以本项目一律写 `if ... then ... fi`。
- `pipefail` 的坑：`tr -dc 'A-Za-z0-9' < /dev/urandom | head -c 16` 里 `head` 提前关管道，`tr` 收到 SIGPIPE 返回 141，整条管道失败。`init.sh:38-40` 改用 `cut -c1-16`（读完所有输入）避开。

### 5.2 参数解析：`while` + `case`（`analyze.sh:53-75`）

```bash
while [[ $# -gt 0 ]]; do
    case "$1" in
        --log) [[ $# -ge 2 ]] || { printf '[ERROR] 参数: --log 缺少值\n' >&2; usage; exit 2; }
               LOG_FILE="$2"; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *)  printf '[ERROR] 参数: 未知参数 %s\n' "$1" >&2; usage; exit 2 ;;
    esac
done
```

三个细节值得讲：

1. `shift 2` 而不是 `shift`——带值选项必须一次吞两个，否则下一次循环把值当选项。
2. 缺值检查在**取 `$2` 之前**：`$# -ge 2`，否则 `set -u` 直接报"未绑定变量"，报错信息对用户毫无用处。
3. 退出码分家：`--help` → 0，参数错 → 2，环境/依赖错 → 1。这是课程 4.4④ 的硬要求，也是验收第 4 项。

### 5.3 `while IFS=$'\t' read -r`：读 TSV 的正确姿势

`analyze.sh:221`、`233`、`245`、`256` 四处都在读 `$TMPD/*.tsv`：

```bash
while IFS=$'\t' read -r cnt u; do ... done < "$TMPD/top.tsv"
```

- `IFS=$'\t'`：只按 Tab 切，不让空格参与分词（URL 里可能有空格）。
- `read -r`：不解释反斜杠，否则 `\` 会被吃掉。
- 末尾 `< file` 而不是 `cat file | while`：后者在子 shell 里跑，循环内改的变量出了循环就丢。

### 5.4 整数百分比：不用 awk，用 bash 算术（`analyze.sh:159-167`）

```bash
pct() {
    local n="$1" t="$2" v
    [[ "$t" -le 0 ]] && { printf '0.00'; return 0; }
    v=$(( (n * 10000 + t / 2) / t ))          # 先放大 10000 倍再四舍五入
    printf '%d.%02d' $(( v / 100 )) $(( v % 100 ))
}
```

- 为什么不用 `awk 'BEGIN{printf "%.2f", n/t*100}'`：报告有 30+ 行，每行 fork 一次 awk，在 Windows 上能慢十倍。
- `(n * 10000 + t / 2) / t` 是整数四舍五入（加半个单位），不是简单截断。
- **`t` 传进来的分母是什么，决定了这张表的百分比合不合 100%**——见 4.1 与 D-02。

### 5.5 awk：一次扫描多指标（`analyze.sh:92-114`）

```awk
NF == 0 { next }                                        # 空行不计
{ total++
  if (NF < 9 || $9 !~ /^[0-9][0-9][0-9]$/) { bad++; next }   # 坏行单独计数后跳过
  ips[$1] = 1
  ...
}
END { for (x in ips) u++; ... }
```

四个知识点：

1. **三个条件缺一不可**：`NF < 9` 防字段不够；`$9 !~ /^\d{3}$/` 防字段够但状态码是 `-` 或 `x`。只用前者会把"9 个字段的垃圾行"算进统计。
2. **`ips[$1]=1` 再在 `END` 里数键**，比 `sort -u | wc -l` 省一次排序；`for (x in arr)` 的遍历顺序与插入顺序无关（gawk 与 mawk 还不同），所以**凡是要输出顺序的地方都不能靠它**。
3. **只用 POSIX awk 子集**：不用 `gensub()`、`asort()`、`match(s,r,arr)`、正则 `\s`。验收机 Ubuntu 22.04 默认是 mawk，这些一个都不支持。
4. **`substr($9,1,1)` 分 2/3/4/5 类**，而不是四个 `if ($9 ~ /^2/)`——一次取首字符，四次比较走完。

### 5.6 sort：确定性排序（`analyze.sh:140-147`）

```bash
awk -F'\t' '$1=="Q"{print $2"\t"$3}' "$TMPD/details.tsv" \
  | LC_ALL=C sort -k1,1nr -k2,2 | sed -n "1,${TOP_N}p"
```

- `-k1,1nr`：第 1 字段、数值、倒序。
- `-k2,2`：**次级键**。同分时按 URL 升序，保证两次运行结果一致；没有它，同分顺序取决于 awk 的哈希遍历，**gawk 与 mawk 会给出不同答案**。
- `LC_ALL=C`：按字节序排，不受系统 locale 影响（中文环境下 URL 排序会漂）。
- 用 `awk $1=="Q"` 分流而不是 `grep '^Q'`：`grep` 无匹配时返回 1，`pipefail` 下整条管道失败、脚本退出。awk 无匹配返回 0。

### 5.7 grep / sed：本项目的用法边界

| 用途             | 写法                               | 位置                             |                   |     |               |
| -------------- | -------------------------------- | ------------------------------ | ----------------- | --- | ------------- |
| 判断某键是否存在（不改文件） | `grep -q "^${key}=" "$ENV_FILE"` | `init.sh:94`                   |                   |     |               |
| 替换 `.env` 里的密码 | \`sed -i "s                      | ^DB_PASSWORD=.*                | DB_PASSWORD=${pw} | "\` | `init.sh:113` |
| 取第 N 行         | `sed -n '1p'`                    | `init.sh:130`、`analyze.sh:150` |                   |     |               |

- `grep -q` 的作用是**只判真假、不打印**，配合 `||`/`if` 用；单独放在 `set -e` 脚本里当语句用，匹配不到就退出。
- `sed -i` 在 GNU 与 BSD 上参数不同（macOS 要 `-i ''`）。本项目只跑 Ubuntu，够用；跨平台要写分支。
- **不要用 `sed -i` 去"补齐" `.env` 缺的字段**——那就破坏了"重复执行不改 `.env`"（见 `check_env_keys` 只警告不修改的设计）。

### 5.8 退出码与清理：`trap` 的真相

`analyze.sh:45-51`：

```bash
cleanup() {
    if [[ -n "$TMPD" && -d "$TMPD" ]]; then
        rm -rf "$TMPD" 2>/dev/null || true
    fi
    return 0
}
```


常见误解是"`trap EXIT` 的返回值会覆盖脚本退出码，所以要 `return 0`"。**这个说法不准确**，本轮用四个最小实验核实：

| 实验 | 命令 | 结果 |
|---|---|---|
| trap 返回 5，脚本 exit 0 | `f(){ return 5; }; trap f EXIT; exit 0` | `$? = 0`（**不覆盖**） |
| trap 返回 5，脚本 exit 3 | 同上，`exit 3` | `$? = 3`（**保留原值**） |
| trap 内命令失败，无 `set -e` | `f(){ false; }; trap f EXIT; exit 0` | `$? = 0` |
| trap 内命令失败，**有 `set -e`** | `set -e; f(){ false; }; trap f EXIT; exit 0` | `$? = 1`（**被改写**） |
| trap 内显式 `exit 7` | `f(){ exit 7; }; trap f EXIT; exit 0` | `$? = 7` |

结论（可以拿去答辩）：

1. bash 里 **EXIT trap 的"返回值"不改变退出码**，只有 trap 里显式 `exit N` 才改。
2. 真正的坑是 **`set -e` 在 trap 执行期间仍然生效**：清理动作失败会让"原本成功"的脚本以非 0 退出。
3. 所以关键不是 `return 0`，而是 **`rm ... || true`**——把"清理失败"变成不阻断。`return 0` 只让函数返回值可预期。
4. `docs/risks.md` R21 把一次"M2 四个用例假失败"归因于"trap 覆盖退出码"，本轮在同一环境（`safe-delete` 拦截 `rm`，结束时打印 `[safe-delete][SAFE_DELETE_INVALID_PATH]`）实跑 32 项全过、退出码 0，**说明该归因不成立**；当时的真实原因没有留下证据，无法确认，标 ❓。

## 6 Docker：镜像、容器与 Dockerfile

### 6.1 三个概念别混

| 概念 | 是什么 | 命令 |
|---|---|---|
| 镜像 image | 只读模板，分层叠加 | `docker images` |
| 容器 container | 镜像 + 一层可写层 + 一个主进程 | `docker ps -a` |
| 卷 volume / 绑定挂载 | 数据放在容器可写层之外，删容器不丢 | `docker inspect -f '{{json .Mounts}}'` |

**容器的生命周期 = 主进程（PID 1）的生命周期**。`CMD ["nginx","-g","daemon off;"]`（`Dockerfile:42`）里那个 `daemon off` 就是让 nginx 留在前台当 PID 1；去掉它，nginx 转后台、前台进程退出、容器立刻 `Exited`。

### 6.2 Dockerfile 逐行（`Dockerfile`，42 行）

| 行 | 指令 | 说明 | 状态 |
|---|---|---|---|
| 11 | `FROM nginx:1.27-alpine` | alpine 自带 busybox `wget`，healthcheck 不用额外装包；Debian 版两者都没有 | 🟡 |
| 16 | `COPY conf/nginx.conf /etc/nginx/nginx.conf` | 覆盖默认配置 | ✅ |
| 19-25 | `RUN printf ... > index.html` | 生成首页，给人工确认与探活一个目标 | ✅ |
| 30-31 | `mkdir -p /var/log/nginx /var/cache/nginx && chown -R nginx:nginx /var/cache/nginx /usr/share/nginx/html` | 只给"需要写的目录"授权；日志目录见 7.1 | ✅ |
| 33 | `USER nginx` | 之后所有进程都是 uid 101；验收第 8 项靠它 | ✅ |
| 35 | `EXPOSE 8080` | **只是文档性声明**，不做端口映射；映射在 compose 或 `-p` | ✅ |
| 39-40 | `HEALTHCHECK ... wget -q -O /dev/null http://127.0.0.1:8080/healthz` | `--interval=10s --timeout=3s --start-period=5s --retries=3` | 🟡 |
| 42 | `CMD ["nginx","-g","daemon off;"]` | exec 形式，nginx 直接收信号，`docker stop` 能优雅退出 | ✅ |

**分层与缓存**：`COPY conf/` 放在 `RUN` 创建首页之前、`chown` 放在之后，是为了让"改配置"只失效后两层。当前镜像只有 5 层左右，收益不大，但这是习惯问题——**改配置不该触发重新下载基础镜像**。

### 6.3 多阶段构建：本项目**不做**（评估结论，不是偷懒）

课程把多阶段构建列为选做，目标是"把镜像从 300MB 压到 100MB 以内"。评估三步：

1. 多阶段省的到底是什么？**构建期依赖**（编译器、包管理器缓存、源码）。丢掉的 stage 不进最终镜像。
2. 本项目有没有构建期依赖？**没有**。最终镜像 = 官方 nginx + 一个 conf + 一个 html，没有任何编译步骤。
3. 所以加一个 `FROM ... AS builder` 再 `COPY --from=builder` 只是把同样两个文件搬一遍，**体积一分不减**，还多一层认知负担。

另外，选做的量化目标（<100MB）**已经由基础镜像选择达成**：v2.0 记录实测 73.7MB（🟡 该数字来自 11-26 的记录，本轮无 daemon 未复验）。

结论：报告里"不足与改进"可以写"评估后放弃多阶段构建，因为没有构建期产物可丢"，这比硬做一个空 stage 得分更高——**评委问的是判断力，不是指令数量**。❓若老师明确要求演示多阶段，再补一个"假 builder"演示分层，并注明"本项目无实际收益"。

### 6.4 非 root 运行的三处配套（缺一个就起不来）

| 需要改 | 默认值 | 为什么 | 位置 |
|---|---|---|---|
| `listen 8080` | 80 | 不依赖运行时 capability 与宿主 sysctl（见 7.2） | `conf/nginx.conf:36` |
| `pid /tmp/nginx.pid` | `/var/run/nginx.pid` | `/var/run` 属主 root，uid 101 不可写 | `conf/nginx.conf:8` |
| 五个 `*_temp_path` → `/tmp` | `/var/cache/nginx/*` | 同上 | `conf/nginx.conf:19-23` |

报错长相：`bind() to 0.0.0.0:80 failed (13: Permission denied)`、`open() "/var/run/nginx.pid" failed (13: Permission denied)`、`mkdir() "/var/cache/nginx/client_temp" failed (13: Permission denied)`。**三种 13 号错误长得一样，要看清路径才知道缺哪一处。**

## 7 Nginx / Compose / 端口 / 卷

### 7.1 `access.log` 的符号链接：机制与四种解法

**事实**（Dockerfile:28-29 注释已记，`docker run nginx` 后 `ls -l /var/log/nginx` 可验 🟡）：官方镜像里

```
/var/log/nginx/access.log -> /dev/stdout
/var/log/nginx/error.log  -> /dev/stderr
```

所以 `docker logs <容器>` 能看到访问日志，而 `data/logs/` 永远是空的。

**绑定的挂载会"盖住"符号链接**：`-v ./data/logs:/var/log/nginx` 是用宿主目录**替换整个目录**，镜像层里那两个符号链接看不见了，nginx 于是写真实文件。这才是"日志落盘"的机制，而不是"符号链接被删除"。

解法不止一种，代价不同——**不要对外说"必须挂整个目录"**：

| 方案 | 写法 | 优点 | 代价 |
|---|---|---|---|
| A 挂整个目录（本项目计划） | `./data/logs:/var/log/nginx` | 一次解决 access + error；支持 logrotate | 需处理目录 uid 权限（7.3） |
| B 只挂单个文件 | `./data/logs/access.log:/var/log/nginx/access.log` | 权限问题最小 | **宿主机文件必须先存在**，否则 docker 建同名目录 → nginx 报 `Is a directory` |
| C 改配置里的日志路径 | `access_log /var/log/nginx/logs/access.log;` + 只挂子目录 | 目录结构干净 | 改 `conf/nginx.conf`，需同步 SPEC |
| D 不落文件，收 stdout | 保留符号链接，用 `docker compose logs` 或 logging driver 收集 | 零权限问题 | 需要额外导出步骤，`analyze.sh` 不能直接读文件 |

选 A 的理由是"一条 data/logs 同时给 analyze 和 logrotate 用"，属于工程取舍；B/C/D 在别的前提下都成立。❓最终方案随 M4 冻结时确认，已写入 `docs/PROJECT_SPEC.md` 决策表。

### 7.2 低于 1024 的端口：不是"绝对不行"

三句话把这件事说准：

1. **默认规则**：Linux 上 <1024 的端口需要 `CAP_NET_BIND_SERVICE` 特权（内核参数 `net.ipv4.ip_unprivileged_port_start`，默认 1024）。
2. **但"非 root 一定绑不了"是错的**，至少四条路能绑 80：
   - 给二进制加 capability：`setcap cap_net_bind_service=+ep /usr/sbin/nginx`；
   - 调低 sysctl：`sysctl -w net.ipv4.ip_unprivileged_port_start=0`（compose 可用 `sysctls:` 传）；
   - compose 里 `cap_add: [NET_BIND_SERVICE]`；
   - systemd socket activation 由 root 开端口再交给非 root 进程。
   - 容器场景另有一条：Docker 默认 capability 集合本就包含 `NET_BIND_SERVICE`，因此"默认配置的容器里非 root 绑 80 常常是可行的"，但这依赖运行时版本与是否 `--cap-drop`，**不可当作可移植前提**（🟡 本机 daemon 未运行，未实测）。
3. **本项目选 8080 的真实理由是"可移植"**：不依赖宿主 sysctl、不依赖运行时给不给 capability、验收机换一台也不用改。**这是取舍，不是物理限制。**

相似地，官方 `nginxinc/nginx-unprivileged` 镜像默认监听 8080，也是同一个取舍。

### 7.3 `chmod 777` 不是写日志的必要条件

写日志只要求一件事：**容器内进程的 UID 对目标目录有写权限**。达到它有四种做法：

| 做法 | 命令 | 评价 |
|---|---|---|
| 宿主目录 777（`init.sh:81` 现做法） | `chmod 777 data/logs` | 最省事；**任何本机用户都能往里写**，等于允许伪造访问记录 |
| 宿主目录 chown 给容器 UID | `chown -R 101:101 data/logs` | 干净；缺点是换镜像/换 UID 要重来 |
| compose 用宿主 UID 跑容器 | `user: "1000:1000"` | 可控；但要同步 `pid`/`temp_path` 的写权限 |
| 不 bind mount，改收 stdout | 见 7.1 方案 D | 绕开权限，但改数据流 |

`init.sh` 选 777 是"能跑优先"，**它把权限问题换成了安全问题**；报告"不足与改进"里应写这一条。回滚预案：若验收机对 777 敏感，改成 `chown 101:101`，`init.sh` 一行改动。

验证命令（不要只看命令返回码）：

```bash
docker exec <容器> sh -c 'echo probe >> /var/log/nginx/access.log; echo $?'
```

### 7.4 compose 里日志限制 ≠ `access.log` 轮转

两个完全不同的东西，常被写成一句：

| 对象 | 谁在写 | 谁管大小 | 配置 |
|---|---|---|---|
| `*-json.log`（容器 stdout/stderr） | dockerd | `logging.options.max-size` / `max-file` | compose `logging:` 段，`.env` 的 `LOG_MAX_SIZE` / `LOG_MAX_FILE` |
| `data/logs/access.log`（bind mount 里的真实文件） | 容器内 nginx | **没人管**，会一直长 | 宿主 logrotate 或 cron 清理（课程选做 2） |

**结论**：`max-size: 10m` 只能防"`docker logs` 把磁盘写满"，**管不到 access.log**。要在报告里写清这句，否则评委会问"那你的 access.log 怎么轮转"，答"配了 max-size"就是错的。

### 7.5 端口映射与访问链路

```text
浏览器 → 宿主 ${WEB_PORT}(8080) → [docker-proxy/iptables] → 容器 8080 → nginx server{ listen 8080 }
```

- 映射语法 `"${WEB_PORT}:8080"`：左宿主、右容器。写反了会得到一个"能连上但没有响应"的端口。
- 容器内端口必须与 `conf/nginx.conf:36` 的 `listen` 一致；不一致 → 502 或连接被拒，而 `compose ps` 仍显示 Up。
- 只暴露一个端口（课程 M4 要求）：`ports` 只写 web，不给 db 写 `ports`（要连就用 compose 内部网络的服务名）。

## 8 健康检查、容器状态与重启策略

### 8.1 三件事分开看

| 名词 | 由谁决定 | 表现 | 会不会自动重启 |
|---|---|---|---|
| 容器运行状态 | 主进程在不在 | `Up` / `Exited (1)` / `Restarting` | 配合 restart policy 会 |
| healthcheck 结果 | 探针命令的退出码 | `healthy` / `unhealthy` / `starting` | **不会** |
| restart policy | `restart: always\|unless-stopped\|on-failure` | 只在**主进程退出**时触发 | 是 |

三个直接推论：

1. `compose ps` 显示 `Up (unhealthy)` = 进程活着但服务不可用。**这是最危险的假象**，验收第 9 项看的就是这个。
2. `restart: always` 救不了"进程活着但假死"（例如 worker 卡死、磁盘满导致 500）——因为主进程没退出。
3. 所以 `deploy.sh` 必须**轮询 healthy**（`docker inspect --format '{{.State.Health.Status}}'`），而不是只看 `ps` 里有没有 Up。

### 8.2 `depends_on` 到底保证什么

| 写法 | 语义 |
|---|---|
| `depends_on: [db]`（短语法） | 只保证**创建/启动顺序**：先启动 db 容器，不等它就绪。等价 `condition: service_started` |
| `condition: service_started` | 同上 |
| `condition: service_healthy` | 等被依赖服务**自己的 healthcheck** 变 healthy |
| `condition: service_completed_successfully` | 等它成功退出（一次性任务，如迁移脚本） |

- 短语法**不能**保证"db 已接受连接"。课程 7.3 明问这条。
- `service_healthy` 也有边界：探针通过 ≠ 应用可服务（探针可能只打了 `/healthz`）。
- 本项目当前**没有 db 服务**（`.env.example` 保留 `DB_*` 字段只为对齐课程 M1 表述），所以这条主要用在"web 依赖 db"的假设设计与答辩解释上 ❓若后续加 db，必须用 `service_healthy` + 自己的探针。

### 8.3 healthcheck 参数为什么是这四个值

`Dockerfile:39-40`：`--interval=10s --timeout=3s --start-period=5s --retries=3`

- `start-period=5s`：启动期的失败**不计入** retries。nginx 冷启动通常 <1s，5s 足够；设成 0 会在慢机器上直接判死。
- `timeout=3s` < `interval=10s`：否则探针自己超时叠加，状态在 starting/unhealthy 之间抖。
- `retries=3`：连续 3 次失败才转 `unhealthy`，避免一次抖动就翻脸。
- 探针打 `/healthz`（`conf/nginx.conf:48-52` 里 `access_log off`）：否则每 10 秒一条 `"GET /healthz"`，一天 8640 条伪请求，`analyze.sh` 的总访问量直接虚高（风险 R24）。

## 9 cron / check.sh / deploy.sh 的设计

### 9.1 两个定时任务是两件事，别合并

| 任务 | 命令 | 产出 | 失败表现 |
|---|---|---|---|
| **每天出报告** | `analyze.sh --log data/logs/access.log --out out/$(date +\%F)` | 当天 `report.md` + `summary.csv` | 报告缺失／为空 |
| **定时巡检** | `check.sh` | `alert.log` 追加一行 + 退出码 | 退出码非 0 |

课程 M5 只点名"巡检告警"，但项目目标 ① 写的是"每天自动出报告"。**只挂 `check.sh` 的 cron，等于没有"每天出报告"**。❓是否两条都挂，待团队与老师确认（建议两条都挂，成本一个 crontab 文件）。

### 9.2 cron 的三条硬约束

```cron
# 分 时 日 月 周  命令（全部绝对路径）
5 1 * * *  cd /home/xxx/logops && /bin/bash ./analyze.sh --log /home/xxx/logops/data/logs/access.log --out /home/xxx/logops/out/$(date +\%F) >> /home/xxx/logops/data/logs/cron-analyze.log 2>&1
*/5 * * * * cd /home/xxx/logops && /bin/bash ./check.sh >> /home/xxx/logops/data/logs/cron-check.log 2>&1
```

1. **绝对路径**：cron 的 `PATH` 通常只有 `/usr/bin:/bin`，`docker` 常在 `/usr/bin` 但 compose 插件路径未必在。
2. **`%` 必须转义成 `\%`**：crontab 里 `%` 是换行分隔符，`date +%F` 不转义会被截断。
3. **重定向到文件**：cron 的 stdout 会发本地邮件，容器里没有 MTA 就静默丢掉；不重定向等于没有日志。

验证方式（不要等第二天）：`env -i /bin/bash -c './check.sh'; echo $?` —— 用空环境模拟 cron。

### 9.3 check.sh 的判定项与阈值

| 判定项 | 命令 | 阈值来源 | 判据 |
|---|---|---|---|
| 磁盘 | `df -P /` 取第 5 列去 `%` | `DISK_THRESHOLD=80` | `> 80` → 告警 |
| 内存 | `free` 算 used/total | `MEM_THRESHOLD=90` | `> 90` → 告警 |
| 容器 | `docker compose ps` 里 `web` 是否 running | `WEB_SERVICE=web` | 不在 running → 告警 |
| 端口 | `ss -ltn` 是否有 `${WEB_PORT}` | `.env` | 没监听 → 告警 |

设计要点：

- 阈值**从 `.env` 读**，不写死——否则验收时"把阈值调到 1 触发告警"这条演示做不出来。
- 所有判定跑完再 `exit`，不要第一条失败就 `exit 1`（否则一次只报一个问题，排查要跑多次）。用 `rc=0` 累积。
- 写 `alert.log` 的格式固定：`时间戳 + 类型 + 实测值 + 阈值`，方便事后 `grep`。
- **必须验证"告警分支真的会执行"**：`docker stop` 后 `./check.sh; echo $?` 得 1。一条从没被触发过的分支，等于没写（这是本项目最容易踩的"假通过"）。

### 9.4 deploy.sh 的编排与"回滚"的真实含义

正常路径（五步，每步失败都要能指出是哪一步）：

```text
1 校验前置：.env 存在、docker daemon 可连、WEB_PORT 未被占用
2 docker compose build
3 docker compose up -d
4 轮询 healthy（自带超时，如 60s × 1s）
5 analyze.sh → 打印 http://localhost:${WEB_PORT}/ 与产物路径
```

四个设计约束：

| 约束 | 原因 |
|---|---|
| 不用 `docker compose up --wait` | 旧版 compose 不认这个 flag，验收机报 `unknown flag`（风险 R15） |
| 自己轮询 `--format '{{.State.Health.Status}}'` | 只依赖 `docker inspect`，任何版本都有 |
| 端口占用要在 build 之前查 | 否则白 build 一次，浪费 1 分钟 |
| 失败必须有明确报错 + 非 0 退出码 | 课程 4.4⑤："不允许静默成功" |


**"回滚"要写清定义，不要写成"删除所有卷和数据"**：

| 失败点 | 正确动作 | 错误动作 |
|---|---|---|
| build 失败 | 保留旧容器（若有），报错退出，不动数据 | `down -v`、`prune -a` |
| up 后不 healthy | `docker compose down --remove-orphans`（**保留卷与 bind mount**），导出 `docker logs` 到最后 100 行，exit 1 | `down -v`（见 9.5） |
| analyze 失败 | 保留已起服务（服务本身是好的），报"报告未生成"，exit 1 | 把服务也删掉 |

若要做到"退回上一可用版本"，前提是**保留旧镜像 tag**：build 时打 `${IMAGE_TAG}`，失败时用上一个 tag 重新 `up -d`。没有旧 tag 时，诚实的说法是"停机并报错"，不是"回滚"。

### 9.5 `down` 与 `down -v` 的确切差别

| 命令 | 删容器/网络 | 删 named volume | 删 bind mount 里的宿主文件 |
|---|---|---|---|
| `docker compose down` | 是 | **否** | **否** |
| `docker compose down -v` | 是 | **是（不可逆）** | **否** |

两条容易搞错的推论：

1. 本项目日志走 **bind mount**，`down -v` **删不掉** `data/logs/`——所以"用 down -v 清干净"是错的。
2. 但 `down -v` 会删掉 `volumes:` 里声明的 db 卷。课程 M4 允许 db + volume 持久化，一旦这么配，`-v` 就是删库。**验收现场只敢 `down`**。

## 10 跨模块接口契约（改一处崩三处）

完整版在 `docs/PROJECT_SPEC.md`，这里是"改之前必须看一眼"的清单：

| 契约 | 谁产出 | 谁消费 | 破了会怎样 | 状态 |
|---|---|---|---|---|
| 日志字段位置 `$1 IP / $4 [time / $7 URL / $9 status` | `conf/nginx.conf:26-28` `log_format main` | `analyze.sh` 全部 awk | 指标全错**且不报错** | ✅ |
| `summary.csv` 的 11 个键名 | `analyze.sh:268-284` | 报告、看板、验收核对 | 下游取不到值 | ✅ 冻结 |
| `report.md` 五节标题与表头顺序 | `analyze.sh:196-266` | 验收"报表完整"、`run-tests.sh` 的 3 条断言 | 断言失败 | ✅（但表体列序有 D-02 缺陷） |
| `.env` 键名 | `.env.example` | `init.sh`、compose、`check.sh` | 变量为空 → 容器起不来／阈值失效 | ✅ |
| `WEB_SERVICE=web` | `.env.example:17` | compose `services:` 名、`check.sh` | check 永远报"未运行" | ✅（名已定，compose 待建） |
| 容器内端口 `8080` | `conf/nginx.conf:36` + `Dockerfile:35` | compose `ports` | 映射到不存在的端口 → 502 | ✅ |
| 产物路径 `out/report.md`、`out/summary.csv` | `analyze.sh` | compose 挂载、README、验收按名查找 | 页面空白／验收失败 | ✅ |
| `data/logs/alert.log` | `check.sh` | 验收第 11 项、演示 | 无法证明告警 | ⬜ |

## 11 常见错误与技术取舍

### 11.1 已经踩过的（有现象、有根因）

| 现象 | 根因 | 处置 | 出处 |
|---|---|---|---|
| `bash\r: No such file or directory` | `.sh` 被存成 CRLF | `.gitattributes` 强制 LF；Windows 设 `core.autocrlf input` | R5 |
| clone 后 `./init.sh: Permission denied` | Windows `core.filemode=false` 不记录执行位 | `git update-index --chmod=+x`，`git ls-files -s` 必须是 `100755` | R23（已修正为 100755） |
| 脚本跑到一半静默退出 | 管道里某个命令不存在（127）或提前关管道（141），`set -e` 直接带走 | `command -v` 先判断；`\|\| true` 兜底 | R7、R20 |
| 容器 `Up` 但页面 502 | 进程起来、服务未就绪 | healthcheck + 轮询 healthy | R13 |
| `data/logs/access.log` 永远是空的 | 官方镜像里它是 `/dev/stdout` 的符号链接 | 挂载覆盖（7.1） | R11 |
| 容器起不来，日志里 `Permission denied (13)` | 非 root 写不了 `pid`/`temp_path`/日志目录 | 三处配套（6.4）+ 目录权限（7.3） | R12、R14 |
| `compose` 报警告 `the attribute version is obsolete` | 写了 `version:` 字段 | 删掉，V2 起不需要 | R15 |
| 同一份日志两次跑出不同顺序 | `sort` 只给了主键，同分顺序不定 | 加次级键 `-k2,2` + `LC_ALL=C` | `analyze.sh:140-147` |

### 11.2 本轮新发现（详见 3.3）

| 编号 | 一句话 | 影响 | 建议动作 |
|---|---|---|---|
| D-01 | 状态码分布表三列错位 | 验收第 5/6 项现场翻车风险最高 | 脚本开发 B 提 PR 修 `analyze.sh:233-235`，并补一条断言 |
| D-02 | `total_requests` 是"非空行数" | 报告与手工 `wc -l` 对得上，但与"请求数"这个词对不上 | 先统一口径（SPEC），再决定改字段还是改措辞 |
| D-03 | 按小时聚合跨日期合并 | 多天日志的趋势图失去意义 | 口径写清；若要按天，需新增字段（PROPOSED） |
| D-04 | 峰值小时与小时表矛盾 | 同一份报告自相矛盾，一问就露 | 统一 `calc_core` 与 `calc_details` 的行过滤条件 |

**本轮不改 M2 代码**：D-01—D-04 只登记，改动由 B 在接口冻结后按 SPEC 提 PR，避免"边定契约边改实现"。

### 11.3 值得写进报告的三个取舍

| 取舍 | 选了什么 | 放弃的另一边 | 一句话理由 |
|---|---|---|---|
| 分脚本还是一个大脚本 | 五个脚本，各管一段 | 一个 `run.sh` 打天下 | 谁改哪块就讲哪块，答辩第 14 项靠这个 |
| 非 root 还是 root | 非 root + 8080 | root + 80 | 安全默认值；代价是端口要改、目录要授权（7.2/7.3） |
| 阈值 80/90 还是更低 | 80% / 90% | 70% / 80% | 磁盘 80% 是告警而非故障线；更严会天天误报，cron 告警疲劳比不告警更糟 |

## 12 答辩知识与操作命令

### 12.1 一页命令速查（现场可能被要求当场敲）

```bash
# 环境
docker info | head -5                       # daemon 是否在
docker compose version                      # 插件是否在
df -T . | tail -1                           # 是否 ext4（不是 9p/drvfs）

# M1
./init.sh && ./init.sh                      # 第二次应打印「.env 已存在，跳过」
sha256sum .env                              # 两次之间不变

# M2
./analyze.sh --log data/logs/access-sample.log --top 10 --out out
awk '$9 ~ /^5[0-9][0-9]$/' data/logs/access-sample.log | wc -l    # 手工核 5xx

# M3
docker build -t logops-web:1.0 .
docker run -d --name t -p 18099:8080 logops-web:1.0
docker exec t whoami                                              # nginx
docker inspect --format '{{.State.Health.Status}}' t              # healthy
curl -sS -o /dev/null -w '%{http_code}\n' http://localhost:18099/  # 200

# M4（待实现）
docker compose config >/dev/null && echo ok
docker inspect -f '{{json .Mounts}}' $(docker compose ps -q web)

# M5（待实现）
./check.sh; echo $?                          # 0
docker stop $(docker compose ps -q web); ./check.sh; echo $?      # 1
tail -3 data/logs/alert.log
```

### 12.2 课程 7.3 四类问题：按本项目真实情况准备答案

| 类别 | 问题 | 答案要点（含行号/命令） |
|---|---|---|
| 脚本 | `init.sh` 第二次为什么不覆盖 `.env`？哪一行保证？ | `init.sh:104` `if [[ -f "$ENV_FILE" ]]` → 只调 `check_env_keys`，只警告不写 |
| 脚本 | `grep` 没匹配到时脚本会怎样？ | 分流没用 `grep`，用 `awk '$1=="Q"'`（无匹配返 0），避开 `pipefail` + `grep` 返 1 |
| 脚本 | 日志是 `.gz` 要改哪里？ | 只改 `setup_reader`（`analyze.sh:77-87`），按后缀选 `gzip -dc`；awk 一行不动 |
| 容器 | 为什么这个基础镜像？换 alpine 有什么问题？ | 已是 alpine：自带 busybox wget、体积 73.7MB（🟡 旧记录）；Debian 版既无 curl 也无 wget，healthcheck 要额外装包 |
| 容器 | 容器里 `whoami` 是谁？怎么改成非 root？ | `nginx` / uid 101，靠 `Dockerfile:33` `USER nginx` + 三处配套 |
| 容器 | healthcheck 检查的是什么？为什么 wget？ | HTTP 200（服务可用性），不是进程存在性；alpine 自带 wget，不需要装 curl |
| 编排 | `depends_on` 能保证 db 就绪吗？ | 不能，短语法只保证启动顺序；要 `condition: service_healthy`，且被依赖方要有 healthcheck（8.2） |
| 编排 | `down` 与 `down -v` 差在哪？验收敢执行哪个？ | `-v` 删 named volume 且不可逆；bind mount 反而不受影响；只敢 `down`（9.5） |
| 编排 | `max-size` 管得住 `access.log` 吗？ | 管不住，它只管 dockerd 写的 json 日志；access.log 要宿主 logrotate（7.4） |
| 协作 | 这个模块是谁写的？解释这段逻辑 | 每人按第 13 章路线准备本模块 3 个行号级问题 |

### 12.3 三个必须能当场画出来的图

1. 2.2 的数据流（每个箭头的载体：文件？挂载？管道？）
2. 2.3 的模块依赖（谁卡谁）
3. 7.5 的端口链路（浏览器 → 宿主端口 → 容器端口 → listen）

## 13 读代码的四十分钟路线

1. **5 分钟** `README.md` + 本文 2.2，知道三条命令与数据流
2. **5 分钟** 跑 `./tests/run-tests.sh m2`，看"通过/失败/跳过"三种输出长什么样
3. **10 分钟** 读自己模块的 `main()`，只顺着调用往下走，不看细节
4. **10 分钟** 读自己模块的核心函数（M1→`make_dirs`/`ensure_env`；M2→`calc_core`/`calc_details`；M3→`Dockerfile` 全文）
5. **5 分钟** 对照第 10 章，确认自己模块消费了谁的输出、产出了谁要用的东西
6. **5 分钟** 打开 `docs/PROJECT_SPEC.md` 的决策表，找到与自己模块相关的 PROPOSED 条目

做完交一份 ≤300 字笔记到 `docs/module-notes/<模块>.md`：一句话概括 + 2 个关键行号 + 1 条改进建议（见协作方案 v2.1 4.3）。

## 14 待验证与待确认（本文档不假装知道的部分）

| 项 | 为什么不确定 | 怎么验证 |
|---|---|---|
| M1 7 项 / M3 8 项断言 | 本机 docker daemon 未运行，本轮 SKIP | 起 daemon 后 `./tests/run-tests.sh m1` 与 `m3`，记录通过/失败/跳过三个数 |
| 镜像体积 73.7MB | 来自 v2.0 的 11-26 记录 | `docker images logops-web:1.0 --format '{{.Size}}'` |
| mawk 与 gawk 结果一致 | 本机只有 gawk 5.4.0，无 mawk | `sudo apt install mawk` 后 `AWK=mawk` 双跑 `diff` 两份 `summary.csv` |
| Docker 默认 capability 能否让非 root 绑 80 | 依赖运行时版本，本机无法实测 | 在验收机 `docker run --rm -u 101:101 -p 18080:80 nginx:1.27-alpine` 试 |
| 多阶段构建的真实收益 | 本项目无构建期产物，理论上为 0 | 若老师要求，做一个对照 build 并记录体积差 |
| 12-07 是否为最终答辩日 | 课程 docx 与 `docs/requirements.md` 均无具体日期 | 向任课教师确认，回填协作方案 v2.1 第 7 章 |
| `docs/risks.md` R21 的真实根因 | 当时的失败无留存证据 | 保留"归因不成立"的结论，等复现 |
