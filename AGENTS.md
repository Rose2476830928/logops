# AGENTS.md — logops 一键交付的日志分析服务

> 读法：概览层 30 秒 → 核心规则层（动手前必读）→ 参考层（按需查）
> 权威顺序：课程要求（`docs/requirements.md`）→ 技术契约（`docs/PROJECT_SPEC.md`）→ 本文件 → 协作方案。本文件是**指令**，不是设计文档；与课程要求冲突时以课程要求为准并回来改本文件，**本文件不能推翻课程要求**。

---

## 一、概览层

**项目一句话**：把"手工 tail 日志 + 粘贴 Excel"变成"一条命令交付"——五个 Shell 脚本 + 一组容器，实现 初始化 → 分析 → 部署 → 巡检 的闭环，最终现场向教师演示。

**技术与运行方式**

| 项 | 取值 |
|---|---|
| 语言/工具 | 仅 bash + docker / docker compose（不得依赖在线服务） |
| 目标环境 | Ubuntu 22.04 + Docker 24 + Compose v2 |
| 运行方式 | `./init.sh` → `./analyze.sh` → `./deploy.sh`，`./check.sh` 由 cron 调用 |
| 配置来源 | 全部密码/端口来自 `.env`（由 `.env.example` 复制生成） |
| 交付形态 | public Git 仓库 + 现场演示 + 8 节设计报告 |

**当前状态**（2026-11-29 核实）

- 分支：`main` 为常绿基线（HEAD `596cc51`），受 ruleset 保护：**任何人都不能直推**，必须 PR + 1 个非作者批准
- 已完成：M1 `init.sh`、M2 `analyze.sh`、M3 `Dockerfile` + `conf/nginx.conf`（+ `tests/run-tests.sh` 三节共 47 项断言）
- 未复跑：M1 的 7 项与 M3 的 8 项需 docker daemon；最近一次复跑只有 M2 的 32 项（全过）
- 待开发：M4 `compose.yml`、M5 `check.sh` + `deploy.sh` + `conf/crontab`
- 待修缺陷：`report.md` 状态码分布表列错位等 4 项，登记在 `docs/PROJECT_SPEC.md` 决策表 D-01—D-04
- 已知框架缺陷：`./tests/run-tests.sh m4` 会静默通过（`want()` 不认未实现的节名，输出"0 通过"且 exit 0），M4/M5 的用例补上前不可当作验证依据

**代码布局**

```text
logops/
├── init.sh / analyze.sh                           # 已实现（M1 / M2）
├── check.sh / deploy.sh                           # 待实现（M5）
├── Dockerfile                                     # 已实现（M3）
├── compose.yml                                    # 待实现（M4）
├── .env.example                                   # 已实现（M1 配套）
├── conf/nginx.conf                                # 已实现（M3）
├── conf/crontab                                   # 待实现（M5）
├── data/logs/                                     # 挂载进容器的日志（内容不入库）
├── out/                                           # 生成的报告（内容不入库）
├── tests/run-tests.sh + fixtures/                 # 已实现（47 项断言）
├── docs/requirements.md                           # 课程要求原文（最高依据）
├── docs/PROJECT_SPEC.md                           # 技术契约（字段/口径/端口/阈值/退出码）
├── docs/report.md                                 # 设计报告（8 节，待写）
├── docs/team/README.md                            # 团队协作目录规范（命名/提交/分支策略）
├── docs/team/guides/                              # 六份角色任务指南（组长维护，成员只读）
├── docs/team/reports/                             # 节点报告（本人写本人那份）
├── docs/module-notes/                             # 模块精读笔记（首次提 PR 前必交）
└── README.md                                      # 三条命令 + 分工表（待更新）
```

---

## 二、核心规则层

### 2.1 命令表

> 下表是**契约**：命令行必须与此一致，否则组内互相对不上。具体字段与口径见 `docs/PROJECT_SPEC.md`。

| 动作 | 命令 | 现状 |
|---|---|---|
| 装依赖 | 手工确认 `bash docker "docker compose" awk sed grep` 可用 | 无包管理器依赖 |
| 初始化 | `./init.sh`（重复执行必须幂等） | 已实现（M1） |
| 跑分析 | `./analyze.sh --log <file> --top <N> --out <dir>` | 已实现（M2），有 4 项待修缺陷 |
| 部署 | `./deploy.sh`（build → up → 等 healthy → analyze → 打印地址） | 待实现（M5） |
| 巡检 | `./check.sh`（正常 exit 0，异常 exit 1 并写 alert.log） | 待实现（M5） |
| 起停容器 | `docker compose up -d` / `docker compose ps` / `docker compose down` | 待实现（M4） |
| 静态检查 | `shellcheck *.sh`（提交前告警必须为 0） | 基线已清零，新增代码需重跑 |

