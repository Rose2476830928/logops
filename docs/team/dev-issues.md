# 开发问题台账

> **用途**：答辩报告第 5 节「关键问题与解决」的原始素材；也是团队复盘的证据。
> **规则**：只记真实发生的问题；每条必须有“现象 / 定位 / 根因 / 修复 / 证据 / Next time”；新问题当天记，编号 `DEV-NNN` 不复用；账本 ≤15 条，超了合并同类。
> **引用方式**：报告里写“见 DEV-003”，不整段复制。

---

## DEV-001　2026-12-02　把“引擎未启动”误判成“没有 Docker”

**现象**：12-02 11:44 在 Windows 上执行 `docker info` 失败，据此写成“Windows 只能做 bash -n，容器验证必须去 ECS/WSL”。13:06 复测，Docker 实际可用。

**定位**：
```bash
docker version          # Client 与 Server 两段；失败时只有 Client
docker context ls       # desktop-linux * 指向 Docker Desktop
docker info --format '{{.ServerVersion}} | {{.OSType}}'
```

**根因**：用一条命令的失败推断了“环境不具备”，没有区分“未安装 / 装了没启动 / context 指错”。

**修复**：环境判断改为三步：`docker version` 看 Server 段 → `docker info` → `docker compose version`；失败先启动 Docker Desktop 再复测。

**证据**（2026-12-02 13:06）：
```text
docker version  → Server: Docker Desktop 4.69.0 / Engine 29.4.0 (linux/amd64)
docker info     → 29.4.0 | linux | overlayfs
docker compose version → v5.1.1
docker images   → logops-web:1.0  73.7MB
```

**Next time**：环境结论必须写 Server 版本与 context，不能拿一条 `docker info` 的失败当“没有 Docker”。

---

## DEV-002　2026-11-30　测试节“空转也判绿”

**现象**：`./tests/run-tests.sh m4` 输出 `0 通过, 0 失败, 0 跳过`，退出码 0；此时 M4 的 `compose.yml` 根本不存在。

**定位**：
```bash
./tests/run-tests.sh m4; echo "exit=$?"
grep -n "want()" -A6 tests/run-tests.sh
```

**根因**：`want()` 只匹配节名，未实现的节名没有任何断言；汇总只看 `FAIL > 0`，空集合与成功集合没区分。

**修复**：未知节名打印用法并 `exit 2`；单节运行 0 条断言判 FAIL（待 zww 在 A4 实施）。

**证据**：
```text
$ ./tests/run-tests.sh m4; echo "exit=$?"
结果: 0 通过, 0 失败, 0 跳过
exit=0
```

**Next time**：门禁先证明“能红”，再证明“能绿”；没有断言跑过的绿色不算通过。

---

## DEV-003　2026-11-30　状态码分布表三列错位

**现象**：10 万行样例的报告第 3 节首行是 `| 89946 | 200 | 0.20% |`，正确应为 `| 200 | 89946 | 89.95% |`。

**定位**：
```bash
./analyze.sh --log data/logs/access-sample.log --out /tmp/a
sed -n '/## 3 状态码分布/,/## 4/p' /tmp/a/report.md
grep -n "read -r" analyze.sh
```

**根因**：`status.tsv` 的列序是 `code<TAB>count`，读取端却写成 `read -r cnt u`（照抄了 `top.tsv` 的 `count<TAB>url`），字段序没有统一约定。

**修复**：改为 `read -r u cnt`；加“表头 + 首行三列语义”两条断言；已在 PR #4 合入，m2 从 32 增至 34。

**证据**：
```text
修复前（tiny.log）：| 3 | 200 | 2500.00% |
修复后（tiny.log）：| 200 | 3 | 37.50% |
./tests/run-tests.sh m2 → 36 通过 / 0 失败 / exit 0（含 D-04 断言，2026-12-02）
```

**Next time**：中间文件第一行写字段名注释，读写两侧都引用同一顺序。

---

## DEV-004　2026-12-02　镜像体积注释与实测不一致

**现象**：`Dockerfile` 注释写“体积约 50MB”，`docker images` 实测 73.7MB；报告里还出现过“73.7MB（旧记录）”。

**定位**：
```bash
docker images logops-web:1.0 --format '{{.Size}}'
grep -n "50MB\|73.7" Dockerfile docs/PROJECT_SPEC.md
```

**根因**：注释按基础镜像估算，没有实测；后续文档在“估算值”和“旧读数”之间来回引用。

**修复**：体积一律以 `docker images` 实测为准；注释与报告改为“实测 73.7MB（2026-12-02）”，不再写约数。

**证据**：
```text
$ docker images logops-web:1.0 --format '{{.Size}}'
73.7MB
$ ./tests/run-tests.sh m3
[PASS] 镜像体积 73.7MB（< 300MB）
```

**Next time**：体积、耗时、行数这类数字只写实测值，并带命令；估算值不进报告。

