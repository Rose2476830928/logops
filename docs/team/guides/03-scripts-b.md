# 脚本开发 B 任务指南

> 角色：`scripts-b`　当前负责人：lsy　GitHub：`pumpkin3157-dotcom`（Write）
> 对应协作方案 v2.1 §3.1 第 3 行。唯一主文件：`analyze.sh`（309 行）。
> 一句话：**本轮不加功能，只把已验证的缺陷逐条修掉，每修一条补一条能复现它的断言。**

---

## 1 我负责什么

| 文件 | 状态 | 你的责任 |
|---|---|---|
| `analyze.sh`（309 行） | 已实现（基线） | 唯一负责人。修 D-02 / D-04，其余不动 |
| `tests/run-tests.sh` 的 m2 节 | 32 项全过 | 新增断言走 PR，由 `test-docs` 评审；不改框架（第 24—38 行） |
| `docs/module-notes/m2.md` | 待写 | 第一次 PR 前必交（≤300 字，必须指行号） |

**不碰**：`init.sh`/`deploy.sh`（yy）、`compose.yml`/`Dockerfile`（zy）、`check.sh`（rxa）、`docs/PROJECT_SPEC.md`（组长）。

**你可以最先开工**：M2 的唯一依赖是"口径裁决"，而 D-02 与 D-04 是已验证缺陷，不依赖任何外部接口（v2.1 §4.3）。

---

## 2 本节点要做什么

### 第 0 步：先复现，留 before 证据

修之前必须留下"修之前是错的"的证据。没有 before 输出的修复 PR 一律打回——因为没人能证明你修的是真问题。

```bash
./analyze.sh --log tests/fixtures/tiny.log --top 3 --out /tmp/before
sed -n '/## 3 状态码分布/,/^$/p' /tmp/before/report.md
```

把这段输出原样贴进 PR 描述第一段。这才是"缺陷存在"的证据。

### D-02（P0，优先修）：状态码分布表三列错位

**根因**（已核实，`analyze.sh:233`）：

```bash
# 生成 status.tsv 时写入的是  code<TAB>count
# 读取时却按 top.tsv 的顺序（count<TAB>url）读
while IFS=$'\t' read -r cnt u; do     # ← 变量顺序反了
    printf '| %s | %s | %s%% |\n' "$u" "$cnt" ...
```

表头是 `| 状态码 | 次数 | 占比 |`，实际输出却是 `| 次数 | 状态码 | 状态码÷总数 |`（实测首行：`3`、`200`、`2500.00%`）。

**修法**：读入顺序改为 `read -r u cnt`。**只改这一处，不动 `status.tsv` 的生成逻辑**——改生成端会连带影响 5xx 明细的读取路径。

**必须同时加断言**（否则回归测试仍然漏掉它）。两条，缺一不可：

```bash
# 断言 1：表头列序
assert_eq "report 第3节表头" "| 状态码 | 次数 | 占比 |" "$(grep -m1 '^| 状态码' "$OUT/report.md")"

# 断言 2：首行三列语义（次数必须是纯数字且 ≤ 总数，占比 ≤ 100）
first_row="$(sed -n '/## 3 状态码分布/{n;n;p}' "$OUT/report.md")"
```

断言 2 要写成"能判定的"，例如：取首行第 1 列，断言它匹配 `^[0-9][0-9][0-9]$`（状态码是三位数），第 3 列以 `%` 结尾且数值 ≤ 100。原始缺陷下这两条都会失败——这就是"能复现该 bug 的断言"。

### D-04：峰值小时与小时表口径不一致

**根因**：两条计算路径的过滤条件不同。

- `calc_core`（`analyze.sh:96`）用 `NF < 9 || $9 !~ /^[0-9][0-9][0-9]$/` 双重判定，坏行 `next` 后不计小时；
- `calc_details` 的小时统计用 `NF >= 4` 独立规则，**不过滤坏行**。

结果同一份报告里小时表 `11:00=3` 而结论写"10 点 2 次"。

