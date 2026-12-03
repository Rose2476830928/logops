# logops 团队协作方案

从"能跑的单人基线"到"六人都能讲清楚的交付物"

v2.1 取代 v2.0：修正权限与端口等 6 处事实错误，补齐分工到文件级，新增模块交付模板、协调机制与规约体系

| 项目 | 《Unix与Linux系统》课程设计 —— 一键交付：基于 Shell 与 Docker 的日志分析服务 |
| 版本 / 日期 | v2.1 丨 2026-11-29（附录 E：2026-11-30 执行补丁） |
| 维护人 | 组长（Rose） |
| 适用对象 | 6 人全员 |
| 当前基线 | M1—M3 代码在库；本轮复跑 M2 32 项全过；M1/M3 因本机 daemon 未运行未复跑 |
| 配套文档 | docs/PROJECT_SPEC.md（技术契约）、AGENTS.md（代码规约）、docs/workflow.md（Git 操作）、docs/risks.md（风险）、docs/implementation-guide.md（实现说明） |

## 0 这份文档怎么用

### 0.1 v2.1 相对 v2.0 改了什么

不是文字润色，是六类实质修改：

| 类别 | v2.0 | v2.1 | 为什么必须改 |
| 规约权威 | 冲突时以 AGENTS.md 为准 | 课程要求 → PROJECT_SPEC.md → AGENTS.md → 本文 | AGENTS.md 是组内规约，不能盖过课程要求；技术契约需要单独一份可冻结的文件 |
| 组长权限 | 组长在 bypass 名单，可直推 main | 主干禁一切常规直推；组长自己的 PR 由他人审 | 实测规则集 bypass_actors 为空，不存在"名单"；且"能绕过=规则形同没有" |
| 认证方式 | 推送一律用 SSH | SSH 或 HTTPS + PAT 二选一 | HTTPS + PAT 是 GitHub 官方支持的正常路径，写"一律 SSH"会把能推的人挡在门外 |
| 脚本开发 B 的任务 | 新增 --since/--until、改 summary.csv 字段 | **不新增功能**，只保 M2 基线稳定 + 修已验证缺陷 | 非必做功能会挤占集成时间；改 CSV 字段会连带打断 47 项基线与全部下游 |
| 选做项 | 只做多阶段构建 | 一个都不做，改为在报告写评估结论 | 本项目无构建期产物，多阶段构建收益为 0，做了反而像凑数 |
| 分工粒度 | 到模块 | 到文件 + 测试责任 + 交付物 + 交叉审核人 | 6 人并行时"谁改哪个文件"比"谁负责哪个模块"更能防止撞车 |

### 0.2 六份文档的职责与冲突处理

| 文档 | 管什么 | 不管什么 | 何时看 |
| docs/requirements.md | 课程要求原文（外部验收依据，最高） | 组内怎么实现 | 每次动手前、验收前逐条对照 |
| docs/PROJECT_SPEC.md | 技术契约：字段、指标口径、参数、端口、卷、阈值、退出码 | 人员与流程 | 改任何接口前；写 PR 前 |
| AGENTS.md | 代码风格、命令契约、判定纪律（"什么算完成"） | 指标口径、阈值取值 | 每次开工前 |
| 本文 v2.1 | 人员分工、会议节奏、Git 工作流、节点 | 技术细节 | 开工前通读；每节点对照 |
| docs/implementation-guide.md | 实现说明：代码在哪行、为什么这么写 | 决策权 | 读代码前、答辩准备 |
| docs/risks.md | 风险台账：会怎么坏、怎么验 | 分工与排期 | 写每个模块前对照一次 |

冲突处理顺序（写死，不再逐次讨论）：课程要求 → PROJECT_SPEC.md → AGENTS.md → 本文 → 其他。低层文档与高层冲突，改低层；PROJECT_SPEC 与课程要求冲突，改 SPEC 并在决策表留一行。

### 0.3 一句话纪律

分支在自己手里，main 只走 PR；每个模块交付时必须能跑通一条写死的验证命令，跑不通就是没做完；没跑过的数字不许写进报告。

## 1 项目目标与范围

### 1.1 四条验收目标

| # | 目标 | 判定方式 | 当前状态 |
| ① | 环境可复现 | clone 后 ./init.sh + ./deploy.sh，10 分钟内跑通 | init 侧已实现；deploy 未开发 |
| ② | 分析可信任 | analyze.sh 指标与手工 grep/awk 误差为 0 | 9 项已核对；四类占比口径待裁决 |
| ③ | 服务可托管 | 容器化部署，重启后恢复，compose ps 显示 healthy | 镜像侧已实现；编排未开发 |
| ④ | 运行可观测 | 巡检 + cron 告警，异常留下 alert.log | 未开发 |

### 1.2 范围边界

| 类别 | 内容 | 本轮决定 |
| 必做 M1 | init.sh：依赖检查、建目录、生成 .env、幂等 | 已完成（基线），只做必要修补 |
| 必做 M2 | analyze.sh：六类指标 → report.md + summary.csv | 已完成（基线），本轮只修缺陷、不加功能 |
| 必做 M3 | Dockerfile：非 root、healthcheck、< 300MB | 已完成（基线） |
| 必做 M4 | compose.yml：卷、端口、healthcheck、日志限制 | 本轮开发，关键路径 |
| 必做 M5 | check.sh + deploy.sh + crontab | 本轮开发，两人分管 |
| 选做 | 多阶段构建 / 日志轮转 / 备份 / 看板 / Makefile | 均不做，报告写评估结论 |
| 明确不做 | db 服务、静态看板、独立清理脚本、--since/--until 等非必做参数 | 挤占集成时间，不涨分 |

## 2 当前真实状态（2026-11-29 核实）