### 2.2 非标准约束（违反必出假故障）

1. **`.env` 只能由 `.env.example` 生成**，脚本里任何密码/端口都读环境变量，写死一行就算不合格。
2. **路径全部相对仓库根**：每个脚本第二行 `cd "$(dirname "$0")"`，cron 调用时也一样——否则 cron 的 cwd 不是仓库根，报"文件找不到"但手工跑正常。
3. **cron 里必须写绝对路径**，并把 stdout/stderr 重定向到 `data/logs/*.log`；交互环境的 PATH 与 cron 不同。
4. **日志必须落 `data/logs/`**（容器卷挂载），不要把日志写进容器内层——`compose down` 就没。
5. **宿主端口默认 8080**，80 常被占用；端口从 `.env` 的 `WEB_PORT` 读。
6. **幂等**：所有"建目录/生成文件/起容器"都要先判断存在性，重复执行输出"已存在，跳过"而不是报错。
7. **`out/` 与 `data/logs/` 的内容不入库**，只有 `.gitkeep` 入库。

### 2.3 判定纪律

- **什么算完成**：脚本能在**干净 clone 的机器上**从零跑通，且验收清单对应项现场演示通过——不是"我机器上跑过了"。
- **什么算失败**：
  - 命令返回 0 但预期产物不存在（`report.md` 没生成、容器没 healthy）；
  - 报错信息缺失或只有 `set -e` 的裸退出，看不出哪一步挂了；
  - 指标数字与手工 `grep`/`awk` 对不上（要求误差为 0）。
- **哪种"看起来好了"其实是假象**：
  - `docker compose ps` 显示 `Up` 但状态是 `unhealthy`——健康检查没配或 `start_period` 太短；
  - `analyze.sh` 跑完没报错，但日志是 `.gz` 未解压，指标全是 0；
  - 报告里数字是手工填的、不是脚本算出来的；
  - `check.sh` exit 0 但告警分支从未被执行过（没有"故意制造故障"的验证）。
- **报告数字纪律**：任何写进报告/README 的指标必须是脚本真实输出，注明生成命令与日志文件；不许估算、不许占位后忘记替换。

### 2.4 禁止事项

- **不可逆操作**：不 `docker compose down -v`（删卷即删数据）；不 `git push --force`；不改写已推送的历史。
- **不可改的文件**：`docs/requirements.md` 只做转录性修正，不改课程要求本身；他人负责的脚本不直接改，先提 Issue。
- **不可越界的目录**：`docs/team/guides/` 由组长维护（成员只读，有意见走 Issue 或 PR）；`docs/team/reports/` 只写自己那份（文件名带角色，代写等于伪造证据）。
- **不可入库的内容**：`.env`、任何真实密码/密钥、`data/logs/` 下的真实日志、`out/` 产物、**个人姓名 + 学号**（public 仓库；分工表按课程要求提交，是否公开学号先确认）。
- **不可伪造的数字**：测试结果、镜像体积、耗时、截图必须是真实运行所得。

---

## 三、详细参考层

### 3.1 文档索引

| 文档 | 内容 | 何时读 |
|---|---|---|
| `docs/requirements.md` | 课程要求全文（目标、M1-M5、约束、进度、验收清单、评分、附录脚本骨架） | 每次动手前；验收前逐条对照 8.1 |
| `docs/PROJECT_SPEC.md` | **技术契约**：模块边界、环境变量、日志字段、六类指标口径、CSV 字段、参数与退出码、端口与卷、阈值、cron、回滚、验收标准、决策表（ACCEPTED / PROPOSED / OPEN） | 改任何接口前；写 PR 前 |
| `docs/logops 团队协作方案 v2.1.docx` | **当前执行版**：规约体系、六人分工（到文件）、模块交付模板、协调机制、GitHub 流程、开发节点 | 开工前通读；每节点对照 |
| `docs/collaboration-v2.1.md` | 上面的可版本管理 Markdown 源（内容同 DOCX，便于 PR 评审） | 改协作方案时 |
| `docs/implementation-guide.md` | **实现说明与学习指引**：数据流、状态标记、逐脚本行号级拆解、容器与编排原理、跨模块契约、答辩预演、待验证清单 | 读代码前；答辩准备时 |
| `docs/risks.md` | 风险台账：触发场景 / 影响范围 / 规避 / 验证方法 | 写每个模块前对照一次 |
| `docs/workflow.md` | Git 操作手册：首次配置、日常拉取、提交六步、PR 合并、冲突处理、报错对照表 | 首次接入；命令报错时 |
| `docs/collaboration.md` | 账号类型、访问方式、权限角色、分支保护设置、红线 | 新成员接入；改权限/加人时 |
| `docs/team/README.md` | **团队协作目录规范**：目录用途、文件命名、提交约定、节点报告模板、分支策略评估（为何不建 dev） | 交报告前；想开新分支前 |
| `docs/team/guides/<角色>.md` | **我的任务指南**：授权文件、按节点的任务、验证命令、完成判定、本轮不做、答辩必答 | 每天开工前看自己那份 |
| `docs/report.md` | 设计报告（8 节，见 3.5） | 定稿阶段 |
| `README.md` | 三条命令 + 分工表（**待更新，见协作方案 v2.1 3.1 第 6 行**） | 对外展示、新人上手 |
| `AGENTS.md`（本文件） | 组内工作约束与判定纪律 | 每次开工前 |
| `docs/logops 团队协作方案 v2.0.docx` | 已被 v2.1 取代（仅存档）；其中"组长可 bypass 直推""推送一律 SSH"等表述已被实测推翻 | 查旧决策时 |
| `docs/logops 团队协作方案 v1.1（基线先行）.docx` | 历史版本（仅存档） | 查旧决策时 |
| `docs/logops 团队协作方案（两周压缩版）.docx` | v1.0：规约与合并前 12 项检查（排期与分工已被取代） | 查检查项时 |

