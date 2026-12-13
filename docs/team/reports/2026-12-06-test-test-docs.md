# 2026-12-06 个人专项测试报告 · test-docs（zww）

> 按附录 B.5 执行 W1–W9。2026-12-13 在阿里云 ECS 实测，测试提交为 `a55e45d`（`test/baseline-1205`）。首次全量回归 86 通过、1 失败、0 跳过，rc=1。排除环境问题后复跑为 87 通过、0 失败、0 跳过，rc=0。W9 的故障注入单独统计。

## 1 功能认知

我负责公共测试入口 `tests/run-tests.sh`、README 复跑以及验收取证。模块实现与业务脚本由各自负责人维护。全量测试从各模块汇总通过、失败和跳过，供组长判断能否验收。

1. `tests/run-tests.sh:22-30` 校验节名，未知节返回 2。
2. `tests/run-tests.sh:36-38` 用 `assert_eq` 对比固定预期与实际值。
3. `tests/run-tests.sh:416-424` 输出三类计数，单节没有用例或存在失败时返回 1。

我判断应保留两层保护。若只检查汇总失败数，拼错节名后可能一个断言都没跑却退出 0。W9 在临时脚本副本里把总请求数预期从 8 改成 9，确认该断言真实报错后移除副本。

## 2 测试计划

| # | 步骤 | 可复制命令 | 期望 | 依赖 |
| --- | --- | --- | --- | --- |
| 1 | 核对版本和全量、分节 | `git rev-parse --short HEAD && ./tests/run-tests.sh all` | `a55e45d` 的 Linux 判据为 87/0/0，分节 7/48/8/11/13 | Docker、Compose、nginx 基础镜像 |
| 2 | 测入口与静态检查 | `./tests/run-tests.sh m9; printf 'rc=%s\n' "$?"` | 未知节返回 2，已知节单独运行，脚本语法及静态检查通过 | Bash、ShellCheck、M4 的容器环境 |
| 3 | 照 README 复跑 | `./init.sh && ./analyze.sh --log data/logs/access.log --out out && ./deploy.sh` | 初始化、分析、部署依次跑通 | 先按 README 准备日志，镜像可用 |
| 4 | 验证错误断言会报错 | `bash tests/zww-w9-probe.sh m2` | 预期值临时改错后恰好一条失败，退出 1 | 只在独立副本使用测试脚本副本 |

## 3 问题索引（详情见第 6 节）

| 编号 | 一句话 | 严重度 | 状态 |
| --- | --- | --- | --- |
| T-test-docs-01 | 基础镜像拉取失败 | 环境 | 已排除并复测 |
| T-test-docs-02 | 最小环境缺 Compose 导致巡检返回 1 | 环境 | 已排除并复测 |

## 4 验证证据

Ubuntu 22.04.5 LTS，Docker 29.1.3，独立目录内的 Compose 2.40.3（Ubuntu 包）及 ShellCheck 0.8.0。执行目录 `~/logops-zww-1213.qIyj7t/old`。表中的原始 stdout/stderr 与退出码分别保存在同一测试根目录的 `evidence/*.out` 和 `evidence/*.rc`。

