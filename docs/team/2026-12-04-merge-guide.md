# 合并指南（2026-12-04）

> **读者**：组长（Rose）。成员只需执行第 1 节和第 8 节。
> **前提**：分支保护已开——`main` 不能直推，必须 PR + 1 名非作者批准；`rc1-integration` 同理。
> **一句话**：先合脚本、后合测试与文档；每次合并后用同一份命令复跑，计数只增不减。

---

## 0 先决条件：把已开的 8 条 PR 关掉，再谈这 6 个分支

`main` 现在**还没有** `check.sh`/`deploy.sh`/`compose.yml`——它们只在 `rc1-integration` 上。12-03 已经开了 8 条 Draft PR 把模块代码送进 `main`，顺序如下（`#15`/`#21` 是 M2 线，其余是 M5+M4+文档线）：

```text
线 A：main ← #15 fix/m2-d01-d03 ← #21 test/m2-d01-d03
线 B：main ← #14 docs/team-reset-1203 ← #17 feat/n1-compose ← #16 feat/m5-check-deploy
              ← #18 test/m5-check-deploy ← #19 docs/n2-m5-dev ← #20 docs/n3-readme
```

**做法**：按 `#15 → #21`，`#14 → #17 → #16 → #18 → #19 → #20` 的顺序逐条变 Ready、审批、**Create a merge commit**、删源分支。删源分支后，以它为 base 的下一条 PR 会被 GitHub 自动改指 `main`；没自动改的用：

```bash
gh pr view <编号> --json baseRefName     # 看当前 base
gh pr edit <编号> --base main            # 手动改指 main
```

这 8 条合完，`main` 才具备与 `rc1-integration` 相同的脚本基础（`./tests/run-tests.sh all` 应为 **82 通过**）。**在这一步完成之前不要合本文第 1 节的 6 个分支**，否则它们会以 `rc1-integration` 为 base，最终多出一条要单独维护的主线。

> 若你决定不折腾这 8 条、直接一条 `[release]` PR 把 `rc1-integration` 合进 `main`：也可以，但下面的 `base` 仍写 `main`，只是第 5.9 节的汇总 PR 省略。两种做法不要混用。

---

## 1 本次待合并的分支（先看清单，再动手）

**base 一律 `main`**（不是 `rc1-integration`）；6 个分支都基于 `rc1-integration` 切出，与 `main` 的差异只有本行「改的文件」那一列。

| # | 分支 | 负责人 | 改的文件 | 依赖 | 合并顺序 |
|---|---|---|---|---|---|
| 1 | `fix/m2-gz-detect` | lsy（scripts-b） | `analyze.sh`、`tests/run-tests.sh`（m2 增 4 条） | 无 | ① |
| 2 | `fix/m5-deploy-log-baseline` | yy（scripts-a） | `deploy.sh` | 无 | ② |
| 3 | `fix/m5-check-disk-target` | rxa（ops-monitor） | `check.sh`、`tests/run-tests.sh`（m5 阈值隔离 1 处） | 与 ①⑤ 同文件不同区 | ③ |
| 4 | `fix/m4-image-size` | zy（container-image） | `Dockerfile`（仅注释） | 无 | ④ |
| 5 | `test/dev-002-empty-section` | zww（test-docs） | `tests/run-tests.sh`（框架门禁） | 与 ① 同文件不同区 | ⑤ |
| 6 | `docs/test-manual-1204` | Rose（lead） | 新增 2 份文档 | 无 | ⑥ |

> 第 ①④ 个分支带的是"代码 + 它自己的回归断言"，属于同一件事，允许一个 PR 里出现（`submission-spec.md` §1 的"一类文件"指业务脚本与文档不混，不含脚本的回归断言）。

**先确认这些分支真的推上去了**（本地有提交 ≠ 远程有）：

```bash
git fetch --all --prune
git log --oneline origin/rc1-integration..origin/fix/m2-gz-detect   # 有输出=已推
git branch -vv | grep -E 'fix/|test/|docs/test-manual'
```

若输出为空或提示 `no upstream`，说明只提交在本地，先按第 3 节推送。

---

## 2 合并前 10 分钟检查（每个分支都过一遍）

| # | 检查 | 命令 | 通过标准 |
|---|---|---|---|
| 1 | 干净 clone 能跑 | `git clone -b <分支> . /tmp/chk && cd /tmp/chk && ./tests/run-tests.sh all; echo $?` | rc=0，计数 ≥82 |
| 2 | 语法与静态检查 | `bash -n ./*.sh && shellcheck -x ./*.sh; echo $?` | 0 告警 |
| 3 | 可执行位 | `git ls-files -s init.sh analyze.sh check.sh deploy.sh` | 四个都是 `100755`（DEV-007） |
| 4 | 只改了自己该改的 | `git diff --stat rc1-integration...origin/<分支>` | 文件列表与第 1 节表一致 |
| 5 | 提交信息规范 | `git log --oneline rc1-integration..origin/<分支>` | `<模块> <动词> <对象>`，无 "update""fix bug" |
| 6 | 断言先红后绿 | 看 PR 描述里的两次读数 | 新断言在旧代码上失败过 |

