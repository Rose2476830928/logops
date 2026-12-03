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