| 编号 | 用例 | 命令或动作 | 期望 | 实际 | 退出码 | 判定 | 证据 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| W1 | 全量 | `./tests/run-tests.sh all` | 87/0/0 | 首轮 86/1/0，正式复跑 87/0/0 | 1 / 0 | PASS | `old-all.out`、`old-verified.out` |
| W2 | 分节 | `./tests/run-tests.sh all` 后按 `===` 节标题汇总 `[PASS]`、`[FAIL]`、`[SKIP]` | 7/48/8/11/13 | M1 7/0/0，M2 48/0/0，M3 8/0/0，M4 11/0/0，M5 13/0/0 | 0 | PASS | `old-verified-splits.out` |
| W3 | 未知节 | `bash tests/run-tests.sh m9` | 显示用法，退出 2 | 显示用法 | 2 | PASS | `old-unknown.out` |
| W4 | M4 单节 | `./tests/run-tests.sh m4` | 退出 0 | 11 通过、0 失败、0 跳过 | 0 | PASS | `old-m4.out` |
| W5 | 语法 | `for f in ./*.sh tests/run-tests.sh; do bash -n "$f" \|\| exit; done` | 无语法错误 | 无输出 | 0 | PASS | `old-syntax.out` |
| W6 | ShellCheck | `shellcheck -x init.sh analyze.sh check.sh deploy.sh`、`shellcheck -x tests/run-tests.sh` | 无告警 | 两条均无输出 | 0 / 0 | PASS | `old-shellcheck-main.out`、`old-shellcheck-tests.out` |
| W7 | README | `./init.sh`、`./analyze.sh --log data/logs/access.log --out out`、`./deploy.sh` | 三步成功 | 三步均成功；部署脚本报 11s，首页 200 | 0 / 0 / 0 | PASS | `old-W7-init.out`、`old-W7-analyze.out`、`old-W7-deploy.out` |
| W8 | 样例 | 执行 README 的 awk 生成命令，再 `wc -l < data/logs/access-sample.log` 和 `./analyze.sh --log data/logs/access-sample.log --out out` | 100000 行，分析退出 0 | 100000 行，分析完成 | 0 / 0 | PASS | `old-W8-lines.out`、`old-W8-analyze.out` |
| W9 | 负向断言 | `bash tests/zww-w9-probe.sh m2` | 只剩 47 通过，1 失败 | 47/1/0，失败为总请求数断言 | 1 | PASS（预期内失败） | `old-w9.out`、`old-w9-diff.out` |

```text
用法: tests/run-tests.sh [all|m1|m2|m3|m4|m5]
结果: 7 通过, 0 失败, 0 跳过
结果: 48 通过, 0 失败, 0 跳过
[FAIL] 总请求数
结果: 47 通过, 1 失败, 0 跳过
结果: 86 通过, 1 失败, 0 跳过
结果: 87 通过, 0 失败, 0 跳过
```

## 5 四类标注

- ① 已验证：W3–W9，W1/W2 的实测和退出码见第 4 节。
- ② 已实现未充分验证：其他操作系统上的结果未在本轮补测。
- ③ 尚未实现、④ 设计待裁决：本次专项范围内没有新增结论。

## 6 问题清单（集中展示）

### T-test-docs-01 基础镜像获取失败

- **现象与复现**：ECS 上 `docker pull nginx:1.27-alpine` 失败，记录见 `image-pull.out`。期望镜像在本机可用，实际 Docker 返回镜像解析失败。
- **定位**：两份测试副本克隆成功，Compose 配置可解析，问题出现在解析 `Dockerfile` 的 nginx 基础镜像时。
- **根因**：直接原因是本机缺指定镜像且拉取未成功。触发条件是从无镜像缓存的 ECS 构建。环境准备时若只检查 Docker 进程，无法确认基础镜像已就绪。上游镜像服务返回错误的细节未进一步确认。
- **影响与处理**：对齐附件 SHA-256 后执行 `docker load -i nginx-1.27-alpine.tgz`，输出 `Loaded image: nginx:1.27-alpine`，rc=0。全量、M4 和 README 部署已补测，状态已恢复。

### T-test-docs-02 最小环境未找到 Compose

- **现象**：首次全量 M5 有一条失败，最小环境巡检期望 0，实测 1。
- **复现与定位**：`env -i /bin/bash -c "docker compose version"` 输出 `docker: unknown command: docker compose`，rc=1。隔离挂载可被 Docker 默认发现的 Compose 目录后，同一命令显示 Compose 2.40.3 并返回 0。
- **根因**：直接原因是 Compose 只在交互环境的自定义工具目录可见。触发条件是 `env -i` 清空该配置。环境准备仅核对交互式 Compose 会漏掉 cron 的最小环境。
- **复测**：中途一次用未初始化的工作副本验证，因缺 `.env` 串联失败，保留在 `old-recheck.out`。按手册重新初始化、部署后再跑的正式结果见 `old-verified.out`。已排除并复测。