---

## 3 推送（在能连 GitHub 的机器上执行）

本次准备的分支都已在本地提交，但**推送需要能连通 github.com 的网络**（本机 SSH 22 端口超时，`git fetch` 直接失败，所以远端还没有这些提交）：

```bash
cd <仓库根>
for b in fix/m2-gz-detect fix/m5-deploy-log-baseline fix/m5-check-disk-target \
         fix/m4-image-size test/dev-002-empty-section docs/test-manual-1204; do
  git push -u origin "$b" || echo "推送失败: $b"
done
```

推送后立刻核对：

```bash
git ls-remote --heads origin | grep -E 'gz-detect|log-baseline|disk-target|image-size|dev-002|test-manual'
```

六个分支各一行，缺哪个就补推哪个。

---

## 4 合并顺序与理由

```text
main（第 0 节 8 条 PR 合完后 = rc1-integration 的脚本基础，82 通过）
   ├─① fix/m2-gz-detect            analyze.sh + m2 断言（4 条）→ m2 48
   ├─② fix/m5-deploy-log-baseline  deploy.sh
   ├─③ fix/m5-check-disk-target    check.sh + m5 阈值隔离
   ├─④ fix/m4-image-size           Dockerfile 注释
   ├─⑤ test/dev-002-empty-section  tests 门禁（与①同文件不同区）
   └─⑥ docs/test-manual-1204       仅文档，随时可合
        ↓
   合并后复跑 ./tests/run-tests.sh all → 期望 87 通过 / 0 失败（Windows 上 86 通过 + 1 跳过）
        ↓
   打 rc2 tag（新 main 上），G3 冻结
```

理由三条：

1. **先脚本后测试**：⑤ 的门禁只影响"节名/空节"判定，先合 ① 能让 m2 的 48 项一次跑全，避免"合了门禁但断言没到"的中间态。
2. **①与⑤同文件不同区**：一个改 m2 节中段、一个改文件头与结尾，文本不重叠，Git 能自动合并；若真冲突，见第 6 节。
3. **文档最后合**：手册里引用了"合并后 87 项"的读数，等代码全进了再合，数字不会自相矛盾。

---

## 5 GitHub 上完成合并的具体步骤（每个分支重复一次）

以 ① 为例，仓库 `Rose2476830928/logops`。

**5.1 打开新建 PR 页面**

浏览器访问（把分支名换掉即可）：

```text
https://github.com/Rose2476830928/logops/compare/main...fix/m2-gz-detect
```

也可以在仓库首页点 **Pull requests → New pull request**，然后：

- **base** 选 `main`（第 0 节的 8 条 PR 合完之后）
- **compare** 选 `fix/m2-gz-detect`

**5.2 填标题与描述（四行就够）**

```text
[M2/fix] .GZ 后缀与伪装 .gz 的读取判定

改了什么：setup_reader 改为先读魔数、后缀大小写不敏感；伪装 .gz 明确报错
为什么：.GZ 曾被当纯文本，六类指标全 0 但 rc=0（假结果）
怎么验：./tests/run-tests.sh m2 → 48 通过 / 0 失败（合并前 43）
风险：只动读取方式，不改指标口径与 CSV 结构；回滚=revert 本合并提交
```

**5.3 看 Files changed**

必须满足：改动文件与第 1 节表一致；没有 `.env`、没有真实日志、没有 `out/` 产物；`analyze.sh` 显示 `100755`。

**5.4 指定审批人**

右侧 **Reviewers → 齿轮 → 选一名非作者**（分支保护要求 1 名非作者批准）。作者本人不能批自己。

- 若当时无人可批：让成员在 PR 下留一条 `Reviewed-by: <name>（已按第 2 节六项检查）` 评论，并在 `docs/team/2026-12-03-run-log.md` 记一行"豁免理由 + 时间"。不要关掉分支保护。

**5.5 等检查通过**

页面底部出现绿色 **"All checks have passed"**（本仓库暂无 CI，则以 PR 里的本地读数为准，写清命令与退出码）。有冲突时按钮变灰，见第 6 节。

**5.6 选合并方式：Create a merge commit**

点 **Merge pull request** 旁的下三角，**只选 "Create a merge commit"**：

| 方式 | 用不用 | 原因 |
|---|---|---|
| Create a merge commit | ✅ 用 | 保留每人每条提交，答辩能追"这个模块谁写的" |
| Squash and merge | ❌ 不用 | 多人提交塌成一条，过程分与追溯全丢 |
| Rebase and merge | ❌ 不用 | 改写提交 hash，和其他人本地分支对不上 |

