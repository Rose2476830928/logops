# 2026-12-06 测试报告 —— scripts-b（lsy）

> 一句话结论：M2 `analyze.sh` 共 13 条（L1—L13），通过 13、失败 0、跳过 0；另记 3 个过程观察项（均不影响本模块结论），最严重的是 T-scripts-b-01。

## 1 功能认知
**我负责的模块**：M2 `analyze.sh`（参数解析、六类指标、`report.md` + `summary.csv`），对应验收第 4/5/6 项。
**它在整条链里的位置**：上游 nginx 写 `data/logs/access.log`（combined 明文或 `.gz`）；下游 nginx 以 `/report/` 只读托管报告，M5 部署第 6 步调它出报告。
**实现思路（带行号）**：
1. 解析 `--log/--top/--out`，缺参 exit 2、非法值 exit 2 —— `analyze.sh:55`
2. `setup_reader` 按 gzip 魔数 `1f8b` 选读取器，伪 `.gz` 直接 `die` 退出 1 —— `analyze.sh:84-98`
3. `calc_core` 一次扫描出九个数（坏行判定 `NF>=9 && $9 为三位数字`）—— `analyze.sh:107`
4. `calc_details` 出 TOP/状态码/5xx/小时明细，小时统计复用同一坏行判定 —— `analyze.sh:161`
5. `write_report`（`analyze.sh:237`）与 `write_csv`（`analyze.sh:312`）落盘
**关键决策（含被否方案）**：四类占比分母用「有效请求数」而非「总行数」；没选改 `total_requests` 语义，因会破坏 CSV 11 键契约。证据：坏行场景四类合计恒 100.00%（旧口径 50.00%）—— `analyze.sh:154`、`:255-260`。
**我判断该改/不该改**：基线已含 D-01/D-02/D-04 三处修复，本轮只测不改代码。
**我不碰什么**：`init.sh`/`deploy.sh`/`compose.yml`/`check.sh`/`Dockerfile`（他人模块，异常只记 T- 号转交）。

## 2 测试计划
| # | 步骤 | 可复制命令 | 期望 | 依赖 |
|---|---|---|---|---|
| 1 | 参数边界 | L1—L4 | rc 0/2/2/1 | 基线已 init |
| 2 | 正常路径 | L5—L8 | rc=0、5 节、占比 100、CSV 12 行 | 基线已 init |
| 3 | 坏行与边界 | L9—L13 | 坏行不污染；.GZ 认/伪 .gz 拒/目录拒/空日志不崩 | 基线已 init |

## 3 问题索引（详情见第 6 节）
| 编号 | 一句话 | 严重度 | 状态 |
|---|---|---|---|
| T-scripts-b-01 | 基线测试后 .env 丢失，不清理重跑 M4/M5 12 项失败 | P2 | OPEN（转 test-docs） |
| T-scripts-b-02 | ~/logops 目录首次基线测试后偶发消失 | P3 | 观察（未复现） |
| T-scripts-b-03 | run-tests.sh:379 alert.log 重定向报错 | P3 | OPEN（转 test-docs） |

## 4 验证证据
| 编号 | 用例 | 命令 | 期望 | 实际 | 退出码 | 判定 |
|---|---|---|---|---|---|---|
| L1 | --help | `./analyze.sh --help` | 0 | 0 | 0 | PASS |
| L2 | 缺 --log | `./analyze.sh` | 2 | 2 | 2 | PASS |
| L3 | --top 0 | `./analyze.sh --top 0 --log tests/fixtures/tiny.log` | 2 | 2 | 2 | PASS |
| L4 | 文件不存在 | `./analyze.sh --log /nonexistent` | 1 | 1 | 1 | PASS |
| L5 | 正常分析 | `./analyze.sh --log tests/fixtures/tiny.log --top 2 --out /tmp/t2` | 0 | 0 | 0 | PASS |
| L6 | 五节齐全 | `grep -c '^## [1-5] ' /tmp/t2/report.md` | 5 | 5 | 0 | PASS |
| L7 | 四类占比合计 | 见手册 L7 命令 | 100.00 | 100.00 | 0 | PASS |
| L8 | CSV 键数 | `wc -l < /tmp/t2/summary.csv` | 12 | 12 | 0 | PASS |
| L9 | 坏行场景 | 见手册 L9 命令 | 2/1/100.00 | 2/1/100.00 | 0 | PASS |
| L10 | 大写 .GZ | 见手册 L10 | 0 且与明文一致 | 0 且一致 | 0 | PASS |
| L11 | 伪 .gz | 见手册 L11 | 1 报错可读 | 1 报错正确 | 1 | PASS |
| L12 | 目录当输入 | `./analyze.sh --log /tmp` | 1 | 1 | 1 | PASS |
| L13 | 空日志 | 见手册 L13 | 0 峰值 -/0 | 0 峰值 - | 0 | PASS |