---

## DEV-005　2026-12-03　容器名不是 service 名

**现象**：`docker compose ps` 显示容器名为 `logops-web-1`，而 `.env` 里 `WEB_SERVICE=web`；若 `check.sh` 用容器名去匹配，会找不到服务。

**定位**：
```bash
docker compose ps
docker compose ps --format '{{.Name}} {{.Service}}'
```

**根因**：Compose 默认容器名是 `<project>-<service>-<index>`，与 service 名不是同一个东西；接口只约定了 service 名 `web`。

**修复**：巡检用 `docker compose ps --status running --services | grep -qx "$WEB_SERVICE"`，不要用容器名；文档里只写 service 名。

**证据**：
```text
$ docker compose ps --format '{{.Name}} {{.Service}}'
logops-web-1 web
```

**Next time**：接口里只认 service 名，容器名是运行时生成物，不能写进契约。

---

## DEV-006　2026-12-03　巡检内存判定在 Git Bash 上恒报 100%

**现象**：`check.sh` 首次在 Windows Git Bash 跑正常路径，直接 `[ALERT] [内存] 实测 100% 阈值 90%`，退出码 1；当时宿主机内存占用远不到 90%。

**定位**：
```bash
command -v free; echo "rc=$?"          # Git Bash 没有 free
head -6 /proc/meminfo                  # 有 MemTotal/MemFree，没有 MemAvailable
awk '/^MemTotal:/{t=$2} /^MemAvailable:/{a=$2} END{print (t-a)/t*100}' /proc/meminfo
```

**根因**：`free` 不存在时退回读 `/proc/meminfo`，MSYS 的该文件只提供 `MemFree`、没有 `MemAvailable`；awk 里 `a` 保持未赋值，`(t-a)/t` 退化成 `t/t`，恒等于 100%。缺少字段时 awk 不报错，所以静默算出一个"合法"的假读数。

**修复**：兜底分支先要求 `MemAvailable` 行真的存在（`has` 标记），不存在就不输出数字；脚本收到空值改判"无法测量"，打印 `[WARN]` 并计入 `SKIPS`，结论行写"3 项正常，1 项跳过"，不写成"四项正常"。

**证据**：
```text
$ ./check.sh（修复前）
[ALERT] 2026-12-03T22:04:18+08:00 [内存] 实测 100% 阈值 90%
rc=1

$ ./check.sh（修复后，Windows Git Bash）
[WARN] 内存占用实测失败（无 free，且 /proc/meminfo 缺 MemAvailable；Windows Git Bash 即此情况），本项跳过
[OK] 磁盘 / 使用 60%；[OK] 容器 web 状态 running；[OK] 端口 8080 已监听
巡检结论: 3 项正常，1 项跳过（见上方 WARN，判定不完整）
rc=0

$ ./check.sh（修复后，WSL Ubuntu 26.04）
[OK] 内存 使用 62%（阈值 90%）；巡检结论: 四项正常；rc=0
```
同一坑还有第二处：Windows 上 `docker info` 单次约 20s（`real 0m19.964s`），原实现在容器判定与端口兜底各调一次，巡检总耗时 68s；改为缓存后 53s，WSL 侧 0.8s。

**Next time**：从 `/proc` 类伪文件读指标时必须校验关键字段存在；缺字段要报"测不了"，不能让它算出一个数。

---

## DEV-007　2026-12-03　Windows 上新增脚本以 100644 入库，clone 后跑不起来

**现象**：干净 clone 到 WSL 后 `./deploy.sh` 直接 `bash: ./deploy.sh: Permission denied`，`rc=126`；而同一份 clone 里 `./init.sh`、`./analyze.sh` 都能跑。

**定位**：
```bash
git ls-files -s init.sh check.sh deploy.sh
# 100755 init.sh / 100644 check.sh / 100644 deploy.sh
git config --get core.filemode      # false
```

**根因**：工作区在 Windows（NTFS 没有 Unix 执行位），仓库 `core.filemode=false`，`git add` 不读工作区的 +x，新文件一律记成 `100644`。历史脚本是早前在 Linux 侧入库的，所以 100755；新增的三个文件全部踩中。

**修复**：不看工作区 mode，直接改索引：`git update-index --chmod=+x check.sh deploy.sh`，提交后在 `git ls-files -s` 里确认 `100755`。

**证据**：
```text
修复前 clone：bash: ./deploy.sh: Permission denied（rc=126）
修复后：git ls-files -s deploy.sh → 100755 7c06164… 0	deploy.sh
        clone 内 ls -l deploy.sh → -rwxr-xr-x，./deploy.sh 正常跑完 14s
```

**Next time**：在 Windows 上新增任何脚本，提交后必须 `git ls-files -s <file>` 确认是 `100755`；只看 `ls -l` 的结果会被 `core.filemode=false` 骗过去。