### 2.1 已核实的事实

| 项 | 结论 | 证据 |
| 仓库 | github.com/Rose2476830928/logops，public，默认分支 main | GitHub API：private=false，default_branch=main |
| 工作区 | 干净，与 origin/main 同步 | git status：nothing to commit；HEAD = 596cc51 |
| 远端分支 | 只有 main | git ls-remote --heads 仅 1 条 |
| 分支保护 | 规则集 main-protection 生效；含 deletion、non_fast_forward、pull_request 三条规则；要求 1 个批准、push 后旧批准作废、review 对话须解决；允许 merge/squash/rebase 三种合并 | GitHub API rulesets/27842209（2026-11-24 更新） |
| 绕过名单 | **为空**，没有任何账号可绕过 | 同上：bypass_actors = null |
| PR 历史 | 仅 1 个 PR（#1，docs/workflow-status → main），0 条 review，创建者与合并者为同一人 | GitHub API pulls |
| M1—M3 | 代码在库且完整（init 161 行 / analyze 309 行 / Dockerfile 42 行 / nginx.conf 61 行） | 读文件 |
| M4/M5 | compose.yml、check.sh、deploy.sh、conf/crontab 均不存在 | 目录列举 |
| 测试 | M2 节 32 项本轮复跑全过；M1 7 项、M3 8 项因 daemon 未运行 SKIP | ./tests/run-tests.sh m2 输出 |

### 2.2 未核实（本轮不能当事实用）

| 项 | 为什么 | 谁来补 |
| M1 7 项 / M3 8 项断言 | 本机 docker daemon 未运行 | 有 daemon 的组员跑 ./tests/run-tests.sh m1 与 m3 |
| 镜像体积 73.7MB | 来自 11-26 记录，本轮无 daemon | 容器与镜像 |
| PR #1 为何在"要求 1 个批准"下以 0 review 合并 | 合并时间（11-24 12:58 北京时间）晚于规则集更新时间（11-24 12:56），但 API 无 review 记录 | 组长在网页 Settings → Rules 复核，必要时收紧 |
| 5 名协作者是否都已接受邀请 | 协作者列表需鉴权，本轮无凭据 | 组长看 Settings → Collaborators |
| 12-07 是否为最终答辩日 | 课程 docx 与 requirements.md 均无具体日期 | 向任课教师确认 |

### 2.3 已发现但本轮不修的技术缺陷

| 编号 | 现象 | 影响验收项 | 归属 |
| D-01 | summary.csv 的 total_requests 实为"非空行数"（含坏行），四类占比合计不到 100% | 第 5、6 项 | 脚本开发 B（口径先裁决） |
| D-02 | report.md 状态码分布表三列错位（实测首行为"次数 3、状态码 200、占比 2500.00%"） | 第 5、6 项 | 脚本开发 B（P0，优先修） |
| D-03 | 按小时聚合跨日期合并 | 第 5 项 | 待裁决 |
| D-04 | 峰值小时与小时表口径不一致，同一报告自相矛盾 | 第 5 项 | 脚本开发 B |

四项均已用自造日志复现，记录在 PROJECT_SPEC 决策表 D-01～D-04。**本轮不改 M2 代码**，避免"边定契约边改实现"。

## 3 六人分工（到文件级）

### 3.1 分工总表

姓名与学号待填（群内登记表维护，仓库内不写）。GitHub 账号见 docs/collaboration.md 成员台账，本文不重复维护，避免两处不一致。

| # | 成员 | 角色 | 唯一主文件（开发责任） | 测试责任 | 交付物 | 协作依赖 | 交叉审核人 |
| 1 | Rose | 组长 / 架构 / 集成 | PROJECT_SPEC.md、AGENTS.md、本文；不独占业务脚本 | 合并后回归、验收清单组织、集成缺陷定位 | 契约文档、合并记录、回归输出、报告统稿 | 全部模块 | 由脚本开发 B 或测试与文档审其 PR（自己不能批自己） |
| 2 | 待填 | 脚本开发 A | init.sh、deploy.sh | init 7 项 + deploy 新增用例（含失败回滚路径）；须自己跑通再提 PR | deploy.sh、对应测试节、一次完整部署输出 | M4 的 compose 接口（服务名/端口/健康检查） | 容器与镜像（审 compose 交互）、测试与文档 |
| 3 | 待填 | 脚本开发 B | analyze.sh | M2 32 项 + 为 D-02/D-04 各加 1 条断言 + 10 万行零误差核对 | analyze.sh 修复 PR、核对记录（命令 + 输出） | 无（可最先开工） | 测试与文档、组长（口径） |
| 4 | 待填 | 容器与镜像 | compose.yml（新增）；Dockerfile、conf/nginx.conf（基线维护） | M4 节全部用例：config 通过、up 后 healthy、access.log 有内容、restart 后仍在 | compose.yml、M4 测试节、挂载验证记录 | M3（已完成）；.env 的 WEB_SERVICE 与 WEB_PORT | 脚本开发 A（deploy 依赖它）、数据与巡检（服务名） |
| 5 | 待填 | 数据与巡检 | check.sh、conf/crontab、tools/genlogs.sh | 告警触发用例（停容器 exit 1）、cron 环境模拟（env -i） | check.sh、crontab 模板、alert.log 样例、样例日志生成脚本 | WEB_SERVICE=web（已定）；M4 起服务后做联调 | 脚本开发 A、测试与文档 |
| 6 | 待填 | 测试与文档 | tests/run-tests.sh、README.md、docs/report.md | 组织集成测试与验收矩阵（14 项逐条），**不替他人承担其模块的单元测试** | 验收矩阵（命令/期望/实测三列）、README 三条命令、报告 3/4/5 节 | 全部模块的交付物 | 组长 |

