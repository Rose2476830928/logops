# 彩排工作计划与展演形式 —— scripts-b（lsy，2026-12-04）

## 1 功能认知

- **本阶段我负责**（规约 §8，rc1 之后）：`analyze.sh` 的测试与后续修复、m2 测试节、10 万行核对。归属证据 = 1 份测试报告（本文）+ 1 个测试/修复代码 PR（≥2 条断言）+ 在别人 PR 里留 1 条实质评审。
- **我不碰什么**：`init.sh`/`deploy.sh`（yy）、`compose.yml`/`Dockerfile`/`conf/nginx.conf`（zy）、`check.sh`/`conf/crontab`/`tools/genlogs.sh`（rxa）、`tests/run-tests.sh` 框架与 README（zww，我只往 m2 节加断言、走 test PR）。`docs/team/reports/` 只放本人这一份。
- **必答题对应的代码事实**（文件:行号，均在 main `a1a00f6` 核实存在）：
  - `analyze.sh:96` —— 坏行唯一判定 `NF < 9 || $9 !~ /^[0-9][0-9][0-9]$/`。四类占比分母用 `TOTAL`（非空行，含坏行），而 2xx~5xx 只累加可解析行（`analyze.sh:99-102`），所以**含坏行时四类占比之和 <100%**——这就是必答题①"为什么必须合计 100%"的根：分母必须换成有效请求数（=TOTAL-BAD），否则口径不一致。实测：`/tmp/rb-d01.log` 两行（1 好 1 坏）得 2xx=1、total=2 → 占比 50%，四类合计 50%（见第 4 节）。**当前分母尚未改，D-01 状态 OPEN，见第 3 节。**
  - `analyze.sh:90-116` `calc_core()` 算九个汇总值；`analyze.sh:120-156` `calc_details()` 把四类明细带 Q/S/E/H 前缀写 `details.tsv` 再各自 `LC_ALL=C sort`。两遍扫描的理由：汇总要在 awk 的 `END` 同时拿全计数，明细要按各自键排序，分开可让 core 的坏行判定被复用。
  - `analyze.sh:235` —— D-02 修复点：`read -r u cnt` 与生成端 `:133` 的 `S\tcode\tcount` 顺序一致；修复前是 `read -r cnt u`，首行 `| 3 | 200 | 2500.00% |`，修复后 `| 200 | 3 | 37.50% |`。
  - `analyze.sh:113` + `:129-130` —— D-04 修复点：峰值同分取小时最小者（`hour[h] > pc || (hour[h]==pc && h < ph)`），小时统计并入好行分支复用 `:96`，不再用独立的 `NF>=4`。
- **我的判断（该改/不该改）**：`analyze.sh:215-216` 占比分母**该改**（D-01 方案 A：保留 `total_requests` 键名与语义，另加"有效请求数"并把四类占比分母换成它），但当前仍是 `pct "$S2" "$TOTAL"`，属 ④待裁决，**本轮不改代码**——改分母要同步 SPEC §5、CSV 说明与 36 项断言，不能边裁决边改。`total_requests` **不该改名**：11 键已冻结，改名打断全部下游引用。`analyze.sh:274` 的 CSV 键名/行数**不改**：任何增删都会打断 47 项基线与验收矩阵。

## 2 实现计划/测试计划

### 2.1 测试计划（5 步，每步一条可复制命令 + 期望 + 依赖）

| # | 步骤 | 可复制命令 | 期望结果 | 依赖 |
|---|---|---|---|---|
| 1 | 同步工作区到最新 main | `git switch main && git pull --ff-only` | Fast-forward；`git rev-parse --short HEAD` = a1a00f6；全量断言 51/51（m1 7 + m2 36 + m3 8） | 无 |
| 2 | m2 基线复跑（当前 main） | `./tests/run-tests.sh m2; echo "rc=$?"` | 36 通过 / 0 失败 / 0 跳过，rc=0；不是 32 | 步骤 1 |
| 3 | D-02/D-04 回归断言核对 | `grep -n '状态码表首行\|坏行' tests/run-tests.sh && ./tests/run-tests.sh m2; echo "rc=$?"` | 至少 4 条新断言（表头列序、首行三列语义、坏行场景、小时表最大值==峰值次数）仍在；36 全过 | 步骤 1；D-02/D-04 已合入 main |
| 4 | 10 万行 9 项零误差复跑 | `awk 'BEGIN{for(i=0;i<100000;i++)printf "...";print "garbage line here"}' > /tmp/big.log && ./analyze.sh --log /tmp/big.log --top 10 --out /tmp/out && cat /tmp/out/summary.csv` | 9 项手工值与 CSV 全等、diff 为空；峰值同分取 `00`；本次实测 12.8s | 步骤 1；Linux 引擎（Git Bash 慢） |
| 5 | D-01 占比口径修复（待裁决后） | `./analyze.sh --log /tmp/d01.log --top 3 --out /tmp/o && grep -A6 '## 1 总览' /tmp/o/report.md` | 四类占比合计 100.00%，分母改为有效请求数；**裁决前不执行** | D-01 裁决（第 3 节） |

