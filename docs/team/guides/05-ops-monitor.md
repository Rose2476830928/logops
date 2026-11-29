# 数据与巡检 任务指南

> 角色：`ops-monitor`　当前负责人：rxa　GitHub：`RXa-rxa`（Write）
> 对应协作方案 v2.1 §3.1 第 5 行。唯一主文件：`check.sh`、`conf/crontab`、`tools/genlogs.sh`（新增）。
> 一句话：**你的脚本是唯一"没人看着也会自己跑"的东西，所以它必须能证明告警分支真的执行过，而不是只有 `exit 0`。**

---

## 1 我负责什么

| 文件 | 状态 | 你的责任 |
|---|---|---|
| `check.sh` | **不存在**，本轮开发 | 全权负责人：四项判定 + 告警日志 + 退出码 |
| `conf/crontab` | **不存在**，本轮开发 | 模板，**不自动安装**（改用户 crontab 属越权动作） |
| `tools/genlogs.sh` | **不存在**，本轮开发 | 样例日志生成器，供全组造测试数据（包括 lsy 的 10 万行核对） |
| `tests/run-tests.sh` 的 m5 节 | **不存在**，本轮新增 | 用例走 PR，由 `test-docs` 评审 |
| `docs/module-notes/m5.md` | 待写 | 第一次 PR 前必交（≤300 字，指行号） |

**不碰**：`analyze.sh`（lsy）、`compose.yml`/`Dockerfile`/`conf/nginx.conf`（zy）、`init.sh`/`deploy.sh`（yy）。

**注意 `conf/` 是两人分管**（v2.1 §3.4）：`nginx.conf` 归 zy，`crontab` 归你，一人一个文件。

---

## 2 本节点要做什么

### 12-01——骨架能 `exit 0`

服务名已定（`WEB_SERVICE=web`），不用等 M4 就能写骨架。当天门禁只要"能跑且 exit 0"。

### 12-02～12-03——四项判定 + 告警真跑过一次

四项判定照 SPEC §12 抄，**不要自己加第五项**：

| 判定项 | 命令 | 告警条件 |
|---|---|---|
| 磁盘 | `df -P / \| awk 'NR==2{gsub(/%/,"",$5);print $5}'` | `> DISK_THRESHOLD`（默认 80） |
| 内存 | `free \| awk '/Mem:/{printf "%d", $3/$2*100}'` | `> MEM_THRESHOLD`（默认 90） |
| 容器 | `docker compose ps --status running \| grep -q "${WEB_SERVICE}"` | 不在 running |
| 端口 | `ss -ltn \| grep -q ":${WEB_PORT} "` | 未监听 |

五条行为约定（SPEC §12，逐条都有判定方法）：

| 约定 | 判定方法 |
|---|---|
| 阈值**严格大于**才告警（D-10） | 造一个恰好等于阈值的值，断言不告警 |
| **首错不退**，全部判定跑完再 exit | 同时制造两类故障，断言 `alert.log` 里出现两行 |
| 全部正常 exit 0，任一告警 exit 1 | `echo $?` |
| 读 `.env`，缺失时用默认值并**警告**，不报错退出 | `mv .env /tmp/` 后跑，期望 exit 0 或 1（取决于实际状态）且 stderr 有警告 |
| 告警日志 `data/logs/alert.log`，追加，格式 `ISO时间 类型 实测值 阈值` | `tail -1 data/logs/alert.log` |

**"告警分支真的执行过"是这一节的唯一硬门槛。** `docker stop` 后 `exit 1` 这条必须自己真跑一遍，把输出贴进 PR：

```bash
docker stop web
./check.sh; echo "exit=$?"        # 期望 1
tail -1 data/logs/alert.log       # 期望有 容器 这一行的实测值与阈值
docker start web
```

顺带一个容易踩的点：`restart: unless-stopped` 下**手工 `stop` 不会被自动拉起**，所以这个演示是稳定的——这正好是 D-09 选 `unless-stopped` 而不是 `always` 的原因（v2.1 §4.3、SPEC §11）。如果容器被 `docker kill` 或 daemon 重启，它才会自动恢复。

### 12-03——crontab 模板

```cron
# logops 巡检与日报模板
# 安装：crontab conf/crontab    （不自动安装，需本人执行）
# 卸装：crontab -r
SHELL=/bin/bash
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
*/5 * * * * cd /abs/path/to/logops && ./check.sh >> data/logs/cron-check.log 2>&1
5 1 * * * cd /abs/path/to/logops && ./analyze.sh --log data/logs/access.log --out out/$(date +\%F) >> data/logs/cron-report.log 2>&1
```

四条写法约束，每条对应一个真实故障：

| 约束 | 不写的后果 |
|---|---|
| 绝对路径 + `cd <仓库根> &&` | cron 的 cwd 是 `$HOME`，脚本报"文件找不到"但手工跑正常 |
| `%` 转义成 `\%` | crontab 里 `%` 是换行分隔符，`date +%F` 会把命令行截断 |
| stdout/stderr 重定向到 `data/logs/cron-*.log` | 出错没有任何痕迹，只能靠猜 |
| `SHELL` 与 `PATH` 显式声明 | cron 的 PATH 与交互 shell 不同，`docker` 常找不到 |

第二行"每日报告"是否保留，取决于 **D-11**（OPEN）。裁决为"挂"就保留；裁决为"不挂"就删掉这一行并在报告里说明。**不要自己决定。**

