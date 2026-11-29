# 脚本开发 A 任务指南

> 角色：`scripts-a`　当前负责人：yy　GitHub：`Youth-winner`（Write）
> 对应协作方案 v2.1 §3.1 第 2 行。唯一主文件：`init.sh`、`deploy.sh`。
> 一句话：**M1 只做必要修补；M5 的 `deploy.sh` 从零写，且它是全组最后一块拼图——它跑通，一键交付才算成立。**

---

## 1 我负责什么

| 文件 | 状态 | 你的责任 |
|---|---|---|
| `init.sh`（161 行） | 已实现（基线） | 只修缺陷，不重构；7 项用例必须能复跑 |
| `deploy.sh` | **不存在**，本轮开发 | 全权负责人，从骨架到串通 |
| `.env.example` | 已实现 | 新增键必须先提 Issue（会同时影响 SPEC §3 与三个消费者脚本） |
| `tests/run-tests.sh` 的 m1 与 deploy 节 | 已有一节 | 新增用例走 PR，由 `test-docs` 评审；**不改框架部分**（`ok`/`bad`/`skip`/`assert_eq`/`want`，第 24—38 行） |
| `docs/module-notes/m1.md` | 待写 | 第一次 PR 前必交（v2.1 §4.4，≤300 字，必须指行号） |

**不碰**：`analyze.sh`（lsy）、`compose.yml`/`Dockerfile`/`conf/nginx.conf`（zy）、`check.sh`/`conf/crontab`（rxa）。

---

## 2 本节点要做什么

### 11-29～11-30 接口冻结前——读代码，不写代码

`deploy.sh` 依赖 `compose.yml` 的接口，接口没冻结前动手就是猜。这段时间做两件事：

1. 精读 `init.sh` 全文，写 `docs/module-notes/m1.md`。必须指到行号，例如：
   - `init.sh:81` `chmod 777 "$LOG_DIR"` —— 为什么是 777、失败只警告不退出；
   - `init.sh:88-100` —— 模板新增字段时"只警告缺字段不自动写入"的分支；
   - `init.sh:115` —— 只打印密码长度不打印密码。
2. 在**有 docker daemon 的机器**上跑 M1 的 7 项（本机 daemon 未运行时这 7 项会整节 SKIP，SKIP 不等于通过）：

```bash
./tests/run-tests.sh m1; echo "exit=$?"
```

### 12-01——`deploy.sh` 骨架

当天出口门禁只要求"能打印用法"：

```bash
./deploy.sh --help; echo "exit=$?"        # 期望 0，打印 usage
./deploy.sh --bogus; echo "exit=$?"       # 期望 2（参数错）
```

### 12-02～12-03——五步串通

严格按 SPEC §14.1 顺序，不自己发明流程：

```text
1 前置校验：.env 存在 / docker daemon 可连 / WEB_PORT 未被占用
2 docker compose build（tag = IMAGE_TAG）
3 docker compose up -d
4 轮询 healthy：docker inspect --format '{{.State.Health.Status}}'，超时默认 90s
5 ./analyze.sh --log data/logs/access.log --out out  → 打印 http://localhost:${WEB_PORT}/
```

三条硬约束：

- **不重复定义 healthcheck**（v2.1 §3.4）。探针在 `Dockerfile:39-40`，你只负责"等它变 healthy"，不在 deploy 里再写一个 `wget` 探活。
- **不 `down -v`**（D-12）。`down -v` 删 named volume 且删不掉 bind mount 里的日志，既清不干净又会丢数据，不能当回滚手段。
- **失败要留证据**：up 后不 healthy 时 `docker compose down --remove-orphans`（保留卷），把 `docker logs --tail 100` 落到 `data/logs/deploy-fail.log`，exit 1。

### 12-04——集成验收时实测耗时

验收第 12 项要求"从零到可访问 ≤ 10 分钟"，这个数字只能你实测：

```bash
docker compose down            # 注意：不带 -v
time ./deploy.sh
```

---

## 3 交付物

| 交付物 | 形态 | 必备内容 |
|---|---|---|
| `deploy.sh` | 脚本 | 参数与退出码符合 SPEC §7；`cd "$(dirname "$0")"` 在第二行 |
| m1 与 deploy 测试用例 | PR 改 `tests/run-tests.sh` | 每个功能点至少 1 条断言 + 至少 1 条反向路径 |
| 一次完整部署输出 | 贴进节点报告（不是提交文件） | 命令、耗时、`compose ps` 的 healthy 行、最后打印的 URL |
| `docs/module-notes/m1.md` | 文件 | ≤300 字，≥2 处行号引用，≥1 条自己的判断 |