### 3.2 模块地图

| 模块 | 文件 | 负责人 | 依赖 | 状态 |
|---|---|---|---|---|
| M1 初始化 | `init.sh`、`.env.example` | 脚本开发 A | 无 | 已实现 |
| M2 分析 | `analyze.sh` | 脚本开发 B | 需样例日志 | 已实现（4 项缺陷待修） |
| M3 镜像 | `Dockerfile`、`conf/nginx.conf` | 容器与镜像 | 无 | 已实现 |
| M4 编排 | `compose.yml` | 容器与镜像 | M3 | 待开发（关键路径） |
| M5 部署 | `deploy.sh` | 脚本开发 A | M1、M2、M4 | 待开发 |
| M5 巡检 | `check.sh`、`conf/crontab` | 数据与巡检 | M4（服务名） | 待开发 |
| 测试与文档 | `tests/`、`docs/report.md`、`README.md` | 测试与文档 | 全部 | 测试框架已实现，文档待更新 |

> 负责人姓名在群内登记表维护，本文件只记角色，避免把个人信息写进长期规约（仓库是 public）。

### 3.3 约定与命名

- **提交信息**：`<模块> <动词> <对象>`，例：`M2 实现 TOP N 统计`、`M4 修正 healthcheck 间隔`。一个提交只做一件事。
- **分支**：`main` 保持可运行；功能走 `feat/m2-analyze`、修复走 `fix/check-exit-code`。
- **脚本风格**：
  - 首行 `#!/usr/bin/env bash`，紧随 `set -euo pipefail`；
  - 统一 `log(){ printf '[%s] %s\n' "$(date +%T)" "$*"; }`；
  - 参数解析用 `case`，`--help` 打印用法 exit 0，参数缺失 exit 2，依赖缺失 exit 1；
  - 变量一律加引号 `"$VAR"`；临时文件用 `mktemp` 并在 `trap` 里清理。
- **命名**：脚本 `动词.sh`、配置 `conf/<组件>.conf`、产物 `out/report.md` + `out/summary.csv`（固定这两个名字，验收按名查找）。

### 3.4 踩坑根因（边踩边补，每条写"现象—定位—修复"）

| 现象 | 根因 | 修复 |
|---|---|---|
| cron 任务不执行，手工跑正常 | cron 的 PATH/cwd 与交互 shell 不同 | 脚本内 `cd "$(dirname "$0")"`，cron 写绝对路径 + 重定向日志 |
| `compose ps` 显示 Up 但服务 502 | 容器起来了、应用没就绪 | 配 `healthcheck` + `depends_on: condition: service_healthy` |
| `analyze.sh` 指标全 0 | 日志是 `.gz`，`wc -l` 读不到内容 | 先 `zcat`/`zgrep` 判断后缀再选读取方式 |
| `init.sh` 第二次执行覆盖了 `.env` | 缺 `[[ -f .env ]]` 判断 | 存在即跳过并打印"已存在，跳过" |

### 3.5 Markdown 报告格式要求（组内统一）

写任何 `.md` 交付物（报告、踩坑记录、Issue 描述）时遵守：