---

## DEV-008　2026-12-03　部署预检把"宿主自己写的日志"判成不可写

**现象**：`deploy.sh` 加了日志可写预检后，连续两次误拦：第一次把 nginx 自己创建的 `access.log`（`101:644`）判成不可写；收窄到"属主不是 101 才查 other 位"后，第二次又把 `deploy-fail.log`（属主是运行部署的用户、`1000:644`）判成不可写，导致失败一次后**再也部署不起来**——被自己的产物拦住。

**定位**：
```bash
stat -c '%u %a %n' data/logs/*.log
# 101 644 access.log      ← nginx 自己写的，属主可写，正常
# 1000 644 deploy-fail.log ← deploy.sh 自己写的，容器根本不写它
```

**根因**：两个判据都错。(1) 只看 other 写位，忽略"属主就是容器用户"时 owner 位已足够；(2) 扫描范围写成 `data/logs/*.log`，把 `alert.log`、`cron-check.log`、`deploy-fail.log` 这些宿主脚本的产物也纳入判定。

**修复**：只判 nginx 真正写的两个文件（`conf/nginx.conf:9` 的 error.log、`:28` 的 access.log）；属主等于 `WEB_UID`（101）时直接放行，否则才要求 other 写位。

**证据**：
```text
修复前： [ERROR] 前置: 日志文件 data/logs/deploy-fail.log 属主 1000、权限 644 … rc=1
修复后： ./deploy.sh → 部署完成，总用时 10s；rc=0；curl / → root=200
```

**Next time**：预检的作用域要跟着"谁真正要写"走，不能用一个通配符概括一个目录；误报比不报更糟——它会把上一轮的产物变成下一轮的阻塞。

---

## DEV-009　2026-12-03　`| tail -1` 吞掉退出码，提交落到错误分支

**现象**：`git switch feat/m5-check-deploy 2>&1 | tail -1 && git commit …` 这条链在切换失败（工作区有未提交的 run-log 改动）时仍继续执行，`deploy.sh` 被提交到了 `docs/n2-m5-dev` 上。

**定位**：
```bash
git switch feat/x 2>&1 | tail -1; echo $?   # 0 —— 管道返回的是 tail 的状态
git status --short                          # M docs/team/2026-12-03-run-log.md 挡住了切换
```

**根因**：`set -o pipefail` 只在脚本里生效，交互命令没有；`cmd | tail` 的退出码是 `tail` 的，`&&` 照样往下走。

**修复**：提交落错分支后用 `git revert`（不是 `reset`/force push，远程已推送）撤掉该提交，再在正确分支重提。命令链改为先 `git switch …; echo rc=$?` 再决定是否提交。

**证据**：
```text
git log --oneline docs/n2-m5-dev → 9413470 M5 新增 deploy.sh …（误入）
                                  → 9ed26c4 Revert "M5 新增 deploy.sh …"
git log --oneline feat/m5-check-deploy → 3699b28 M5 新增 deploy.sh 六步一键部署
```

**Next time**：任何"切换分支/切目录"的命令后面不要接 `| tail`；要看输出就分两步，用 `$?` 判断成败。

---

## DEV-010　2026-12-03　占比分母改了，但报告里多一行 100% 让四类合计变成 200%

**现象**：把四类占比的分母从总行数改成"有效请求数"（D-01）后，顺手在第 1 节也加了一行 `| 有效请求数 | N | 100.00% |`。用同一套求和逻辑核对"四类合计"时得到 `200.00`，看上去像分母又改错了。

**定位**：
```bash
./analyze.sh --log tests/fixtures/tiny.log --out /tmp/m2a
awk -F'|' '/^## 1 总览/,/^## 2/' /tmp/m2a/report.md \
  | awk -F'|' '$4 ~ /%/ { gsub(/[% ]/, "", $4); s += $4 } END { printf "%.2f\n", s }'
# 200.00
```

**根因**：`有效请求数` 这一行的占比天然是 100.00%，和四类并列在同一张表里时会被"占比列求和"的逻辑当成第五类。分母没错，是表格口径自相矛盾。

**修复**：`有效请求数` 只保留在头部表（`| 项 | 值 |`）里出现一次，第 1 节只留 2xx/3xx/4xx/5xx 四行；测试侧用 `pct_sum` 按行名前缀过滤求和，期望值写死 `100.00`。

**证据**：
```text
修复前： sum=200.00（§1 五行相加）
修复后： tiny.log → 100.00；坏行场景（总 2 行、坏 1 行）→ 100.00
旧代码同一断言： [FAIL] D-01 坏行场景四类占比合计  期望 100.00  实际 50.00
```

**Next time**：百分比列只有在"同一分母、互斥且穷尽"时才可直接相加；表里混进一行 100% 的汇总行，就必须在核对脚本里按行名过滤，不能整列求和。