**修法**：让 `calc_details` 的小时统计复用与 `calc_core` 一致的判定。同时把峰值同分规则写死为**取小时数值最小者**（当前 `if (hour[h] > pc)` 在哈希遍历中"先遇到者胜"，gawk 与 mawk 结果可能不同）。

**加断言**：一条含坏行的 fixture，断言"小时表最大值 == `peak_hour_count`"。

### D-01 / D-03 / D-07：不改

| 编号 | 状态 | 你要做的 |
|---|---|---|
| D-01 `total_requests` 语义 | OPEN | 等 11-30 裁决。裁决为方案 A 才动 `report.md` 的百分比分母；**任何情况下不改 CSV 键名与行数** |
| D-03 小时跨日期合并 | OPEN | 等裁决。若定"保持合并 + 注明日期范围"，只在 `report.md` 加一行说明 |
| D-07 URL 含空格 | OPEN | 承认限制，不处理 |

**未裁决前任何人不得单方面改 `total_requests` 的计算方式**（SPEC §5.1 末行）。

### 10 万行零误差核对

验收第 5 项要"抽查 3 个与手工一致"，你交的是全项核对。用确定性样本，便于别人复算：

```bash
# 生成 10 万行：2 个日期、24 个已出现的小时、1 条无法解析行
awk 'BEGIN{
  for (i=0;i<100000;i++){
    printf "10.0.%d.%d - - [%02d/Nov/2026:%02d:00:00 +0800] \"GET /p/%d HTTP/1.1\" %d %d \"-\" \"curl\"\n",
      (i%3)+1, (i%7)+1, (i%2)+24, i%24, i%50, (i%9==0?404:200), i
  }
  print "garbage line here"
}' > /tmp/big.log
wc -l /tmp/big.log          # 100001
```

手工值（与 `analyze.sh` 用同一套判定，避免"两套口径互相验证"的假零误差）：

```bash
L=/tmp/big.log
R='NF>=9 && $9 ~ /^[0-9][0-9][0-9]$/'
printf 'total_requests=%s\n'  "$(grep -c . "$L")"
printf 'unparsed_lines=%s\n'  "$(( $(grep -c . "$L") - $(awk "$R" "$L" | wc -l) ))"
printf 'unique_ips=%s\n'      "$(awk "$R {print \$1}" "$L" | sort -u | wc -l)"
printf 'status_2xx=%s status_3xx=%s status_4xx=%s status_5xx=%s\n' \
  "$(awk "$R && substr(\$9,1,1)==\"2\"" "$L" | wc -l)" \
  "$(awk "$R && substr(\$9,1,1)==\"3\"" "$L" | wc -l)" \
  "$(awk "$R && substr(\$9,1,1)==\"4\"" "$L" | wc -l)" \
  "$(awk "$R && substr(\$9,1,1)==\"5\"" "$L" | wc -l)"
printf 'top_url/count=%s\n'   "$(awk "$R {print \$7}" "$L" | sort | uniq -c | sort -k1,1nr -k2,2 | head -1)"
printf 'peak_hour/count=%s\n' "$(awk "$R {split(\$4,t,\":\"); print t[2]}" "$L" | sort | uniq -c | sort -k1,1nr -k2,2 | head -1)"
```

然后与 `out/summary.csv` 逐行比对，9 项必须全等。**注意**：`peak_hour` 在 10 万行样本里若出现同分，比的是"最小小时"，这正是 D-04 修完后要固定下来的规则。

---

## 3 交付物

| 交付物 | 形态 | 必备内容 |
|---|---|---|
| 缺陷修复 | 每条一个 PR | D-02 一个 PR、D-04 一个 PR；不合并成一个大 PR |
| 新增断言 | PR 改 `tests/run-tests.sh` | 每个缺陷至少 1 条；D-02 需要 2 条（表头 + 首行语义） |
| before / after 输出 | PR 描述 | 同一命令、同一输入的两段输出 |
| 10 万行核对记录 | PR 描述或节点报告 | 命令 + 9 项手工值 + CSV 实际值 |
| `docs/module-notes/m2.md` | 文件 | ≤300 字，≥2 处行号，≥1 条自己的判断 |

