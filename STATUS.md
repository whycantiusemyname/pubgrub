# MoonBit 2026 十二月黑客松项目状态（`pubgrub.mbt`）

> **更新时间**：2026-12-09  
> **子仓库路径**：`D:\ContestWorkspace\moonbit-dec2026`  
> **模块名称**：`whycantiusemyname/pubgrub`  
> **开源协议**：Apache-2.0  
> **当前阶段**：核心 MVP 已全部开发完成并通过多目标全量验证，待用户推送至 GitHub 公开仓库并完成报名/入群。

---

## 一、 最终选题论证

### 1. 生态空白调研（基于 `mooncakes.io` 实测）
在启动前通过 `moon search` 对 `mooncakes.io` 现有生态进行排查：
- 常见热门方向（SQL、Cron、MCP、JSON-RPC、JSONPath、JSON Schema、Mermaid、Rego、Datalog、CDCL SAT、LP/MILP、TLA+、CTL、Petri Net、RRULE、Kalman、Roaring Bitmap、HyperLogLog）均已有成熟包；
- **`pubgrub` 在 `mooncakes.io` 检索结果为 `0 modules found`**，存在明确的真实基础软件空白。

### 2. 为什么选 `pubgrub.mbt`（保底稳过 + 冲刺季度奖）
- **贴合 MoonBit 基因**：PubGrub 是现代包管理器（Python `uv`、Dart `pub`、Poetry、SwiftPM、`pubgrub-rs`）的核心版本求解算法，直接契合赛事「工具库」与「开发者工具」主赛道，且对 MoonBit 自身工具链生态具有高度共鸣。
- **充分展示 MoonBit 语言优势**：使用代数数据类型（ADT）与完备模式匹配表达 `Bound[V]` / `Range[V]` / `Term[V]` / `IncompatCause[P, V]` / `DerivationTree[P, V]`，零外部依赖（纯 `moonbitlang/core`），一套代码原生通过 `wasm`、`wasm-gc`、`js` 三目标测试。
- **可独立数学自验证**：不仅自带独立解验证器 `verify_solution`，还编写了独立暴力回溯求解器（Oracle）对 **200 个随机生成的有环/无环复杂依赖图**（含多区间并集、挖孔排除、Yanked 不可用版本、Highest/Lowest 双策略）做差分测试，全部 200/200 严格一致，杜绝隐藏逻辑缺陷。
- **完全满足官方 6 条验收标准**：
  1. **MoonBit 为主**：100% 纯 MoonBit 实现；
  2. **公开仓库与连续记录**：已按模块划分 9 次清晰、可编译、通过测试的独立本地 commits；
  3. **能够运行**：双语 `README.md` + `moon run cmd/demo` 5 个真实场景演示 + 26 项全量测试（含 200 图差分模糊测试）；
  4. **工作有效**：边界清晰（区间代数 → SemVer 约束编译 → CDCL 求解 → 冲突解释与 Mermaid 可视化）；
  5. **开源合规**：标准 `Apache-2.0` 协议，并在文档中明确注明参考 Natalie Weizenbaum 的 PubGrub 算法规范、洁净室原创实现；
  6. **AI 可解释**：模块化分层清晰，核心算法不变量与架构均可在 README 中直接讲清。

---

## 二、 技术架构与验证结果

### 模块结构
- `ranges/`：泛型区间布尔代数 `Range[V]`（规范化不相交有序区间，支持并/交/补/差/子集/不相交与格式化）
- `semver/`：严格 SemVer 2.0.0 版本解析器与比较器（修正 ASCII 字典序预发布比较）+ Cargo/npm/MoonBit 风格约束编译器（`^`, `~`, `*`, `1.2.*`, `>=`, `<=`, `>`, `<`, `=`, `!=`, `,`, `||`）
- `solver/`：
  - `term.mbt` / `incompatibility.mbt` / `partial_solution.mbt`：PubGrub 逻辑项、不相容子句与决策层级轨迹
  - `provider.mbt`：通用 `Provider[P, V]` 回调接口 + `OfflineProvider[P, V]` 内存注册表（支持 `Highest` 与 `Lowest` MVS 策略）
  - `solver.mbt`：PubGrub CDCL 主循环（单位传播、冲突规避决策、冲突消解与非时序回跳、学习子句）+ 独立 `verify_solution` 验证器
  - `report.mbt`：冲突推导树 `DerivationTree[P, V]`、Weizenbaum 风格自然语言冲突报告、Mermaid 依赖图（`flowchart LR`）与冲突推导图（`flowchart TD`）导出
- `pubgrub.mbt`：根目录高层门面 `SemverRegistry` + `format_lockfile`
- `cmd/demo/main.mbt`：5 场景可运行演示 CLI

### 本机验证结果（工具链：`moon 0.1.20261207` / `moonc v1.0.0-rc2`）
- `moon fmt`：通过（零格式差异）
- `moon info`：已生成全部包的 `.mbti` 公共接口文件
- `moon check --deny-warn`：**0 warnings, 0 errors**
- `moon test --target wasm`：**26 / 26 passed**（含 200 图差分验证）
- `moon test --target wasm-gc`：**26 / 26 passed**
- `moon test --target js`：**26 / 26 passed**
- `moon run cmd/demo`：5 个演示场景全部正常运行并输出锁文件、统计数据、自然语言冲突解释与 Mermaid 图

