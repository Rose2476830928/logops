# 11-30 接口冻结报告 —— scripts-b（lsy，2026-11-30）

## 1 功能认知
- **我负责**：`analyze.sh`（已有 309 行基线，本轮只修缺陷、不加功能）、`docs/module-notes/m2.md`（精读笔记，已交）。
- **我不碰**：`init.sh` / `deploy.sh`（脚本 A）、`compose.yml` / `Dockerfile` / `conf/nginx.conf`（容器与镜像）、`check.sh` / `conf/crontab` / `tools/genlogs.sh`（数据与巡检）、`tests/run-tests.sh` 框架与 `README.md` / `docs/report.md`（测试与文档，我只走 PR 往 m2 节加断言，不直接改主干）。
- **六类指标怎么算**（`PROJECT_SPEC` §5）：①总请求数=非空行数；②独立 IP=`$1` 去重；③TOP N URL=`$7` 计数取前 N；④状态码分布=`$9` 按百位分 2/3/4/5xx；⑤5xx 明细=`$9~^5xx` 的 `$7` 计数；⑥按小时=`split($4,t,":")` 取 `t[2]`。字段位置表见 `PROJECT_SPEC` §4：`$1` IP、`$4` `[24/Nov/2026:10:00:00`、`$7` URL、`$9` 状态码。
- **两遍扫描分工**（引用 main 基线行号，审核人按 clone 复核）：
  - `analyze.sh:90-116` `calc_core()` —— 一次 awk 扫全文件算九个汇总值（total/bad/uniq/2xx~5xx/peak_hour/peak_count），坏行判定在 `:96`（`NF<9 || $9 !~ /^[0-9][0-9][0-9]$/`）。
  - `analyze.sh:120-156` `calc_details()` —— 第二次扫描把四类明细带 Q/S/E/H 前缀写进 `details.tsv`，再各自 `LC_ALL=C sort`。为什么不是一遍：汇总要在 awk 的 `END` 里同时拿到全部计数，明细要排序输出，分开让每类各排一次、且 core 的坏行判定能独立复用。
- **11 键 CSV ≠ 六类指标**：`write_csv():268-284` 固定 11 个键——只有 TOP1（`top_url`/`top_url_count`）、没有 5xx 明细、小时只留峰值（`peak_hour`/`peak_hour_count`）。六类指标的完整载体是 `report.md`，CSV 是可被 Excel 直接打开的摘要，键名与行数已冻结，动一个就打断 47 项基线与全部下游引用。
- **我的判断**：`analyze.sh:233-236` 状态码表该改且已改——读取端 `read -r cnt u` 与生成端 `S\t%s\t%d`（`:133` 先 code 后 count）顺序相反，导致三列错位、占比超 100%（实测 `| 3 | 200 | 2500.00% |`），这是纯展示 bug，只改这一处读取顺序即可，不碰生成端。`analyze.sh:127-130` 小时统计也该改——它独立用 `NF>=4` 不过滤坏行，与 core 的 `:96` 口径不一致，同一报告会出现"小时表 12:00=2、峰值结论却是 10 点 1 次"的自相矛盾，应把坏行判定统一到 `:96`。`total_requests` 不建议改名（见 NEW-scripts-b-1）。

## 2 实现计划
| # | 步骤 | 判定命令 | 期望 | 依赖 |
|---|---|---|---|---|
| 1 | D-02 状态码表列序：`:233-235` 改 `read -r u cnt`，加 2 条断言（表头列序 + 首行三列语义） | `./tests/run-tests.sh m2; echo rc=$?`；`./analyze.sh --log tests/fixtures/tiny.log --top 3 --out /tmp/a && sed -n '/## 3/,/## 4/p' /tmp/a/report.md` | m2 从 32 变 34 项全过；首行 `| 200 | 3 | 37.50% |`（tiny.log），10 万行样本为 `| 200 | 89946 | 89.95% |` | 无，可最先开工 |
| 2 | D-04 小时口径：`:127-130` 小时统计并入好行分支复用 `:96` 判定；峰值同分取小时最小者；加 2 条断言 | `./analyze.sh --log /tmp/d04.log --top 3 --out /tmp/b && sed -n '/## 5/,$p' /tmp/b/report.md`；`./tests/run-tests.sh m2; echo rc=$?` | 坏行的 12:00 从小时表消失；小时表最大值 1 == 峰值 `peak_hour_count` 1；m2 34 项全过 | 无；与步骤 1 各自独立分支、并行评审 |
| 3 | D-01 占比分母：待 A2 裁决后，按结论把占比分母从 `total_requests` 改为有效请求数（=total-bad） | `./analyze.sh --log tests/fixtures/tiny.log --top 3 --out /tmp/c && grep -A6 '## 1 总览' /tmp/c/report.md` | 四类占比合计 = 100.00%（注：现 `total_requests` 含坏行，四类占比合计 <100%） | A2 裁决（见第 3 节 D-01）；未裁决前不动代码 |
| 4 | 10 万行 9 项零误差核对（确定性样本 + 1 条坏行） | `awk 'BEGIN{for(i=0;i<100000;i++) printf ...; print "garbage line here"}' > /tmp/big.log` → `./analyze.sh --log /tmp/big.log --top 10 --out /tmp/big-out` → 逐项手工 awk 比对 `summary.csv` | 9 项手工值与 CSV 全等、`diff` 为空；16 个小时并列 4167 时峰值取 `00` | 步骤 1/2 合入后复跑一次 |