### 3.2 三条分工纪律

1. **一文件一负责人**。谁的主文件被别人直接改，就是流程事故——先提 Issue，不直接动手。
2. **测试责任跟着开发责任走**。写脚本的人写自己那节的用例；测试负责人只做两件事：组织集成、维护测试框架与验收矩阵。把全部测试压给第 6 人，等于让他在答辩时替你答"这段为什么这么写"。
3. **交叉审核不是形式**。每人至少审 1 个别人的 PR，并在 PR 里留一句真实意见（哪怕是"这条命令我没跑通，请贴输出"）。课程 25 分的过程分与教师提问第 14 项都看这个。

### 3.3 脚本开发 B 本轮**不做什么**（明确写死）

| 不做 | 理由 |
| --since / --until 时间过滤 | 课程 M2 只要求 --log/--top/--out；新增参数要同步 README、SPEC、测试、答辩口径，收益为 0 |
| 改 summary.csv 的字段名或行数 | 11 个键已冻结，动了会打断 47 项基线与全部下游引用 |
| 重写 awk 逻辑"顺便优化" | 基线稳定优先；四项缺陷按裁决逐条修，每条一个 PR |
| 加 JSON 输出、加图表 | 非必做，属"为做而做" |

### 3.4 模块边界（防止两人改同一文件）

| 边界 | 裁决 |
| M5 由两人分管 | deploy.sh 归脚本开发 A，check.sh + crontab 归数据与巡检；同一文件任何时刻只有一人改 |
| healthcheck 谁定义 | 镜像里的 HEALTHCHECK 归容器与镜像；deploy.sh 只负责"轮询等待 healthy 并处理超时"，不重复定义探针 |
| conf/ 目录 | 按文件分：nginx.conf 归容器与镜像，crontab 归数据与巡检 |
| tests/ | run-tests.sh 归测试与文档；其他人新增用例走 PR，不直接改主干 |
| 文档 | PROJECT_SPEC 归组长；implementation-guide 归测试与文档（技术内容由各模块负责人提供事实） |

## 4 模块开发规范

### 4.1 统一交付模板（M1—M5 每个模块一份）

提 PR 时必须按这九项填，缺项视为未完成：

| # | 项 | 要求 |
| 1 | 需求说明 | 一句话说清这个模块解决什么问题，引用课程 4.2 的哪一行 |
| 2 | 负责人与协助人 | 主文件负责人 + 交叉审核人 |
| 3 | 修改文件 | 精确到路径；新增文件单独标出 |
| 4 | 前置依赖 | 依赖哪个模块的哪个接口；未满足时怎么降级 |
| 5 | 输入输出接口 | 参数、环境变量、产物路径、退出码；与 SPEC 哪几条对应 |
| 6 | 实现要求 | 关键约束（必须/禁止），不超过 5 条 |
| 7 | 测试命令 | 可直接复制执行的完整命令，不是"跑一下测试" |
| 8 | 通过标准 | 可判定的数字或状态（如 exit 0、healthy、表行数 = 3） |
| 9 | PR 审核要求 | 审核人必须亲眼看到哪条命令的输出 |

### 4.2 M4 的模板实例（照这个格式写）

| # | 内容 |
| 1 | 需求说明：一条命令起停 web 服务，日志落到 data/logs，端口受 .env 控制，健康状态可查（课程 4.2 M4） |
| 2 | 负责人：容器与镜像；协助：脚本开发 A（deploy 对接）、数据与巡检（服务名） |
| 3 | 修改文件：新增 compose.yml；可能同步 .env.example（若需新键，先提 Issue） |
| 4 | 前置依赖：M3 镜像可 build（已完成）；WEB_SERVICE=web、WEB_PORT=8080 已冻结 |
| 5 | 输入输出：读 .env 的 WEB_PORT/WEB_INNER_PORT/IMAGE_TAG/LOG_MAX_SIZE/LOG_MAX_FILE；产出运行中的 web 容器与 data/logs/access.log |
| 6 | 实现要求：不写 version:；日志卷不加 :ro；端口只暴露一个；不重复定义 healthcheck |
| 7 | 测试命令：docker compose config >/dev/null && docker compose up -d && docker compose ps && ls -l data/logs/access.log && docker compose restart && ls data/logs |
| 8 | 通过标准：config 无 warning；ps 显示 (healthy)；access.log 存在且行数 > 0；restart 后文件内容仍在 |
| 9 | 审核要求：审核人需亲眼看到 ps 的 (healthy) 与 access.log 的 wc -l 输出 |

### 4.3 依赖关系与并行策略

| 模块 | 依赖 | 何时能开工 | 并行度 |
| M2 缺陷修复 | 无 | 口径裁决后立即 | 可与 M4 完全并行 |
| M4 compose | M3（已完成） | 接口冻结（11-30）后立即 | **关键路径，最先动工** |
| M5 check.sh | WEB_SERVICE（已定） | 服务名确认后即可写骨架 | 与 M4 并行，接口冻结后完成 |
| M5 deploy.sh | M4 的 compose 接口（服务名/端口/健康检查语义） | M4 能 up 之后 | 串行，不能提前猜 |
| M5 crontab | check.sh、analyze.sh 的命令行 | check.sh 定稿后 | 短 |
| 文档与验收矩阵 | 全部模块产物 | 全程滚动 | 持续 |

**排期结论**：M4 晚一天 = 集成晚一天。若 11-30 接口冻结会上 M4 方案未定，当场用"挂整个目录 + 默认 bridge + 单端口"的默认方案先开工，不再等。

### 4.4 接入手册：先精读自己的模块，再改一行代码

M1—M3 是组长写的基线。要改、要讲，必须先读懂——这是答辩前唯一的硬门槛（课程 7.3 第一类问题就是"这个模块是谁写的，请他解释这段逻辑"）。