- 失败退路：报错先看 `analyze.sh` 退出码（0 成功 / 1 读取失败 / 2 参数错）；`-bash: ./analyze.sh: Permission denied` 用 `git ls-files -s analyze.sh` 确认为 100755；10 万行核对在 Git Bash 下 fork 慢，改用 ECS/WSL。
- 反向路径（规约 §5.3，每模块 ≥1 条）：步骤 5 用含 1 条坏行的日志，断言四类占比合计 100%（当前版本必红，修完必绿）。

### 2.2 展演形式（为讲稿铺垫）

- **用什么指令**（现场敲，边敲边念"看哪一行"）：`./analyze.sh --log tests/fixtures/tiny.log --top 3 --out out` → `sed -n '/## 3 状态码分布/,/## 4/p' out/report.md`（看 D-02 修复后的列序）→ `cat out/summary.csv`（看 11 键）→ `./tests/run-tests.sh m2`（看 36 项计数）→ 含坏行 fixture 复跑（看 D-01 占比 50% 的现场现象）。
- **以什么形式展示**：Ubuntu 终端现场实操为主；状态表/CSV 用 `sed`/`cat` 原始输出直接呈现，不放截图、不手打（规约 §3 模块 4）；另录一段 60 秒兜底视频，网络异常时播放。10 万行核对用预生成的 `/tmp/big.log`，现场只跑 `analyze.sh` + `cat summary.csv`（12.8s 可当场完成）。
- **需要讲解哪些内容**：① `analyze.sh:90-116` vs `:120-156` 两遍扫描各算什么、为什么不合并；② 必答题"四类占比为什么必须合计 100%、分母改成什么"——现场用坏行日志指出 50% 的错，讲清 TOTAL 含坏行而 2xx~5xx 不含，方案是把分母换成有效请求数（**当前未改、D-01 待裁决**，不谎称已修）；③ D-02/D-04 修复前后首行与小时表对照（before `| 3 | 200 | 2500.00% |` → after `| 200 | 3 | 37.50% |`；坏行 12:00=2 消失、峰值一致）；④ 10 万行 9 项手工核对命令与零误差结果；⑤ 11 键 CSV 为何没有 5xx 明细、只有 TOP1 和峰值小时。
- **讲稿长度**：约 3—4 分钟，对应大纲四段（职责边界 / 三必答题 / 现场演示 / 证据与风险）。

## 3 问题/待协商

| 编号 | 现象 | 复现命令 | 期望 vs 实际 | 建议 | 归属 |
|---|---|---|---|---|---|
| D-01 | 含坏行时四类占比合计 <100%（分母含坏行，分子不含） | `./analyze.sh --log /tmp/rb-d01.log --top 3 --out /tmp/rb-d01 && grep -A6 '## 1 总览' /tmp/rb-d01/report.md` | 期望合计 100.00%；实际 2xx=50%、其余 0，合计 50% | 方案 A：`total_requests` 语义不变，另加"有效请求数"、四类占比分母改有效请求数；不改 CSV 11 键 | 脚本 B（我）+ 组长 |
| D-03 | 按小时聚合跨日期合并 | `./analyze.sh --log 含两天日志 --top 3 --out /tmp/o && sed -n '/## 5/,$p' /tmp/o/report.md` | 期望趋势按天可分；实际同一小时跨天累加 | 维持合并，报告注明日期范围；拆日期要加 CSV 键，违反 11 键冻结 | 脚本 B（我）+ 组长 |
| T-scripts-b-1 | D-01 未裁决导致验收第 5 项"指标正确"只能黄灯 | 只读 `docs/PROJECT_SPEC.md` 第 458 行状态 | 期望 D-01 ACCEPTED；实际 OPEN | 接口冻结会拍板方案 A，之后我开 fix PR + 反向断言 | 组长 + 脚本 B |
| DEV-001 | D-02 状态码表三列错位（已修复） | `./analyze.sh --log tests/fixtures/tiny.log --out /tmp/o` | 期望 `| 200 | 3 | 37.50% |`；实际（修复前）`| 3 | 200 | 2500.00% |` | 根因 `:233` 读取顺序与 `:133` 生成顺序相反；已改 `read -r u cnt` + 2 断言，合入 main（f7c8439） | 脚本 B |
| DEV-002 | D-04 小时表与峰值结论自相矛盾（已修复） | `./analyze.sh --log /tmp/rb-d04.log --out /tmp/o` | 期望小时表最大值==峰值次数；实际（修复前）12:00=2 vs 峰值 10 点 1 次 | 根因 `:127-130` 独立 `NF>=4` 不过滤坏行；已并入好行分支 + 同分取最小小时 + 2 断言，合入 main（626d295） | 脚本 B |