1. **一页能读完的结构**：标题 → 一句话结论 → 正文分节；不写引言套话。
2. **数字必须可追溯**：每个指标写清"命令 + 输入文件 + 输出值"，例：`awk '$9 ~ /^5/' access.log | wc -l → 37`。截图必须配同一份命令。
3. **表格优先于段落**：对比、清单、参数说明用表格；流程用有序列表。
4. **代码块标语言**：`bash` / `yaml` / `text`，贴近真实可复制执行。
5. **踩坑统一三段式**：现象 → 定位（用了什么命令看到根因）→ 修复（改了什么）。
6. **不写"已完成/测试通过"**：写"哪条命令、什么输出、什么退出码"。
7. **设计报告固定 8 节**（课程 7.5）：需求与范围 / 总体设计 / 脚本设计 / 容器与编排 / 关键问题与解决 / 测试与验收 / 分工与贡献 / 不足与改进。

### 3.6 渐进式披露（本文件与相关文档的分层）

```text
第 0 层  README.md            对外：三条命令 + 分工表，30 秒能跑
第 1 层  AGENTS.md 一、概览层   组内：项目是什么、现在到哪、文件在哪
第 2 层  AGENTS.md 二、核心规则层 动手前必读：命令契约、判定纪律、禁止事项
第 3 层  AGENTS.md 三、参考层    按需查：文档索引、模块地图、约定、踩坑、报告格式
第 4 层  docs/requirements.md  权威原文：课程要求、验收清单、评分
```

新增内容时的放置规则：**能一句话说清的进第 1 层；会让人做错事的进第 2 层；需要查的进第 3 层；课程原文只进 `docs/requirements.md`。** 不要把课程原文抄进本文件。

### 3.7 团队协作目录（`docs/team/`）

**权威文件是 `docs/team/README.md`**，本节只写"会让人做错事"的部分，不复述全文。

| 路径 | 写什么 | 谁写 |
|---|---|---|
| `docs/team/README.md` | 目录用途、命名、提交约定、报告模板、分支策略 | 组长 |
| `docs/team/guides/<角色>.md` | 六份角色任务指南（授权文件、按节点任务、验证命令、完成判定） | 组长；成员只读 |
| `docs/team/reports/YYYY-MM-DD-<node>-<role>.md` | 节点报告，一个节点一份 | 角色本人 |
| `docs/module-notes/<模块>.md` | 模块精读笔记（≤300 字，必须指行号） | 该模块负责人 |

四条规矩：

1. **命名全小写 ASCII**：日期在前、角色 slug 固定六个（`lead` / `scripts-a` / `scripts-b` / `container-image` / `ops-monitor` / `test-docs`）。中文文件名在 git 里显示成八进制转义，评审看不清。
2. **报告固定五段 + 四类标注**：交付物 / 验证命令与真实输出 / 未完成与原因 / 风险与阻塞 / 下节点计划；交付物逐项标 `①已验证通过 ②已实现未充分验证 ③尚未实现 ④设计待裁决`，与 `PROJECT_SPEC.md` 的 ACCEPTED / PROPOSED / OPEN 三态对应。
3. **不建索引文件**：索引要人手更新，"改了正文忘改索引"会让索引变谎言。用 `ls docs/team/reports | sort` 或 `git log -- docs/team/reports`。
4. **报告不混进代码 PR**：报告 PR 只碰一个文件、≤150 行，与代码 PR 零文件交集，因此可以随时合，不必等节点。

**关于 dev 分支**：本项目**不设**贯穿生命周期的 `dev` 分支。否决性理由是"`dev→main` 若 squash 会让多人提交塌成一个合并者的提交"（伤过程分与"这个模块谁写的"追溯）与"验收对象漂移"（验收在 dev 上跑、交付物在 main）。异常时按需开 `integ/<简述>`（最长 2 天）+ 节点 tag `node-integration` / `node-freeze`。完整九条判定见 `docs/team/README.md` §6。

### 3.8 变更记录（近一月）

| 日期 | 变更 | 作者 |
|---|---|---|
| 2026-11-19 | 仓库初始化：`.gitignore`、`README.md` 占位、`docs/requirements.md`、目录骨架、本文件 | 组长 |
| 2026-11-29 | 事实性修正：状态块、命令表现状、代码布局、文档索引（补 `PROJECT_SPEC.md` 与协作方案 v2.1）、模块地图加状态列。**未新增任何规约** | 组长 |
| 2026-11-29 | 新增 `docs/team/` 与 `docs/module-notes/`：代码布局补 4 个路径、文档索引补 2 行、新增 §3.7 团队协作目录规约（命名 / 报告四类标注 / 不建 dev 分支的理由）、2.4 补"不可越界的目录"一条 | 组长 |