每个模块负责人**在第一次提 PR 之前**交一份 ≤300 字笔记，放 `docs/module-notes/<模块>.md`：

```markdown
## <模块> 精读笔记（<姓名>，<日期>）
- 一句话：这段在做什么
- 关键行：<文件:行号> —— 为什么关键（至少 2 行）
- 我认为该改：<至少 1 条 + 理由>（可以是"不改，因为…"）
```

三条要求：

1. **必须指到具体行号**。写"实现了指标统计"不算，写"`analyze.sh:96` 用 `NF<9 || $9 !~ /^\d{3}$/` 双重判定识别坏行"才算。
2. **必须有一条自己的判断**，哪怕是"这里不该改"。抄一遍注释不算。
3. 讲不出来就说明这块不该由他改——**在 11-30 之前换人还来得及，12-04 之后换人不划算**。

## 5 协调机制

### 5.1 五种会，各管一件事

| 会议 | 时间 | 时长 | 产出 | 不做什么 |
| 规约启动会 | 11-29 | 90 分钟 | 全员确认本文与 SPEC 的 ACCEPTED 条目；分工认领到人；登记表填姓名 | 不讲代码细节 |
| 每日进度同步 | 每天 22:00 前 | 异步三行 | 昨日进展 / 今日计划 / 当前阻塞 | 不开会、不讨论方案 |
| 技术协调会 | 11-30、12-02、12-04 | 30 分钟 | 只处理跨模块接口与卡住超过 2 小时的问题；裁决项当场落 SPEC 决策表 | 不汇报进度（进度在日报里） |
| 阶段验收会 | 12-04 | 60 分钟 | 共享屏幕跑门禁命令，逐项打勾；红项进 fix 分支 | 不看截图、不听描述 |
| 答辩彩排 | 12-06 | 两次，各 15 分钟 | 按课程 7.2 六步走一遍，卡时间 | 不改代码 |

### 5.2 每日三行（22:00 前，群里发）

格式固定，缺一项等于没报：

```text
【11-30】<姓名>（<角色>）
昨天：<做完了什么，附可验证的事实，如"compose up 后 ps 显示 healthy">
今天：<要做什么，预计几点提 PR>
阻塞：<卡在哪，已试过什么>；无则写"无"
```

只写"继续开发""按计划推进"的，视为无效汇报——因为它不提供任何可核对的信息。

### 5.3 技术决策必须留文字

| 场景 | 落到哪里 |
| 改接口（字段名、参数、端口、路径） | PROJECT_SPEC 决策表新增一行 + PR 描述引用编号 |
| 有争议的实现选择 | GitHub Issue，标题带 [决策]，结论回填决策表 |
| 临时绕过（如先 777 后 chown） | risks.md 新增一条，写明触发条件与回退方式 |
| 只在群里说过 | **不算决策**。答辩时被问"为什么这么定"，翻不出记录就是没定 |

### 5.4 阻塞升级

| 卡住时长 | 动作 |
| < 30 分钟 | 自己查 risks.md 与本模块代码 |
| 30 分钟—2 小时 | 在群里问，附"想做什么 / 试了什么 / 报什么错" |
| > 2 小时 | @组长 升级；组长 30 分钟内给方向或改排期，不许让一个人闷头耗半天 |

## 6 GitHub 流程

### 6.1 十二步（每次开发都走一遍）

```text
① 同步主干      git switch main && git pull --ff-only
② 建个人分支    git switch -c feat/m4-compose
③ 开发          只改自己负责的文件
④ 本地验证      bash -n *.sh && shellcheck -x *.sh && ./tests/run-tests.sh m4
⑤ 精确暂存      git add compose.yml   （禁止 add -A / add .）
⑥ 提交          git commit -m "M4 实现 compose 编排与日志卷"
⑦ 推送          git push -u origin HEAD
⑧ 开 PR         标题带模块号，描述按 4.1 九项
⑨ 独立审核      交叉审核人看命令输出，不只看 diff
⑩ 组长合并      Squash and merge
⑪ 删源分支      网页删 + 本地 git branch -d
⑫ 全员同步      git switch main && git pull --ff-only
```

### 6.2 分支与权限规则（按 2026-11-29 实测）

| 规则 | 内容 | 依据 |
| 默认分支 | main（以仓库实际设置为准，改动需组长在本文件登记） | GitHub API default_branch=main |
| 谁能直推 main | **没有人**。规则集 bypass_actors 为空，组长同样被拦 | GitHub API rulesets/27842209 |
| 组员失败提示 | GH013: Changes must be made through a pull request | 历史记录；规则未变则仍如此 |
| 批准数 | 1 个，且不能是自己 | 规则集 required_approving_review_count=1 |
| 旧批准作废 | 推新提交后需重新批准 | dismiss_stale_reviews_on_push=true |
| review 对话 | 必须全部解决才能合并 | required_review_thread_resolution=true |
| 合并方式 | **约定用 Squash**；规则允许 merge/squash/rebase 三种，靠纪律而非设置约束 | allowed_merge_methods 含三种 |
| 删除分支保护 | 已开（deletion 规则），防手滑删 main | 规则集含 deletion |
| force push | 已开 non_fast_forward 拦截；**且纪律上禁止对 main 与他人分支 force push** | 规则集含 non_fast_forward |

三条推论：

1. **组长自己的 PR 必须由组员批准**——GitHub 硬限制不能自批，且没有绕过名单。这正好是"让组员参与评审、留下真实 review 记录"的机会，答辩时能翻出来。
2. 因为主干对所有人关闭直推，**"赶时间直推"这条路不存在**。赶时间的正确做法是把 PR 拆小、当天审当天合。
3. 规则集允许三种合并方式，所以"Squash"是**团队纪律**，不是平台强制。谁用了 merge commit，组长在合并记录里标出来。