---

## 4 验证命令（报告里贴的就是这些，不许改写）

```bash
# 静态检查
bash -n init.sh deploy.sh && shellcheck -x init.sh deploy.sh

# M1 基线（需 daemon）
./tests/run-tests.sh m1; echo "exit=$?"          # 期望 7/7

# 幂等：第二次不得改写 .env
sha256sum .env > /tmp/before
./init.sh
sha256sum .env > /tmp/after
diff /tmp/before /tmp/after && echo "幂等-OK"    # 期望无差异
./init.sh                                        # 期望输出含"已存在，跳过"

# 部署全流程
./deploy.sh; echo "exit=$?"
docker compose ps
docker inspect --format '{{.State.Health.Status}}' "$(docker compose ps -q web)"

# 反向路径 1：端口被占用
python3 -m http.server 8080 &                    # 占住宿主端口
./deploy.sh; echo "exit=$?"                      # 期望 1，且不动任何容器
docker compose ps                                # 期望与执行前一致

# 反向路径 2：缺少 .env
mv .env /tmp/env.bak && ./deploy.sh; echo "exit=$?"   # 期望 1，提示先跑 init.sh
mv /tmp/env.bak .env
```

---

## 5 完成判定

| 项 | 判定（数字或状态） |
|---|---|
| 静态检查 | `bash -n` 与 `shellcheck -x` 零输出 |
| M1 基线 | 7/7 PASS；若 daemon 不可用，报告写明"SKIP 7"，不许写"通过" |
| 幂等 | 连跑两次 `./init.sh`，`.env` 的 sha256 不变 |
| 部署 | 从 `down` 状态起，`deploy.sh` exit 0，`compose ps` 显示 `(healthy)`，末尾打印 URL |
| 耗时 | 实测值 ≤ 10 分钟，写进报告（含 `time` 输出） |
| 失败路径 | 端口占用 / 缺 `.env` 两种都 exit 1，且**没有**删掉正在跑的容器 |
| 回滚 | 有旧 `IMAGE_TAG` 时能 `up -d` 回去；无旧 tag 时如实报"无法回滚，已停机" |

---

## 6 本轮不做（写死，v2.1 §1.2 / §3.3）

| 不做 | 理由 |
|---|---|
| 给 `analyze.sh` 加 `--since/--until` | 非必做参数，会连带改 README/SPEC/测试四处口径 |
| 给 `deploy.sh` 加 `--no-build`、`--timeout` | SPEC §7 标为 PROPOSED，未裁决前不加 |
| 把 `init.sh` 的 `chmod 777` 改成 `chown 101:101` | D-06 未裁决。真要改，先报告并配一条测试 |
| 建 CI、加 Makefile | 不在本轮范围 |
| 重写 `init.sh` 让结构更"干净" | 基线稳定优先；161 行能跑就不动 |

---

## 7 审核关系

| 谁 | 审什么 |
|---|---|
| 你审 | `container-image`（zy）的 `compose.yml` —— 重点是它的服务名 / 端口 / 健康检查语义与你的 `deploy.sh` 假设是否一致 |
| 审你 | `container-image`（zy）或 `test-docs`（zww） |
| 必须留的意见 | 至少一句真实意见。写"我看过了"不算，写"这条 `docker inspect` 我没跑通，请贴输出"才算 |

---

## 8 答辩必须能回答

1. **`init.sh:81` 为什么是 `chmod 777`，有什么风险，为什么不改？** 要能说出"能跑但有安全代价，D-06 待裁决"，而不是"这样最简单"。
2. **幂等是怎么实现的？** 指到具体分支：`.env` 存在则整体跳过；模板新增字段只警告不写入。
3. **`deploy.sh` 的 90 秒超时从哪来？** 依据是 `HEALTHCHECK` 的 `interval=10s / start-period=5s / retries=3`，要能算：最坏情况约 35 秒起效，90 秒留了余量。
4. **为什么 `deploy.sh` 里不自己写探活？** 探针在镜像里，重复定义会出现两套判定标准，`compose ps` 与 deploy 的结论可能互相矛盾。

---

## 9 每日三行示例

```text
【12-02】yy（脚本开发 A）
昨天：deploy.sh 骨架合入，--help exit 0、未知参数 exit 2（输出见 PR #7）
今天：串通 build→up→轮询 healthy 三步，21:00 前提 PR
阻塞：compose.yml 还没合，`docker compose build` 报 no configuration file；已按 v2.1 §4.3 默认方案（挂整目录+单端口）先写死，等 zy 合入后改回读 .env
```