### 12-04 之前——`tools/genlogs.sh`

全组都要用：lsy 的 10 万行零误差核对、你的告警用例、zy 的日志落盘验证。接口尽量小：

```bash
tools/genlogs.sh --lines 100000 --days 2 --out /tmp/sample.log
```

要求：确定性（同参数同输出，用固定 seed）、含坏行（至少 1 条无法解析行）、含多日期多小时、**不写进 `data/logs/`**（那目录的内容不入库，且会污染真实统计）。

---

## 3 交付物

| 交付物 | 形态 | 必备内容 |
|---|---|---|
| `check.sh` | 脚本 | 四判定 + alert.log + 退出码语义；第二行 `cd "$(dirname "$0")"` |
| `conf/crontab` | 模板 | 两行任务（第二行看 D-11）；含安装/卸装说明注释 |
| `tools/genlogs.sh` | 脚本 | 确定性；`--lines/--days/--out` 三个参数 |
| m5 测试节 | PR 改 `tests/run-tests.sh` | 告警触发用例（停容器 exit 1）+ cron 环境模拟（`env -i`） |
| `alert.log` 样例 | **报告内贴文本** | **不要提交文件**：`data/logs/*.log` 被 `.gitignore` 拦住，提交会被静默忽略 |
| `docs/module-notes/m5.md` | 文件 | ≤300 字，≥2 处行号，≥1 条判断 |

---

## 4 验证命令

```bash
set -a; . ./.env; set +a        # 让 ${WEB_PORT} / ${WEB_SERVICE} 可用

# 正常态
./check.sh; echo "exit=$?"                        # 期望 0

# 告警态（必须真跑）
docker stop web && ./check.sh; echo "exit=$?"     # 期望 1
tail -3 data/logs/alert.log
docker start web

# cron 环境模拟：干净环境、无交互 PATH
env -i /bin/bash -c "cd $(pwd) && ./check.sh"; echo "exit=$?"

# 首错不退：两类故障同时存在时 alert.log 应出现两行
docker stop web; mv .env /tmp/env.bak
./check.sh; echo "exit=$?"
tail -4 data/logs/alert.log
mv /tmp/env.bak .env; docker start web

# crontab 未自动安装
crontab -l 2>/dev/null | grep -c logops         # 期望 0（装过的机器由本人执行）

# m5 用例
./tests/run-tests.sh m5; echo "exit=$?"
```

---

## 5 完成判定

| 项 | 判定 |
|---|---|
| 正常态 | 四项全过时 exit 0，`alert.log` 无新增行 |
| 告警态 | 停容器后 exit 1，`alert.log` 追加一行且含实测值与阈值 |
| 首错不退 | 两类故障时 `alert.log` 出现两行，不是一行就退出 |
| 阈值边界 | 恰好等于阈值时不告警（严格大于，D-10） |
| 缺 `.env` | 有警告、不 crash，仍跑完全部判定 |
| cron 环境 | `env -i` 下行为与非 cron 环境一致 |
| 越权 | 未执行过 `crontab <file>`；仓库里没有 `crontab -r` 之类自动安装逻辑 |
| 不写别处 | `git status --short` 只有你负责的四个文件 |

---

## 6 本轮不做

| 不做 | 理由 |
|---|---|
| 自动安装 crontab | 修改用户 crontab 属越权动作（SPEC §13） |
| 日志轮转 / 清理脚本 | 选做项，本轮一个都不做（D-16） |
| 加告警通知（邮件/webhook） | 非必做，且会引入外部依赖 |
| 在 `check.sh` 里调 `analyze.sh` | 职责不同：巡检判状态，分析出指标 |
| 改 `deploy.sh` 的健康等待逻辑 | 那是 yy 的文件；healthy 语义你只读 |

---

## 7 审核关系

| 谁 | 审什么 |
|---|---|
| 你审 | zy 的 `compose.yml` 中服务名与端口映射（这是 `check.sh` 的唯一外部依赖）；zww 的验收矩阵第 11 项 |
| 审你 | `scripts-a`（yy）、`test-docs`（zww） |
| 必须留的意见 | 一句真实的："`env -i` 这一条我在 WSL 下跑出 exit 1，请贴你的输出"就够，不要写"LGTM" |

---

## 8 答辩必须能回答

1. **`check.sh` 返回 1 是不是脚本坏了？** 不是。1 表示"有告警"，脚本本身完好；两者靠 `alert.log` 区分，cron 里不能把 1 当失败任务处理。
2. **为什么阈值是"严格大于"？** 边界值符合阈值时不该告警，否则每次都误报，人会开始忽略告警。
3. **cron 里最容易错的是什么？** PATH 与 cwd。所以要写绝对路径、`cd` 到仓库根、显式声明 `SHELL`/`PATH`、并把输出重定向。
4. **怎么证明告警分支没坏？** 只有一种证据：真停掉容器、拿到 exit 1、`alert.log` 里有那一行。没有这三样，"告警可用"就是猜的。

---

## 9 每日三行示例

```text
【12-03】rxa（数据与巡检）
昨天：check.sh 四项判定打通，停容器后 exit 1、alert.log 有"容器 未运行"一行（输出贴 PR #9）
今天：conf/crontab 定稿（含 D-11 待定标记）+ tools/genlogs.sh 三个参数；cron 用 env -i 模拟一遍
阻塞：D-11 未裁决，crontab 第二行留了注释掉的占位，裁决后一行改动即可
```