**失败退路**：D-02/D-04 修复各在独立 fix 分支（`fix/d02-status-columns`、`fix/d04-peak-hour`），已提 PR，待交叉审核合并；若评审要求改，只在本分支 amend，不叠加、不 force push。D-01 在裁决前只准备、不改代码，避免"边定契约边改实现"。10 万行核对在 Linux（ECS/WSL）跑，Git Bash 下 fork 慢，只做冒烟。

## 3 待协商统一事项
| 编号 | 议题 | 我的建议 | 不定的后果 | 谁表态 |
|---|---|---|---|---|
| D-01 | 占比分母语义（total_requests 含坏行） | 方案 A：保留 `total_requests` 语义不变，报告另加"有效请求数"并把四类占比分母改为有效请求数，不动 CSV 11 键 | 验收第 5/6 项抽查占比时，四类占比合计 <100% 说不清；总分母口径不统一 | 脚本 B（我）+ 组长 Rose |
| D-03 | 按小时是否拆日期 | 维持合并，报告注明日期范围；本轮不改。理由：日志按天轮转，跨天样本少，拆日期收益低但要改 CSV 键名（违反 11 键冻结） | 多天日志的趋势无意义，但拆日期会冻结契约 | 脚本 B（我）+ 组长 Rose |
| D-04 | 峰值同分规则 | 同分取小时数值最小者（确定性），两处都只算可解析行 | gawk/mawk 遍历顺序不同会导致两次运行结果漂移；小时表与峰值结论互相矛盾 | 脚本 B（我）；我已按此实现，请确认口径 |
| NEW-scripts-b-1 | `total_requests` 是否改名为 `total_lines` | 建议不改。改名会动 CSV 冻结的 11 键，打断 47 项基线与 M5/report 下游引用；语义歧义用报告加注解决，不用改键名解决 | 若强行改名，需同步 SPEC §5、实现指南、测试断言与全部下游 | 组长 Rose + 测试与文档 zww |

## 4 验证证据

```bash
# A. main 基线（未修复）：D-02 错位
./analyze.sh --log tests/fixtures/tiny.log --top 3 --out /tmp/rb-before
sed -n '/## 3 状态码分布/,/## 4/p' /tmp/rb-before/report.md
```
```text
| 状态码 | 次数 | 占比 |
|---|---|---|
| 3 | 200 | 2500.00% |
| 1 | 301 | 3762.50% |
| 1 | 404 | 5050.00% |
| 2 | 500 | 6250.00% |
| 1 | 503 | 6287.50% |
（次数与状态码列反了，占比 >100%）
```

```bash
# B. fix/d02 分支：D-02 修复后
./analyze.sh --log tests/fixtures/tiny.log --top 3 --out /tmp/rb-a02
sed -n '/## 3 状态码分布/,/## 4/p' /tmp/rb-a02/report.md
./tests/run-tests.sh m2; echo "rc=$?"
```
```text
| 状态码 | 次数 | 占比 |
|---|---|---|
| 200 | 3 | 37.50% |
| 301 | 1 | 12.50% |
| 404 | 1 | 12.50% |
| 500 | 2 | 25.00% |
| 503 | 1 | 12.50% |
结果: 34 通过, 0 失败, 0 跳过
rc=0
```

```bash
# C. main 基线 vs fix/d04：D-04 口径矛盾
printf '%s\n' \
  '1.1.1.1 - - [24/Nov/2026:10:00:00 +0800] "GET /a HTTP/1.1" 200 100 "-" "UA"' \
  '1.1.1.1 - - [24/Nov/2026:12:00:00 +0800] "GET /x HTTP/1.1" 20000 1 "-" "UA"' \
  '2.2.2.2 - - [24/Nov/2026:12:30:00 +0800] "GET /x HTTP/1.1" abc 1 "-" "UA"' > /tmp/d04.log
./analyze.sh --log /tmp/d04.log --top 3 --out /tmp/rb-before-d04
sed -n '/## 5 按小时/,$p' /tmp/rb-before-d04/report.md
```
```text
# before（main）：坏行的 12:00 被计入，与峰值结论矛盾
| 小时 | 请求数 | 分布 |
|---|---|---|
| 10:00 | 1 | #################### |
| 12:00 | 2 | ######################################## |
> 峰值时段：10 点，共 1 次请求。
```
```text
# after（fix/d04）：坏行 12:00 消失，小时表最大值 1 == 峰值 1
| 小时 | 请求数 | 分布 |
|---|---|---|
| 10:00 | 1 | ######################################## |
> 峰值时段：10 点，共 1 次请求。
结果: 34 通过, 0 失败, 0 跳过
```

## 5 四类标注
| 结论 | 类别 |
|---|---|
| 六类指标口径、11 键 CSV、`calc_core`/`calc_details` 分工（第 1 节，依据 SPEC §4/§5 与实测） | ①已验证通过 |
| D-02/D-04 修复：fix 分支上 34/34 全过、before/after 输出见第 4 节；**尚未合入 main**（main 仍是 32 项、缺陷状态） | ②已实现未充分验证 |
| 10 万行 9 项零误差核对（此前在 fix 分支完成，9 项手工值与 CSV 全等、峰值同分取 `00`）；待步骤 1/2 合入后需在 main 复跑 | ②已实现未充分验证 |
| D-01 占比分母改动、在 main 上复跑零误差、交叉审核合并后回归 | ③尚未实现 |
| D-01 方案 A/B、D-03 拆不拆日期、D-04 同分规则确认、`total_requests` 改名 | ④设计待裁决 |