L7 原始输出（四类占比）：2xx=3（37.50%）、3xx=1（12.50%）、4xx=1（12.50%）、5xx=3（37.50%），合计 100.00%。
L9 原始输出：`total_requests=2`、`unparsed_lines=1`、有效请求数=1；状态码分布「200 × 1，占比 100.00%」。

## 5 四类标注
| 交付物 | 标注 | 证据 |
|---|---|---|
| 参数解析（--log/--top/--out） | ① 已验证 | L1—L4 |
| 六类指标 + 报表 | ① 已验证 | L5—L8 |
| 坏行判定（D-04） | ① 已验证 | L9 |
| .gz/.GZ 边界 | ① 已验证 | L10、L11 |
| 空日志/目录输入 | ① 已验证 | L12、L13 |
| cron 真实周期、并发压测 | 不覆盖（非 M2 范围） | — |

## 6 问题清单（集中展示）
### T-scripts-b-01 基线测试后 .env 丢失，不清理重跑 M4/M5 12 项失败
- **现象**：全新克隆跑 `run-tests.sh all`（87 全绿）后，`.env` 文件不存在。
- **复现**：`git clone -b test/baseline-1205 … && ./init.sh && ./tests/run-tests.sh all`，结束后 `ls -la .env` 缺失。
- **期望 vs 实际**：期望 `.env` 保留（含 DB_PASSWORD）；实际缺失。
- **定位过程**：`grep -n '\.env\|sed -i' tests/run-tests.sh` → M5 段 372-377 行「备份/改/恢复」.env，备份落在 `$TMP`（EXIT 时被 cleanup 删除），恢复依赖 `$ENV_BAK` 存在。
- **根因（三层）**：直接原因 .env 未恢复；触发条件 跑完全量 all 后 cleanup 清 `$TMP`；深层 .env 备份放临时目录、与 EXIT 清理存在竞态。影响：不清理环境直接重跑时 `compose config` 因缺 .env 返回 1，M4/M5 共 12 项失败——反证手册 §1.3「备份→清理→克隆」的必要性。

### T-scripts-b-02 ~/logops 目录首次基线测试后偶发消失
- **现象**：首次 `run-tests.sh all` 结束后，`~/logops` 目录消失。
- **复现**：重跑一次未复现（目录保留）。
- **期望 vs 实际**：期望目录保留；实际偶发消失一次。
- **定位过程**：排查 run-tests.sh/deploy.sh/check.sh 均无删项目目录逻辑、无 crontab，原因未定位。
- **根因**：未定位（观察项），不影响 87 全绿 + L1—L13 结论。

### T-scripts-b-03 run-tests.sh:379 alert.log 重定向报错
- **现象**：跑 all 时打印 `run-tests.sh: line 379: data/logs/alert.log: No such file or directory`。
- **复现**：首次跑 all、alert.log 尚未创建时触发。
- **期望 vs 实际**：期望无 stderr 噪声；实际打印一行重定向错误（有 `|| echo 0` 兜底，不影响结果）。
- **根因**：`wc -l < "$AL"` 在文件不存在时，shell 重定向错误不经过 `2>/dev/null` 直接打印；建议先 `[[ -f "$AL" ]]` 再 wc。
