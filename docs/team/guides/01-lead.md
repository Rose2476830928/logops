# 组长 / 架构 / 集成 任务指南

> 角色：组长（`lead`）　当前负责人：Rose　GitHub：`Rose2476830928`（Admin，仓库所有者）
> 对应协作方案 v2.1 §3.1 第 1 行。本文不重复流程，只给可直接执行的命令与判定标准。
> 你**没有**业务脚本的开发责任，因此你的产出全部是可核对的状态，不是"我盯了一遍"。

---

## 1 我负责什么

| 类别 | 文件 | 你的动作 |
|---|---|---|
| 技术契约 | `docs/PROJECT_SPEC.md` | 唯一维护人。改 ACCEPTED 条目走 PR + 决策表新增一行 |
| 代码规约 | `AGENTS.md` | 事实性修正可直改；新增规约必须先在协调会形成结论 |
| 协作方案 | `docs/logops 团队协作方案 v2.1.docx` + `docs/collaboration-v2.1.md` | 两份内容必须一致；改一份必须同步另一份 |
| 团队目录 | `docs/team/README.md`、`docs/team/guides/*.md` | 六份指南的唯一维护人（见 §2） |
| 报告统稿 | `docs/report.md` | 定稿与 8 节结构对齐，3/4/5 节由 `test-docs` 供稿 |
| 合入门禁 | GitHub PR | 合并权 + 合并前 8 项核对（v2.1 §6.5） |

**不碰**：`init.sh`、`analyze.sh`、`Dockerfile`、`compose.yml`、`check.sh`、`deploy.sh`、`conf/*`、`tests/*`。这些都有唯一负责人——你直接改就是流程事故，先提 Issue。

---

## 2 本节点要做什么

### 11-29（今日）——先确认文档已落到 main

组长开工第一件事不是写东西，是确认"别人 clone 下来能看到契约"：

```bash
git switch main && git pull --ff-only
git log --oneline -1
ls docs/PROJECT_SPEC.md docs/collaboration-v2.1.md docs/team/README.md
```

三条都要读得到。若 `git log -1` 仍是 `596cc51`、或 `ls` 报 `No such file`，说明文档 PR 还停在 open 状态——**先合并它，再开启动会**。组员读不到 `docs/PROJECT_SPEC.md`，后面所有"看 SPEC 再动手"的要求全部落空。

合并这批文档时唯一的技术风险是行尾（Windows 侧编辑过的 md 常带 CRLF，会让 `git diff` 整文件报改动）：

```bash
git ls-files --eol docs/implementation-guide.md docs/risks.md | grep -c crlf   # 期望 0
```

**你自己的 PR 由 `scripts-b`（lsy）或 `test-docs`（zww）批准**——GitHub 硬限制不能自批，规则集 `bypass_actors` 为空（v2.1 §6.2）。

### 11-30——接口冻结会（30 分钟，只处理跨模块接口）

会议唯一产出是决策表的变化，不是"大家讨论了一下"。散会前必须做到：

| 决策 | 要定成什么 | 落到哪里 |
|---|---|---|
| D-05 日志挂载 | 挂整个 `/var/log/nginx` 目录，rw | SPEC §9.2 + 决策表状态改 ACCEPTED |
| D-08 服务名/端口 | `web` / 8080 | 同上 |
| D-09 重启策略 | `unless-stopped` | SPEC §11 + 决策表 |
| D-10 阈值比较符 | 严格大于才告警 | SPEC §12 + 决策表 |
| D-11 cron 每日报告 | 挂或不挂，当场定 | SPEC §13 + 决策表 |
| D-01 `total_requests` 语义 | 方案 A（推荐）或 B | 决策表；决定后 `scripts-b` 才能动 `analyze.sh` |
| D-03 小时是否拆日期 | 保持合并 + 报告注明日期范围 | 决策表 |
| D-14 答辩日 | 向任课教师确认 | 决策表 + v2.1 §7 |

转 ACCEPTED 的硬要求（SPEC §17.2）：**有明确结论 + 至少 2 人知情 + 填 `讨论人员` 与 `确认日期`**。三者缺一，状态就不能改。

### 每日 12:00 前——批 PR

节点日 21:00 前全组 PR 应到 `Waiting for review`；次日 12:00 前批完。合并前逐条核对（v2.1 §6.5 八项）：