---

## 4 验证命令

```bash
# 基线不退化
./tests/run-tests.sh m2; echo "exit=$?"        # 期望 32/32（加断言后 34/34）

# D-02 修完的样子
./analyze.sh --log tests/fixtures/tiny.log --top 3 --out /tmp/after
sed -n '/## 3 状态码分布/,/^$/p' /tmp/after/report.md
# 期望首行形如 | 200 | <次数> | <≤100.00>% |

# D-04 修完的样子：小时表与峰值结论不得矛盾
sed -n '/小时/,/peak\|峰值/p' /tmp/after/report.md

# 静态检查
bash -n analyze.sh && shellcheck -x analyze.sh

# CSV 契约未破坏：1 表头 + 11 行、键名不变
awk 'END{print NR}' /tmp/after/summary.csv     # 期望 12
cut -d, -f1 /tmp/after/summary.csv | tr '\n' ' '
```

---

## 5 完成判定

| 项 | 判定 |
|---|---|
| 基线 | `m2` 节 32 项仍全过（断言只增不减） |
| D-02 | 第 3 节表头列序正确，首行三列语义正确；新增 2 条断言在旧代码上会 FAIL |
| D-04 | 同一报告里小时表最大值 == `peak_hour_count`；同分时取小时最小者 |
| CSV 契约 | 行数 12（1 表头 + 11 数据），键名与顺序与 SPEC §6.2 完全一致 |
| 零误差 | 10 万行样本 9 项手工值与 CSV 全等，误差 0（贴命令与两列数值） |
| 未越界 | `git diff --name-only` 只有 `analyze.sh` 与 `tests/run-tests.sh` |

---

## 6 本轮不做（v2.1 §3.3，写死）

| 不做 | 理由 |
|---|---|
| `--since` / `--until` 时间过滤 | 课程 M2 只要求 `--log/--top/--out`；新增参数要同步 README、SPEC、测试、答辩口径，收益为 0 |
| 改 `summary.csv` 字段名或行数 | 11 个键已冻结，动了打断 47 项基线与全部下游 |
| "顺便优化" awk 逻辑 | 基线稳定优先；缺陷按裁决逐条修，每条一个 PR |
| JSON 输出、图表 | 非必做 |
| 改 `report.md` 的 8 节结构 | 那是设计报告，不是 `analyze.sh` 的产物 |

---

## 7 审核关系

| 谁 | 审什么 |
|---|---|
| 你审 | 组长的 PR（组长不能自批，v2.1 §6.2 推论 1） |
| 审你 | `test-docs`（zww）；涉及口径时组长一并看 |
| 你必须提供的 | 修复前后两段真实输出。评审人只认这个，不认"已修复" |

---

## 8 答辩必须能回答

1. **`total_requests` 到底是什么？** 答案是"非空行数，含无法解析行"，并且要能说出它带来的后果（四类占比之和小于 100%）与 D-01 的两个方案。
2. **怎么判定一条日志是坏行？** 指到 `analyze.sh:96` 的双重条件：`NF < 9` 或 `$9` 不匹配三位数字。
3. **为什么 `summary.csv` 里没有 5xx 明细？** 这是接口设计不为 bug：CSV 只有 11 个键，指标③只落 TOP1、指标④只落四类汇总、指标⑤完全不落；`report.md` 才是六类指标的完整载体（SPEC §6.2 末段）。
4. **为什么排序要加 `LC_ALL=C`？** 保证 gawk 与 mawk 在同分时结果一致；否则同一份日志在两台机器上 TOP N 可能不同。

---

## 9 每日三行示例

```text
【12-02】lsy（脚本开发 B）
昨天：D-02 修复 PR 已提（#6），before/after 贴在描述里；m2 节 32/32 未退化
今天：D-04 让 calc_details 复用 calc_core 的坏行判定，同时把峰值同分规则改成取最小小时；补 1 条断言
阻塞：D-01 还没裁决，report.md 的百分比分母不能动；10 万行核对已做 6/9 项，等 D-01 定了补剩下 3 项
```