---

## 三、 需要用户本人操作清单（按顺序执行）

> 以下步骤涉及你的 GitHub 账号、飞书报名表单、微信/企微赛事群与个人收款信息，需由你本人操作完成：

### 第 1 步：创建 GitHub 公开仓库并推送代码
1. 登录 GitHub（账号 `whycantiusemyname`），新建一个 **Public** 公开仓库，推荐命名为 **`pubgrub`**（若改用其他仓库名，请同步更新 `moon.mod` 中的 `repository` 与 `name`）。
   - 注意：**不要**在 GitHub 网页勾选初始化 README / LICENSE / .gitignore（本地仓库已包含完整历史）。
2. 在 PowerShell 中推送本地提交：
   ```powershell
   cd D:\ContestWorkspace\moonbit-dec2026
   git remote add origin https://github.com/whycantiusemyname/pubgrub.git
   git push -u origin main
   ```
3. 推送后可在仓库 Actions 页面确认 `.github/workflows/ci.yml` 自动跑绿。

### 第 2 步：填写飞书十二月赛报名表
- **报名表地址**：https://bxup9uklfcb.feishu.cn/share/base/form/shrcnWUMlgpbwHaXgzV7HmNhNhg
- **赛事官网（备查）**：https://moonbitlang.github.io/Hackathon2026/
- **官方章程（备查）**：https://bxup9uklfcb.feishu.cn/wiki/Dx4Bwd6D1i3GfHkajQCcF7SznEd
- 可直接参考以下文案填写项目信息：
  - **GitHub ID**：`whycantiusemyname`
  - **项目仓库地址**：`https://github.com/whycantiusemyname/pubgrub`
  - **项目名称**：`pubgrub.mbt — Pure-MoonBit PubGrub CDCL Version Solver`
  - **项目简介（可直接粘贴）**：
    > 纯 MoonBit 实现的 PubGrub CDCL 版本依赖求解器（零外部依赖，支持 wasm / wasm-gc / js 多目标）。包含泛型区间布尔代数（`ranges`）、SemVer 2.0 规范解析与约束编译器（`semver`）、PubGrub 单位传播与冲突驱动回跳求解引擎（支持 Highest 与 Lowest 最小版本选择策略及独立解验证器）、人类可读推导树冲突解释报告及 Mermaid 依赖/冲突图导出。配套 5 场景可运行 CLI 演示与基于独立暴力求解器的 200 图随机差分模糊测试。

### 第 3 步：加入官方赛事交流群并修改群昵称（影响奖金发放，必做！）
1. 点击或扫码加入官方赛事群：https://work.weixin.qq.com/gm/5b6b92c8677d0555f3fb6a3f1a081399
   - 若无法入群或有赛事疑问，联系赛事小助手：https://u.wechat.com/EA2rUlkjobqjS4EeOCKuKdY
2. **入群后立刻将群昵称修改为你的 GitHub ID**：`whycantiusemyname`（官方明确提示：未入群或未改昵称将影响奖金发放）。

### 第 4 步：领取 ¥300 MoonBit365 赛事 Token（初审通过次日）
1. 飞书报名通过滚动资格初审后的**第二天**，官方发放价值 **¥300** 的 MoonBit365 Token。
2. 前往领取入口：https://seekmoon.moonbitlang.com/cloud
3. **务必使用飞书报名时填写的同一 GitHub 账号（`whycantiusemyname`）注册登录 MoonBit365**。
4. 发放后，在 MoonBit365 客户端「设置 → 引擎 → API 端点」选择 `MoonBit 365` 即可使用赛事额度（注意：仅限用于本次参赛项目开发、测试与文档）。

### 第 5 步：赛期持续迭代与月底验收（保 ¥500 现金 + 冲刺第二赛季度 ¥12,000 一等奖）
- 十二月赛期间在公开仓库保持真实的持续迭代（提交、Issues、PR 记录），待官方在赛事群发布验收通知后按要求提交验收，验收通过即发放 **¥500 人民币现金** 并自动进入 **第二赛季度（11 月—次年 1 月）优秀项目评选**（季度一等奖 ¥12,000 / 半年度一等奖 ¥24,000 / 年度一等奖 ¥36,000 可叠加）。
- **推荐后续加分迭代方向**（如需继续推进冲刺季度大奖，随时告诉我）：
  1. 新增 `moon.mod` / JSON 注册表解析器，支持直接读取真实项目依赖文件并输出锁文件与升级计划（`upgrade` / `diff`）；
  2. 新增依赖区间合并（Incompatibility Range Coalescing）优化，将同依赖版本自动合并为连续区间，让超大规模仓库（1,000+ 版本）求解速度提升一个数量级并附 `moon bench` 基准测试；
  3. 使用 `moon publish` 将 `whycantiusemyname/pubgrub` 正式发布到 `mooncakes.io`；
  4. 补充 `moon prove` 对 `Range` / `Term` 核心不变量的形式化验证。