### 6.3 认证：SSH 或 HTTPS + PAT 都可以

| 方式 | 适用 | 要点 |
| SSH key | Linux/WSL 主力开发 | ssh-keygen -t ed25519 → 公钥贴 GitHub → ssh -T git@github.com 看到 Hi <用户名>! |
| HTTPS + PAT | Windows / 不想配 key | 生成 Fine-grained PAT（仅 Contents: Read and write，有效期 30 天），用系统凭据管理器保存；**绝不写进脚本、文档、命令行历史** |
| GitHub Desktop | 不想碰命令行 | 内置登录，凭据由客户端托管 |

两条事实澄清：

1. GitHub 已停用**账号密码**认证（2021），但 PAT 与 SSH 都正常。所以"推送一律用 SSH"是过度约束，写它会挡住能推的人。
2. `warning: You appear to have cloned an empty repository` 说明 remote 地址错或权限不足，**不要**把 remote 改成指向本地目录来"绕过"——那会让 origin 语义失效，之后 fetch/push 全部错乱。

### 6.4 PR 的硬要求

| 项 | 要求 |
| 标题 | 带模块前缀：[M4] 实现 compose 编排与日志卷 |
| 描述 | 按 4.1 九项；测试命令与输出必须是**真实复制粘贴**，不是"测试通过" |
| 体积 | 单 PR ≤ 400 行改动；超了拆 |
| 关联 | 正文写 Closes #<issue> |
| 自检 | 已在最新 main 上 rebase；bash -n 与 shellcheck 零告警；未提交 .env 与产物 |
| 提交前必查 | git status --short 无 .env/*.log/out 内容；git ls-files -s 中 .sh 为 100755；行尾为 LF（git ls-files --eol 无 crlf） |

### 6.5 合并前组长核对（8 项，逐条打勾）

| # | 检查 | 不过怎么办 |
| 1 | PR 描述有真实测试命令与输出 | 打回，要求贴输出 |
| 2 | 至少 1 个非作者批准 | 打回等审 |
| 3 | 分支已 rebase 到最新 main | 要求 rebase |
| 4 | 改动文件与分工表一致（没动别人的主文件） | 打回，先沟通 |
| 5 | 无 .env / 密码 / token / 私钥 / 真实日志 / 生成产物 | 打回；若已提交，立即换密码并评估历史 |
| 6 | .sh 执行位为 100755、行尾 LF | 打回修 |
| 7 | 接口变更同步了 PROJECT_SPEC 决策表 | 要求补 |
| 8 | 用例能跑通且包含反向路径 | 要求补 |

### 6.6 合并后动作

1. 组长在 main 上跑一次回归：`./tests/run-tests.sh`（无 daemon 时如实记录 SKIP 数）；
2. 把结果贴到 PR 评论里，作为"合并后验证"的证据；
3. 删源分支；
4. 群里通知一句"main 已更新到 <短哈希>，请全员 pull"。

## 7 开发节点

日期以 2026-11-29 为当前时间重排。v2.0 的 11-26/11-28 两个节点已过期且未达成（compose.yml 仍不存在），**不追认为已完成**。

| 节点 | 日期 | 主题 | 出口门禁 | 状态 |
| 启动 | 11-29（日） | 规约确认 | 全员读完本文与 SPEC；分工认领到人；登记表填好姓名 | 今日，待召开 |
| 接口冻结 | 11-30（一） | 定 M4/M5 接口 | SPEC 中 D-05/D-08/D-09/D-10/D-11 有结论并改状态；M4 方案不再变 | 待做 |
| 模块骨架 | 12-01（二） | 各模块能跑起来 | compose config 通过且能 up（可 unhealthy）；check.sh 骨架 exit 0；deploy.sh 能打印用法 | 待做 |
| 模块实现 | 12-02～12-03 | 主功能完成 | access.log 有内容；停容器 check.sh exit 1；deploy.sh 串通；D-02 修复并有用例 | 待做 |
| 集成验收 | 12-04（五） | 全链路 + 验收矩阵 | 验收 14 项 ≥ 12 项绿；回归测试通过（记录跳过数） | 待做 |
| 功能冻结 | 12-05（六） | 只修红项 | 打 tag node-freeze；之后只接受 fix/* | 待做 |
| 答辩彩排 | 12-06（日） | 计时演练两次 | 8 分钟演示走完；六步每步有人能讲 | 待做 |
| 正式答辩 | 12-07（一） | 现场 | 课程 7.2 六步全过 | 待确认是否为最终日期 |

节奏约定：节点日 21:00 前 PR 全部提交到 Waiting for review，组长次日 12:00 前批完。晚交的分支顺延到下一节点，不拖全组。

## 8 质量与测试纪律

| 项 | 规定 |
| 基线测试 | 47 项 = M1 7 + M2 32 + M3 8，**是基线数，不是最终数**；M4/M5 各加一节 |
| 每个模块 | 必须带用例，且覆盖反向路径（缺参、依赖缺失、故障注入） |
| 修 bug | 必须同时加一条能复现该 bug 的断言 |
| 数字纪律 | 报告/README 里每个数字都要能指到"命令 + 输入 + 输出"；估算值一律不行 |
| 环境差异 | 测试统一在 WSL/Ubuntu 里跑；Git Bash 下 fork 极慢（本轮 M2 节跑了 4 分 15 秒），只用于快速冒烟 |
| 跳过要报 | 跑出 SKIP 必须在汇报里写清跳过数，不能只说"全过" |

## 9 红线（public 仓库，一票否决）

| 禁止 | 后果 |
| 提交 .env、真实密码、token、私钥 | 课程第 9 节：一旦提交即视为不合格 |
| 提交 data/logs/*.log、out/ 产物、>1MB 文件 | 仓库变脏、clone 变慢 |
| 提交组员姓名 + 学号 | public 仓库等于公开个人信息 |
| 向 main 或他人分支 force push | 覆盖他人工作；规则集虽已拦，纪律仍禁止 |
| docker compose down -v | 删 named volume 且不可逆 |
| 报告/README 填估算数字 | 现场核对误差不为 0 直接扣分 |
| 把 PROPOSED 当已成事实写进报告 | 比写错细节更严重：让评委以为做完了没做的事 |

泄露后的正确动作：立刻**更换**那个密码，不是删文件、不是改写历史——删掉提交不等于秘密变回秘密。

## 10 版本记录

| 版本 | 日期 | 变更 |
| v1.0 | 2026-11-23 | 六人并行 + 组长合并；两周五节点 |
| v1.1 | 2026-11-23 | 改为基线先行 |
| v2.0 | 2026-11-26 | 按实测进展重写：补进度、GitHub 规则、交付标准、具体日期 |
| v2.1 | 2026-11-29 | 修正 6 处事实错误（规约权威、组长 bypass、认证方式、B 的任务、选做项、47 项定位）；分工细化到文件；新增交付模板、协调机制、合并核对 8 项、验收矩阵与待裁决清单 |
| v2.1-patch1 | 2026-11-30 | 附录 E：今日四个可判定动作（A1 打通评审链 / A2 接口与口径裁决 / A3 M4-M5 骨架 / A4 门禁可信）、依赖时间盒、选做接口预留；正文 6 处调整以附录为准，待下一版合并 |

## 附录 A 环境自检（每人一次，把输出贴群）

```bash
wsl -l -v                                   # Ubuntu，VERSION 2
bash --version | head -1                    # ≥ 5.1
awk --version 2>/dev/null || awk -W version # 记下 gawk 还是 mawk
docker --version && docker compose version
docker info >/dev/null && echo daemon-ok    # 关键：daemon 是否在
docker run --rm hello-world
command -v shellcheck || sudo apt install -y shellcheck
df -T ~ | tail -1                           # 期望 ext4，不是 9p/drvfs
git ls-files -s '*.sh'                      # 期望 100755
git ls-files --eol | grep -c crlf           # 期望 0
```

## 附录 B PR 模板

```markdown
## 改了什么
<一句话> + 文件清单 + 对应 Issue 号

## 怎么验证
<完整命令 + 真实输出粘贴>（不接受"本地测试通过"）

## 影响谁
<是否动了别人负责的文件；是否改了命令行接口或 .env 键名（改了必须同步 SPEC 决策表）>

## 按 4.1 九项自检
- [ ] 需求说明 / 负责人 / 修改文件 / 前置依赖 / 输入输出接口
- [ ] 实现要求 / 测试命令 / 通过标准 / 审核要求
```

## 附录 C 一页速查

```text
【我是谁】看 3.1：组长 / 脚本A / 脚本B / 容器与镜像 / 数据与巡检 / 测试与文档
【每天】git switch main && git pull --ff-only → 开分支 → 改 → 自检 → 精确 add → commit → push → PR
【自检】bash -n *.sh、shellcheck -x *.sh、./tests/run-tests.sh <模块>、git status --short
【节点日 21:00】PR 全部 Waiting for review；组长次日 12:00 前批完
【永远不做】直推 main、force push、提交 .env、提交日志/产物、down -v、报告写估算数字、把 PROPOSED 当事实
【卡住 2 小时】群里 @组长：想做什么 / 试了什么 / 报什么错
【冲突时看】课程要求 → PROJECT_SPEC.md → AGENTS.md → 本文
```

## 附录 D 待裁决清单（发给全员，规约会逐条过）

| # | 议题 | 建议 | 谁必须表态 | 不定的后果 |
| D-00 | 冲突以谁为准 | 课程要求 → SPEC → AGENTS.md → 本文 | 全员 | 遇冲突各改各的 |
| D-01 | total_requests 语义 | 方案 A：语义不变，报告加"有效请求数"并改百分比分母 | 脚本 B + 组长 | 验收第 5 项抽查占比答不上 |
| D-02 | 状态码表列错位 | 立即修 + 加断言 | 脚本 B | 现场打开报告即露 |
| D-03 | 按小时是否拆日期 | 保持合并，报告注明日期范围 | 脚本 B + 组长 | 多天日志趋势无意义 |
| D-04 | 峰值与小时表口径 | 两处都只算可解析行；峰值同分取小时最小者 | 脚本 B | 同一报告自相矛盾 |
| D-05 | 日志挂载方案 | 挂整个目录，rw | 容器与镜像 | M4 无法开工 |
| D-06 | 日志目录权限 | 先 777，报告写明取舍，验收前评估 chown 101 | 容器与镜像 + 组长 | 权限踩坑反复 |
| D-07 | URL 含空格字段错位 | 承认限制不处理 | 脚本 B | 无需动作，但要知道 |
| D-08 | 服务名与内部端口 | web / 8080 | 全员 | compose 与 check 对不上 |
| D-09 | 重启策略 | unless-stopped | 容器与镜像 | 重启恢复演示做不出来 |
| D-10 | 巡检阈值比较符 | 严格大于才告警 | 数据与巡检 | 边界值误报 |
| D-11 | cron 是否挂每日报告 | 挂（5 1 * * *） | 全员 + 老师 | 目标①"每天出报告"落空 |
| D-12 | 回滚定义 | 停机 + 保留卷 + 报错 | 脚本 A | 误用 down -v 删数据 |
| D-13 | 多阶段构建 | 不做，报告写评估结论 | 全员 | 白花半天无收益 |
| D-14 | 12-07 是否最终答辩日 | 向老师确认 | 组长 | 排期整体错位 |
| D-15 | 47 项是否为最终数 | 不是，M4/M5 各加一节 | 测试与文档 | 汇报口径不一致 |
| D-16 | 选做项做不做 | 一个都不做 | 全员 | 挤占集成时间 |

## 附录 E　11-30 执行补丁：四个动作与选做接口预留

> 本附录是 v2.1 的执行补丁，不改正文条款，只把"今日该做什么、做到什么算数"写死；下一次版本升级时按 E.5 合并进正文。
> 立论依据（2026-11-30 实测）：`git shortlog -sn --all` 25 个提交全为同一作者；`origin/main` 停在 `596cc51`，SPEC 与 v2.1 等 4 个提交未进主干；`./tests/run-tests.sh m4` 输出 `0 通过 / 0 失败` 且 `exit 0`；本机 `docker info` 失败。

### E.0 什么叫"能支撑"（当日总判据）

| 级别 | 条件 | 对外口径 |
|---|---|---|
| 绿 | A1—A4 全绿 | 可按四条目标承诺全链路 |
| 黄 | A1、A2 绿，A3/A4 至少一黄 | 只承诺已跑通的模块，其余讲设计 |
| 红 | A1 红（仍无第二作者提交） | 停止新功能，答辩降级为基线演示 |

### E.1 两个口径先对齐

| 说法 | 准确表述 | 对实现的影响 |
|---|---|---|
| "nginx 只是一个 Web 入口" | 一个 HTTP 入口、三个用途：`/` 静态页、`/report/` 报告浏览、`/healthz` 探活。`/healthz` 关日志；`/report/` **会**写日志 | 演示时打开报告会新增 `/report/` 记录，报指标前要说明这条是管理流量 |
| "本地另有一套测试记录" | 两层：入库的 `tests/fixtures/tiny.log`（8 行，断言用）+ 本地 `data/logs/access-sample.log`（10 万行，未入库，零误差核对用） | clone 后没有任何日志，`deploy.sh` 第 5 步会产出全 0 报告，演示数据来源必须单列 |

### E.2 四个动作

#### A1 打通评审链（最优先，其余动作都等它）

- **做法**：Rose 把 `docs/team-guides` 的 4 个提交开 PR（含 SPEC 与本文）；yy/lsy/zy/rxa/zww 各提 1 个 PR，内容为 `docs/module-notes/<m1|m2|m4|m5|tests>.md`（≤300 字，必须指行号，必须有一条自己的判断）。交叉审核固定为 yy↔zy、lsy↔rxa、zww↔Rose。
- **主责 / 配合**：Rose / 全员。
- **前置**：无，可立即开始。
- **判定**（全部满足才算绿）：
  1. `git fetch origin && git log --format='%an' origin/main | sort -u | wc -l` ≥ 2；
  2. `git cat-file -e origin/main:docs/PROJECT_SPEC.md && git cat-file -e origin/main:docs/collaboration-v2.1.md` 两条都成功；
  3. 5 个 PR 各有 ≥1 条**非作者** review（网页或 `gh pr view <n> --json reviews` 非空）；
  4. `ls docs/module-notes/*.md | wc -l` ≥ 5。
- **产出**：main 含 SPEC 与 v2.1；5 份精读笔记；≥5 条 review 记录。
- **不达标**：21:00 仍无第二个作者的提交 → 12-01 起停止新功能开发，全员先补 PR，日报"阻塞"栏必须写这一条。

#### A2 接口与口径裁决（30 分钟，只过 10 项）

- **做法**：会前把建议值写进 SPEC 草稿 PR；会上逐条举手，当场改状态与"讨论人员/确认日期"。
- **主责 / 必须表态**：Rose 主持 / lsy 表态 D-01—D-04；zy 表态 D-05、D-06、D-08、D-09；rxa 表态 D-10；全员表态 D-11。
- **前置**：A1 的第 1 个 PR 已开（SPEC 在分支上即可，不必先合）。
- **建议值**（未确认前不得当事实引用）：D-01 方案 A（分母改有效请求数）；D-02 修 `read -r u cnt` 并加断言；D-03 保持跨日期合并 + 报告注明覆盖日期范围；D-04 两处都只算可解析行、同分取小时数值最小者；D-05 挂整个 `/var/log/nginx` 目录 rw；D-06 保留 777，报告写明取舍；D-08 `web` / 8080；D-09 `unless-stopped`；D-10 严格大于才告警；D-11 **做**（每日 01:05 出报告，输出 `out/daily/YYYY-MM-DD/`，保留策略写进报告"不足"）。
- **判定**：`grep -E '^\| D-(0[1-6]|0[89]|1[01]) ' docs/PROJECT_SPEC.md | grep -c 'ACCEPTED'` 输出 **10**；上述 10 行中"讨论人员/确认日期"无 `—`；决策表新增一行记录本次会议。
- **产出**：SPEC 决策表 10 行状态变更 + 1 行会议记录。
- **不达标**：任一项未定 → 依赖它的文件当日只写不合并，并在 PR 描述里标 `待 D-xx`。

#### A3 M4/M5 骨架与可验证件（关键路径）

- **做法**：zy 写 `compose.yml`（`build` 用对象写法 `build: {context: .}`，为将来加 `target:` 留口）；yy 写 `deploy.sh` 的前置校验、`--help`、healthy 轮询骨架；rxa 写 `check.sh` 四项判定与 `conf/crontab`（路径用 `@REPO@` 占位）；zy/rxa 各自补 m4/m5 测试节。
- **主责 / 配合**：zy、yy、rxa / zww（测试框架）。
- **前置**：A2 的 D-05/D-08/D-09 有结论；A4 已合并（否则"通过"不可信）。
- **判定（无 daemon 也能判）**：`docker compose config >/dev/null` 无 warning；`bash -n` 与 `shellcheck -x` 零告警；`./deploy.sh --help` 退出 0、`./deploy.sh --bogus` 退出 2；`./check.sh` 在服务未起时退出 1 且写出 `alert.log`。
- **判定（有 daemon 才能判）**：`up -d` 后 `docker inspect -f '{{.State.Health.Status}}'` 为 `healthy`；`data/logs/access.log` 行数 > 0；`docker compose restart` 后行数不减少；`sudo systemctl restart docker` 后容器自动回来；`docker stop web && ./check.sh; echo $?` 为 1 且 `alert.log` 新增一行。
- **产出**：`compose.yml`、`deploy.sh`、`check.sh`、`conf/crontab` 四个文件 + m4/m5 测试节 + 一份真实命令输出（含退出码）。
- **不达标**：拿不到 daemon → 只交骨架，报告四类标注写"②已实现未充分验证"，**禁止**写"跑通"。

#### A4 让门禁可信（与 A1 并行）

- **做法**：zww 改 `tests/run-tests.sh` 框架两处：`want()` 的已知节名限定为 `m1 m2 m3 m4 m5`，未知节名打印用法并 `exit 2`；汇总处加"空节不算通过"——指定单节运行时若 `PASS+FAIL+SKIP == 0`，打印 `[FAIL] 该节未执行任何用例` 并 `exit 1`。不改各模块的用例内容。
- **主责 / 配合**：zww / Rose（回归）。
- **前置**：无，但必须在 A3 合并前完成。
- **判定**：`./tests/run-tests.sh m4; echo $?` 在 A3 合并前为**非 0**、合并后为 0；`./tests/run-tests.sh bogus; echo $?` 为 **2**；`./tests/run-tests.sh m2` 仍为 32 通过 0 失败。
- **产出**：`tests/run-tests.sh` 补丁 + 上述三条输出。
- **不达标**：m2 基线被改坏 → 回滚，只在分支重做，不得动 `ok/bad/skip/assert_eq` 的签名。

### E.3 依赖与时间盒

```text
12:00-14:00   A1（开 PR） ∥ A4（改门禁）
14:00-14:30   A2（10 项裁决，当场改 PR）
14:30-19:00   A3（zy compose / yy deploy / rxa check+cron）
19:00-21:00   各自自检，21:00 前 PR 进入 Waiting for review
21:00-23:00   交叉审核（今日例外，不等次日 12:00）
22:00         三行日报照发
```

三条硬约束：**A2 未完成，A3 只写不合并；A4 未完成，A3 的"绿"不算数；A1 红，次日停止新功能。**

### E.4 选做功能：只留接口，不写空壳

原则：只预留**稳定契约**（路径、命令、字段名），不建空脚本、不加没有消费者的 `.env` 键（否则违反 SPEC §3）。

| 选做项 | 现在预留什么（零代码） | 决定要做时改哪里 | 明确不做 |
|---|---|---|---|
| ① 多阶段构建 | compose 的 `build:` 用对象写法，体积以 `docker images` 实测记录 | Dockerfile 加 `AS runtime`，compose 加一行 `target: runtime` | 不预写第二个 stage |
| ② 日志轮转 | `data/logs` 是唯一日志目录；`access.log` 与容器 json 日志已分开（SPEC 9.4） | 新增 `conf/logrotate.d/logops` + README 一节；deploy 不自动安装 | 不加 `LOG_RETAIN_DAYS` 一类无消费者键 |
| ③ 备份恢复 | 无 db 服务（SPEC 1.2 非目标），该项**不适用** | 若改做"配置+产物备份"，接口定为 `backup.sh --out <dir>`、`restore.sh <file>` | 不建空脚本占位 |
| ④ 简易看板 | `out/` 已挂到 `/report/`，`summary.csv` 11 键已冻结 | 生成 `out/dashboard.html` 即自动可访问，无需改 nginx/compose | 不新增 location、不改挂载 |
| ⑤ Makefile | 四个目标对应命令已稳定：`docker compose build` / `up -d` / `./check.sh` / `./analyze.sh` | 新增 Makefile，只做四行薄封装 | 不在 Makefile 写新逻辑 |

三条纪律：接口预留不等于实现，报告里只能写"已预留，未实现"；任何选做开工前必须先有对应测试节；选做不得改已冻结的 CSV 键、端口与服务名。

### E.5 对正文的 6 处调整（本附录生效，下一版合并）

1. §1.1 目标表加"缺口文件"列：①缺 `deploy.sh`/`compose.yml`；②缺 D-01/D-02 修复；③缺 `compose.yml`；④缺 `check.sh`/`conf/crontab`。
2. §3.2 第 3 条"交叉审核"升级为硬门禁：PR 无 review 记录 = 未交付，不计入当日产出。
3. §4.4 精读笔记从"首次 PR 前"提前到 11-30 当日，作为 A1 的交付物。
4. §7 的 11-30 出口门禁替换为 E.2 的 A1—A4 判定，不再以"会开过了"为准。
5. §8 增加两条：未实现的测试节不得判绿；SKIP 必须在汇报里写清数量与原因。
6. 风险 R17（组员无实质产出）从"风险"升级为"当日阻断项"。

### E.6 本补丁的边界

不改 M2 代码（D-02 修复除外，且单独一个 PR）；不做任何选做；不建 dev 分支；不自动安装 cron；不修改已冻结的 `summary.csv` 11 键与容器内 8080。`docs/logops 团队协作方案 v2.1.docx` 仍是 v2.1 正文，附录 E 为增量，下次导出时一并合并，避免两份文件各说各话。