```bash
# 1 描述里有真实命令与输出（看 PR 页，不是看代码）
# 2 至少 1 个非作者批准（看 PR 页 Reviewers）
# 3 分支已 rebase
git log --oneline origin/main..HEAD     # 只有自己的提交
git merge-base --is-ancestor origin/main HEAD && echo "已含最新 main"
# 4 改动文件与分工表一致（看 PR 的 Files changed，不看描述）
# 5 无 .env / token / 日志 / 产物
git diff --name-only origin/main...HEAD | grep -E '^\.env$|\.log$|^out/' && echo "必须打回"
# 6 执行位与行尾
git ls-tree -r HEAD --name-only | grep '\.sh$' | xargs -r git ls-files -s | awk '$1!="100755"'
git ls-files --eol | grep -c crlf       # 期望 0
# 7 接口变更是否同步 SPEC 决策表（看 diff 是否含 PROJECT_SPEC.md）
# 8 用例含反向路径（看 tests/ 新增断言是否只有 happy path）
```

### 12-05——功能冻结

```bash
git switch main && git pull --ff-only
git tag -a node-freeze -m "功能冻结：12-05" && git push origin node-freeze
```

之后只接受 `fix/*` PR。冻结后仍允许改的文件：`docs/**`、`CHANGELOG` 类记录；不再接受新功能。

### 12-07 之前——报告统稿

`docs/report.md` 固定 8 节（课程 7.5）。3/4/5 节由 `test-docs` 写，你只做三件事：结构对齐课程 8 节、数字逐个回溯到"命令 + 输入 + 输出"、**检查有没有把 PROPOSED 写成既成事实**。

---

## 3 每次合并后必须做

```bash
git switch main && git pull --ff-only
./tests/run-tests.sh; echo "exit=$?"     # 记录 PASS / FAIL / SKIP 三个数
```

把输出贴到该 PR 的评论里——这是"合并后验证"的唯一证据，不是截图，不是"我本地跑过"。无 docker daemon 时如实写 SKIP 数（M1 7 + M3 8 会跳）。

然后：删源分支 → 群里通知一句 `main 已更新到 <短哈希>，请全员 pull`。

---

## 4 完成判定（本角色没有"做完了"的模糊态）

| 时点 | 可核对的判定 |
|---|---|
| 每个节点结束 | `git status --short` 输出为空；`./tests/run-tests.sh m2` 32/32 |
| 每次合并后 | PR 评论里有真实回归输出，含 SKIP 数 |
| 11-30 散会时 | 六个决策在决策表里均有 `状态` / `讨论人员` / `确认日期`，无一项仍为空 |
| 12-05 | 远端存在 `node-freeze` tag（`git ls-remote --tags`） |
| 答辩前 | 决策表里没有任何 `PROPOSED` 被写进 `docs/report.md` 或 README（逐条 grep 编号） |

---

## 5 审核关系

| 谁 | 关系 |
|---|---|
| 你审别人 | 全部 PR 的合并权；但**不替代模块交叉审核**——你批的是"能合"，模块负责人批的是"技术对" |
| 谁审你 | `scripts-b`（lsy）或 `test-docs`（zww）。不能是自己 |
| 你不做的事 | 不替组员改他的主文件；不在他的 PR 上直接 push 修改（要改就写 review comment） |

---

## 6 答辩必须能回答（课程 7.3 会点名问）

1. **为什么 main 不允许任何人直推，包括你？** 答案要落到"规则集 bypass_actors 为空"这个可核实事实，而不是"我们比较严格"。
2. **为什么没有 dev 分支？** 九条判定维度见 `docs/team/README.md` §6.2，核心两条：归属塌陷、验收对象漂移。
3. **ACCEPTED / PROPOSED / OPEN 三态与你报告里的四类标注怎么对应？** 见 `docs/team/README.md` §5.1 的映射表。
4. **为什么端口是 8080 不是 80？** 非 root 绑 <1024 不是不可能（setcap / sysctl / `cap_add`），选 8080 是可移植性取舍，说成"技术上做不到"会被当场纠正。

---

## 7 每日三行（22:00 前，群里发）

```text
【11-30】Rose（组长）
昨天：v2.1 与 SPEC 入库并合并到 main，main=abc1234；规约启动会开完，六人认领到位
今天：接口冻结会定 D-05/D-08/D-09/D-10/D-11 + D-01/D-03，散会前改完决策表状态；批 3 个 PR
阻塞：无
```

不写"继续推进文档统一"——它不提供任何可核对的信息，按 v2.1 §5.2 视为无效汇报。