> DEV 编号待写入 `docs/team/dev-issues.md`（该文件当前不存在，待 zww/Rose 建立后同步）；本报告只引编号，不新建台账文件（规约 §1：一个 PR 只出现一类文件）。

## 4 验证证据

以下均为本次真实命令输出（在 main `a1a00f6` 采集），未手打、未截图：

```bash
$ git rev-parse --short HEAD
a1a00f6
exit=0

$ ./tests/run-tests.sh m2; echo "rc=$?"
结果: 36 通过, 0 失败, 0 跳过
rc=0

$ ./analyze.sh --log tests/fixtures/tiny.log --top 3 --out /tmp/rb2
[18:05:16] 开始分析: tests/fixtures/tiny.log (top=3)
[18:05:19] 完成: /tmp/rb2/report.md, /tmp/rb2/summary.csv（总请求 8，独立 IP 5）
exit=0

$ sed -n '/## 3 状态码分布/,/## 4/p' /tmp/rb2/report.md
| 状态码 | 次数 | 占比 |
|---|---|---|
| 200 | 3 | 37.50% |
| 301 | 1 | 12.50% |
| 404 | 1 | 12.50% |
| 500 | 2 | 25.00% |
| 503 | 1 | 12.50% |
exit=0

$ ./analyze.sh --log /tmp/rb-d01.log --top 3 --out /tmp/rb-d01 && sed -n '/## 1 总览/,/## 2/p' /tmp/rb-d01/report.md
（/tmp/rb-d01.log = 1 条好行 + 1 行 garbage）
| 总请求数 | 2 | 100.00% |
| 2xx 成功 | 1 | 50.00% |
| 3xx 重定向 | 0 | 0.00% |
| 4xx 客户端错误 | 0 | 0.00% |
| 5xx 服务端错误 | 0 | 0.00% |
exit=0
```

```bash
$ wc -l < /tmp/rb-big.log
100001
$ time ./analyze.sh --log /tmp/rb-big.log --top 10 --out /tmp/rb-big-out
[WARN] 1 行无法解析（字段数不足 9 或状态码非三位数字），已跳过
real 0m12.799s
exit=0

$ cat /tmp/rb-big-out/summary.csv
metric,value
total_requests,100001
unique_ips,21
top_url,"/p/0"
top_url_count,2000
status_2xx,88888
status_3xx,0
status_4xx,11112
status_5xx,0
peak_hour,00
peak_hour_count,4167
unparsed_lines,1
```

**9 项手工核对**：设 `L=/tmp/rb-big.log; R='NF>=9 && $9 ~ /^[0-9][0-9][0-9]$/'`，逐项用 `grep -c . $L`（total）、`$(( $(grep -c . $L) - $(awk "$R" $L|wc -l) ))`（bad）、`awk "$R{print \$1}" $L|sort -u|wc -l`（IP）、`awk "$R{print \$7}"` 与 `split(\$4,t,":")` 后 `sort|uniq -c|sort -k1,1nr -k2,2|head -1`（TOP/峰值）。9 项手工值 `100001/1/21/88888/11112//p/0/2000/00/4167` 与上表 CSV 逐项相等，误差 0。

## 5 四类标注

| 结论 | 类别 |
|---|---|
| m2 36/36、D-02 修复后首行 `| 200 | 3 | 37.50% |`、10 万行 9 项零误差、两遍扫描分工、11 键 CSV（第 1/4 节原始输出） | ①已验证通过 |
| D-02/D-04 已合入 main（f7c8439、626d295）但尚未现场演示展演指令串 | ②已实现未充分验证 |
| D-01 分母改动（方案 A）、在含坏行日志上"四类占比=100%"的反向断言、展演兜底视频录制 | ③尚未实现 |
| D-01、D-03、DEV-001/002 台账归集、T-scripts-b-1 的 rc1 后复现 | ④待裁决 / 待验证 |