**5.7 确认合并、删除源分支**

点 **Confirm merge** → 出现紫色 "Pull request successfully merged and closed" → 点 **Delete branch**。

**5.8 重复 5.1—5.7**

顺序：①→②→③→④→⑤→⑥。每合完一个，回到 5.1 用下一个分支名。

**5.9 最后：`main` 上复跑并打标（不再需要 rc1 → main 汇总 PR，因为你改走单主线）**

```bash
wsl -e bash -lc 'rm -rf ~/logops-main && git clone -q -b main /mnt/d/桌面/大三上/linux/logops ~/logops-main && cd ~/logops-main && ./init.sh >/dev/null && ./tests/run-tests.sh all; echo rc=$?'
```

期望 **87 通过 / 0 失败 / 0 跳过**、`rc=0`。这段输出要贴回第六条 PR，否则"每条 PR 有非作者批准"只是签字。

若你走的是一条 `[release]` PR 把 `rc1-integration` 合进 `main` 的路线，就在那条 PR 里贴同一段输出，并把 `git switch main && git pull` 之后的 `rc2` 打在新 `main` 上。

**5.10 本地同步**

```bash
git switch main && git pull --ff-only
git branch -d fix/m2-gz-detect fix/m5-deploy-log-baseline fix/m5-check-disk-target \
              fix/m4-image-size test/dev-002-empty-section docs/test-manual-1204
git fetch --prune
```

**5.11 打标（合并验证通过后）**

```bash
git tag -a rc2 -m "rc2: 12-04 修复批次（M2 读取判定 / M5 日志基线 / 巡检磁盘口径 / 镜像体积注释 / 测试门禁）"
git push origin rc2
```

---

## 6 冲突处理（按文件给归属，不按"谁先推"）

| 冲突文件 | 怎么解 | 谁定 |
|---|---|---|
| `tests/run-tests.sh`（①与⑤） | 两边都保留：文件头/结尾用 ⑤ 的门禁，m2 节中段用 ① 的 4 条断言；解完跑 `m2` 与 `m9` 各一次 | zww 定框架，lsy 定 m2 断言 |
| `analyze.sh` | 以 ① 为准（只改了 `setup_reader` 与参数校验） | lsy |
| `deploy.sh` / `check.sh` / `Dockerfile` | 各自唯一改动，出现冲突说明有人越界，先查 `git log -p` 谁改的 | 文件负责人 |
| 文档 | 都保留，日期新者在前 | Rose |

本地预演（推荐，不污染远程）：

```bash
git switch -c integ/verify-1204 main
for b in fix/m2-gz-detect fix/m5-deploy-log-baseline fix/m5-check-disk-target \
         fix/m4-image-size test/dev-002-empty-section; do
  git merge --no-ff "$b" -m "merge: $b" || { echo "冲突: $b"; break; }
done
./tests/run-tests.sh all; echo "exit=$?"
```

预演分支**不推送**，验完 `git branch -D integ/verify-1204` 删掉。

---

## 7 合并后验证（合并完成不等于合对了）

| # | 验证 | 命令 | 期望 |
|---|---|---|---|
| 1 | 全量回归 | `./tests/run-tests.sh all > /tmp/a 2>&1; echo $?` | rc=0，87 通过 / 0 失败（Windows：86 通过 + 1 跳过） |
| 2 | 分节计数 | `grep -E '^===|结果' /tmp/a` | m1 7 / m2 48 / m3 8 / m4 11 / m5 13 |
| 3 | 门禁能红 | `./tests/run-tests.sh m9; echo $?` | 2 |
| 4 | 干净 clone 复跑 | 新目录 clone `main` 后跑第 2 节 5 条命令 | 与上表一致 |
| 5 | 六份测试报告齐全 | `ls docs/team/reports/2026-12-04-test-*.md \| wc -l` | 6 |
| 6 | 交付物 | `ls -l out/report.md out/summary.csv` | 存在且为本次生成时间 |

任何一项不符：先定位是哪个合并提交引入的（`git log --oneline -- <文件>`），再决定修还是 revert。

---

## 8 回滚（只前进，不改写历史）

```bash
git switch main
git revert -m 1 <merge-commit-hash>    # -m 1 表示保留主线的父提交
git push origin main
```

禁止：`git push --force`、`git reset --hard` 后强推、`docker compose down -v`（删卷即删日志证据）。

---

## 9 成员这一侧要做的三件事

```bash
# 1 合并后同步主线（不要在自己的旧分支上继续改）
git switch main && git pull --ff-only

# 2 确认自己的提交还在（被 revert 会消失）
git log --oneline --author="<你的邮箱>" -3

# 3 删掉已合并的本地分支
git branch -d <你的分支>
```

合并完成后 24 小时内，每人把自己报告里的问题状态回填为「已修（提交 hash）」，并把新增断言名写进 `docs/team/dev-issues.md`。
