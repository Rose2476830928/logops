# AGENTS.md — logops

## 权威顺序（2026-12-14）

1. **唯一标准**：`qimo/《Unix与Linux系统》课程设计（Shell与Docker）.docx`（课程原件，不入库）。任何冲突以它为准，验收按它打分。
2. `docs/requirements.md` = 该 docx 的逐节转录，仅作检索索引；与 docx 冲突时以 docx 为准。
3. `docs/PROJECT_SPEC.md`、`docs/risks.md` 只约束**接口事实**（字段/口径/端口/退出码/已知风险）；其余内容冲突时以 docx 为准。
4. **其余全部 md / 手册 / 教程 / 过程记录（含此前的测试手册、ppt-material、测试记录）均为 agent 撰写，可推翻**，不作为验收依据。演示以 docx 要求 + 本仓库可运行性为准。

一键交付的日志分析服务：bash 脚本 + nginx 容器，覆盖 初始化 → 分析 → 部署 → 巡检。给组内成员与 agent 用。

## 技术栈与运行时
- 仅 bash + docker / docker compose，不依赖在线服务；验收机 Ubuntu 22.04，Docker 29.x / Compose v2+。
- 配置全部来自 `.env`（由 `.env.example` 生成）。

## 当前状态（2026-12-03 21:35）
- `origin/main` = `a1a00f6`；M1/M2/M3 已实现，**51 项**测试全过（7/36/8）。
- M4 `compose.yml`、M5 `check.sh`/`deploy.sh`/`conf/crontab` 未实现；10 项裁决 0 项 ACCEPTED。
- 本机 Docker Desktop 可用；WSL Ubuntu 的 Docker 29.1.3 / Compose 2.40.3 已复核，`/mnt/d` 为 9p。
- 本地：docs 分支待审；N1 从 main 切 `feat/n1-compose`。

## 非标准命令

| 目的 | 命令 |
|---|---|
| 环境自检 | `docker version`（必须有 Server 段）→ `docker info` → `docker compose version` |
| 初始化 | `./init.sh`（重复执行必须幂等） |
| 分析 | `./analyze.sh --log <file> --top 10 --out out` |
| 部署 | `./deploy.sh` |
| 巡检 | `./check.sh`（0 正常 / 1 有告警 / 2 参数错） |
| 回归 | `./tests/run-tests.sh <节名>`（m1—m5 或 all） |
| 静态检查 | `bash -n *.sh && shellcheck -x *.sh` |
| 编排 | `docker compose config && docker compose up -d && docker compose ps` |

## 目录地图
- `docs/PROJECT_SPEC.md` — 技术契约（字段/口径/端口/退出码/决策表）；接口只信它。
- `docs/team/submission-spec.md` — 分支、文件名、报告、PR、合并规则。
- `docs/team/dev-issues.md` — 开发问题台账（答辩素材）。
- `tests/run-tests.sh` — 唯一测试入口，按 m1—m5 分节；`data/logs/`、`out/` 是运行产物，不入库。

## 硬约束
1. 不直推 main；作者不批自己、不合自己；合并人必须非作者。
2. 密码/端口/服务名只读 `.env`；不提交 `.env`、日志、产物、姓名+学号。
3. 已冻结接口（`summary.csv` 11 键、容器 8080、服务名 `web`、退出码 0/1/2）只按 SPEC 改；PROPOSED 不得当事实引用。
4. 按节点推进：每个节点先跑节点测试（命令+输出）再进下一节点；同时交 1 条开发问题记录（现象/定位/根因/修复/证据），只写“完成”不算交付。
5. 不 `docker compose down -v`、不 force push、不改 `requirements.md` 与他人主文件（先提 Issue）。

## 报告规约
- 一任务一报告；五模块：功能认知 / 实现计划 / 待协商 / 验证证据 / 四类标注。
- 每个数字写成“命令 + 输入 + 输出 + 退出码”；没跑过写“未验证”；修 bug 必须带一条能在旧代码上变红的断言；不手改产物冒充结果。
- 新踩的坑当天写入 `docs/team/dev-issues.md`，并同步进节点报告。

## 按需加载

| 任务涉及 | 读 |
|---|---|
| 改接口/字段/口径 | `docs/PROJECT_SPEC.md` 第 3—16 章 |
| 提 PR/命名/评审 | `docs/team/submission-spec.md` |
| 写节点报告 | `docs/team/2026-11-30-report-brief.md` |
| 写脚本/排查坑 | `docs/risks.md`、`docs/implementation-guide.md` |
| 课程验收/答辩 | `docs/requirements.md` §7.2/§8.1 |
| 分工与会议 | `docs/collaboration-v2.1.md` |
## 会话启动协议
1. 若存在 `../.workbuddy/memory/MEMORY.md`，先读它与当天日志。
2. 改接口前查 SPEC 决策表状态（ACCEPTED / PROPOSED / OPEN）。
3. 开工前跑 `git status --short` 与 `./tests/run-tests.sh <模块>`。
4. 收尾把新问题写入 `docs/team/dev-issues.md`，把读数写入当天日志（若有记忆目录）；不确定先读代码与 SPEC。
