# MoonBit 开源大赛项目申报说明：`moonbit-aiger`（`3070815051/aiger`）

---

## 1. 项目名称

**`moonbit-aiger` — 纯 MoonBit AIGER 1.0 & 1.9 与非门反相图（And-Inverter Graph）全规范编解码、逻辑优化与形式化验证工具库**

- **模块名与版本**：`3070815051/aiger`（版本 `0.2.2`）
- **目标协议/上游参考**：Armin Biere（林茨约翰·开普勒大学 FMV 研究所）提出的硬件模型检测大赛（HWMCC）标准 **AIGER 1.0 & 1.9** 规范及 `fmv/aiger` 工具集（上游采用 MIT 许可证）

---

## 2. 项目简介

`moonbit-aiger` 是一个基于现代 MoonBit 1.0（强制 `moonc >= 1.0.0-rc3`，已于 `moonc v1.0.0-rc3+59b6157b9` 全量 debug 与 `--release` 验证通过，采用 `moon.mod` + `moon.pkg` DSL）实现的 **Clean-Room 纯 MoonBit、零第三方运行时依赖（仅依赖 `moonbitlang/core`）、零 C FFI、全仓非测试 `.mbt` 零 `unwrap()`/`panic()`/`abort()` 崩溃路径** 的 AIGER 1.0 & 1.9 全规范核心库与工具集，原生通过 JavaScript（`js`）、WebAssembly GC（`wasm-gc`）和 Native（`native`）三后端一致验证。

项目完整实现 **ASCII（`.aag`）与 Binary（`.aig`）双格式严苛失败关闭（Fail-Closed）编解码器**（覆盖 `M I L O A` 及 AIGER 1.9 全部扩展段 `B / C / J / F`、锁存器复位值 `0` / `1` / 未初始化 `lhs`、无符号 LEB128 差分编码、拓扑规范化、`i/l/o/b/c/j/f` 符号表与注释段），并在纯 MoonBit 内部提供 **结构哈希构建器（`AigBuilder` / `strash`）、影响锥裁剪（`prune_coi`）、组合电路 Miter 等效性构造、时序电路有界模型检测展开（`unroll_bmc`）、64 位位并行仿真（`simulate_comb_words` / `truth_table` / `simulate_seq` / HWMCC 见证重放）、Tseitin DIMACS CNF 导出与内置 2WL DPLL SAT 求解器、6 门独立审计证书（`AigerAuditCertificate`）、电路结构/语义差异对比（`diff_aigs`）以及零外部依赖的纯 MoonBit 分层 SVG 电路图与离线 HTML5 报告生成器**。

---

## 3. 项目方向与通用性说明

### 3.1 所属方向与通用抽象

本项目属于 **EDA 硬件逻辑综合、形式化验证、位级布尔 DAG 优化与工业交换标准基础库**方向。AIGER（And-Inverter Graph）是全球硬件模型检测竞赛（HWMCC）、逻辑综合引擎（ABC/Yosys）与 SAT/SMT 硬件验证流水线的通用位级中间表示（IR）。本库不绑定单一特定电路或窄众玩具案例，而是向更广泛的 MoonBit / Wasm-GC / JS / Native 开发者提供可复用公共原语（`Aig`、`AigLatch`、`AigAnd`、`AigBuilder`、`DimacsCnf`、`AigerAuditCertificate`），跨场景支撑 **数字 IC/FPGA 形式等价性与时序 BMC 验证、编译器位级/窥孔布尔表达式等价证明、零后端依赖的浏览器 Wasm-GC 电路可视化教学工作台，以及 CI 自动化逻辑回归门禁与下游 SAT 求解器桥接**。

仓库内置 10 个完全原创的 Apache-2.0 硬件基准电路（`circuits.mbt` 及 `examples/` 目录下的 `.aag`/`.aig` 样例，包括 `half_adder`、`full_adder`、`adder4_ripple`、`adder4_cla`、`adder4_buggy`、`adder8_ripple`、`adder8_cla`、`comparator4`、`counter3_bad5`、`traffic_light_19`），并在离线验证脚本 `verification/verify_oracle.py` 中额外引入 20 组随机生成的非拓扑稀疏 `.aag` 与宽位 LEB128 电路进行跨引擎一致性对照。

### 3.2 带日期的生态查重结果（2026-12-28）

于 **2026-12-28** 对 `mooncakes.io` 全量 **4,936 个包**及 GitHub `language:MoonBit` 公开仓库执行概念与同义词联合检索，检索关键词集合为：
`aiger, aig, and-inverter, blif, tseitin, strash, cone-of-influence, hwmcc`。

- **检索结果**：`mooncakes.io` 上与 AIGER / AIG / BLIF 直接对应的包数量为 **0**，GitHub `language:MoonBit` 公开仓库中对应实现数量为 **0**。

### 3.3 相邻生态包对比与上下游衔接场景

MoonBit 社区在硬件前端解析、字级模型、BDD 符号引擎与 CDCL SAT 求解方向已有多款活跃包。`moonbit-aiger` 并非与它们重复，而是作为**位级 AIG 中间表示与 Tseitin CNF 桥梁层**将整个 MoonBit 硬件验证与 SAT 生态贯通起来：

| 相邻 Mooncakes 生态包 | 已有定位与核心能力 | 与 `moonbit-aiger` 的差异 | 具体生态衔接与协作方式 |
| --- | --- | --- | --- |
| `yzfyzf12345678/moonbit-rtl@0.1.5`、`dtzrttp/moonbit-rtl@0.2.5` | Verilog RTL 语法解析与静态检查（AST/Lint 层） | 不包含位级与非门图（AIG）逻辑综合表示、`.aig`/`.aag` 二进制交换或形式化等价性验证 | 作为上游 RTL 前端：RTL 综合降级为位级门网表后可直接通过 `AigBuilder` 构造标准 `.aig` 并运行 `strash`、`prune_coi` 与等效性证明 |
| `shangwuxi/moonbtor@0.3.9` | 字级（Word-Level）BTOR2 状态转移模型 | 面向位向量字级建模；AIGER 是与其互补的 HWMCC 位级（Bit-Blasted）国际标准格式 | 字级模型经位爆破（Bit-Blasting）后可无缝落地为 `3070815051/aiger` 的标准 `.aig`（含 `B/C/J/F` 安全/约束/活锁属性）进行位级 BMC 与仿真验证 |
| `oyjh0381/moonbdd@0.1.0` | ROBDD（有序二叉决策图）符号布尔引擎 | BDD 对乘法器等电路易发生指数级节点爆炸；AIG 在电路规模上保持线性增长并可直接转码为 CNF | 可互为交叉验证：中小规模组合电路可用 `moonbdd` 构建规范 BDD，大规模电路通过 `moonbit-aiger` 保持线性 AIG 规模并交由 SAT 求解 |
| `2227057182/moonbit-sat@0.7.17`、`soehi/quiescent@0.9.2`、`moonbit-community/pomegranate@0.1.0`、`clbbbb/lrat-check@0.2.0` | CDCL SAT 求解器与 DRAT/LRAT 证明检验器 | 输入层为纯合取范式（CNF/DIMACS），不提供电路网表解析、结构哈希、影响锥裁剪或 Miter/BMC 展开 | **直接下游消费者**：`moonbit-aiger` 将硬件等价性 Miter 与时序 BMC 展开经 `to_dimacs_cnf` / `format_dimacs` 导出标准 DIMACS CNF（带精确 `aiger_var -> dimacs_var` 双射映射注释），可直接喂入 `moonbit-sat`、`pomegranate`、`quiescent` 求解并配合 `lrat-check` 验证 UNSAT 证明 |

---

## 4. 预期使用场景（3 个可复现端到端案例）

### 场景 1：数字 IC / FPGA 工程师验证逻辑架构优化的组合等效性与故障定位
- **解决的问题**：将关键路径较长的纹波进位加法器（Ripple-Carry Adder）重构为并行前缀 Kogge-Stone 超前进位加法器（Carry-Lookahead Adder）时，需要严格数学证明两者在所有输入组合下 100% 功能等价，并在引入细微进位缺陷时自动定位反例。
- **可复现命令与实测输出**：
  ```bash
  moon run cmd/main --target js
  node tools/aiger.cjs miter examples/adder4_ripple.aig examples/adder4_cla.aig
  node tools/aiger.cjs miter examples/adder4_ripple.aig examples/adder4_buggy.aig
  ```
  - 4-bit RCA（`28` 个 AND 门，逻辑深度 `10`，`243 B`）vs 4-bit CLA（`46` 个 AND 门，逻辑深度 `8`，`296 B`）：`miter` 返回退出码 `0`，状态 `"EQUIVALENT_SAT_UNSAT"`（裁剪后 Miter 含 `62` AND 门、`72` CNF 变量、`188` 子句，经 2WL DPLL 证明 UNSAT）；8-bit RCA（深度 `18`）vs 8-bit CLA（深度 `10`）同样在单元测试中完成形式化等价证明。
  - 4-bit RCA vs 注入 MSB 进位缺陷的 `adder4_buggy`：`miter` 返回退出码 `3`，状态 `"NOT_EQUIVALENT_SAT"`，自动给出 9 位反例输入 `[true × 9]`（即 `a=15, b=15, cin=1`），并经独立仿真二次复核确认 `outputs_a = [T,T,T,T,T]`（`31`）而 `outputs_b = [T,T,T,T,F]`（`15`）。

### 场景 2：形式化验证工程师执行时序电路 AIGER 1.9 有界模型检测（BMC）与 HWMCC 见证重放
- **解决的问题**：针对带复位态（`0`/`1`/未初始化 `lhs`）、安全坏态（`B`）、环境不变式约束（`C`）、活性（`J`）和公平性（`F`）的时序状态机，自动展开 $k$ 个时钟周期检验坏态是否可达，并在发现漏洞时生成可独立重放的反例轨迹。
- **可复现命令与实测输出**：
  ```bash
  moon run cmd/bmc_demo --target wasm-gc
  node tools/aiger.cjs bmc --steps 6 examples/counter3_bad5.aag
  node tools/aiger.cjs bmc --steps 8 examples/traffic_light_19.aig
  ```
  - 3-bit 使能计数器 `counter3_bad5`：`--steps 5` 返回安全（退出码 `0`）；`--steps 6` 返回退出码 `3`，精确捕获 `failing_step: 5`（`init_latches: [false, false, false]`，连续 5 拍使能到达状态 `5`），自动导出规范 HWMCC `witness_text`（`format_aiger_witness`），经 `simulate_seq` 与 `node tools/aiger.cjs replay` 独立重放验证 `witness_replayed_ok: true` / `valid_witness: true`（并遵循 FMV `aigsim` 规范校验属性标签及解析固定复位锁存器的 `'x'` 占位位）。
  - 全特性 AIGER 1.9 交通灯互斥仲裁器 `traffic_light_19`（含 `ResetOne` / `ResetZero` / `ResetUndef` 三种锁存器及 `B=1, C=1, J=1, F=1`）：在环境约束 `no_sensor_fault` 下 8 拍内互斥安全（退出码 `0`）；若移除约束 `C`，则在 `t = 1` 拍即检出双绿灯冲突反例。

### 场景 3：SAT 求解器生态桥接、CI 自动化门禁审计与离线可视化报告
- **解决的问题**：将外部或上游生成的 `.aag`/`.aig` 网表一键完成格式校验、去重压缩、标准 DIMACS CNF 导出供 `moonbit-sat` / `pomegranate` / `quiescent` 求解，同时产出可归档的 6 门审计证书和零网络依赖的 SVG/HTML 电路图。
- **可复现命令与实测输出**：
  ```bash
  node tools/aiger.cjs cnf --assert output0 --out ha.cnf --exclusive examples/half_adder.aig
  node tools/aiger.cjs audit --samples 64 examples/traffic_light_19.aig
  node tools/aiger.cjs render-svg --out dag.svg examples/traffic_light_19.aig
  node tools/aiger.cjs render-html --out report.html examples/traffic_light_19.aig
  ```
  - `cnf` 导出符合标准 `p cnf <vars> <clauses>` 格式的 Tseitin 编码及输入变量映射注释；
  - `audit` 执行 6 项独立失败关闭检验，输出 `certified: true` 与规范 `.aig` SHA-256 指纹（`12556e5c50294d5b...`）；
  - `render-svg`（`6,544 B`）与 `render-html`（`11,122 B`）完全离线运行，清晰标注输入/锁存器复位徽章/与门层级/输出/坏态/约束/活性 `J`/公平性 `F` 以及带红圈反相气泡的贝塞尔连线。

---

## 5. 拟实现的核心功能与验证边界

### 5.1 规范内核心范围（In-Spec Core Scope，已 100% 实装并验证）

| 模块文件 | 核心公开 API / 工具 | 规范覆盖与实现细节 |
| --- | --- | --- |
| `types.mbt`、`validate.mbt` | `Aig`、`AigLatch`、`AigAnd`、`LatchReset`、`AigerError`、`validate_aig`、`is_canonical_binary`、`canonicalize`、`compute_logic_depth`、`compute_stats` | 完整 AIGER 1.0 & 1.9 数据模型；严格检查字面量范围、偶数 LHS 唯一性、未定义变量、锁存器复位合法性（`0`/`1`/`lhs`）、符号表越界/重复、迭代三色 DFS 组合环路检测、非拓扑稀疏 `.aag` 确定性拓扑重排规范化 |
| `codec_ascii.mbt`、`codec_binary.mbt` | `parse_ascii`、`parse_ascii_bytes`、`encode_ascii`、`encode_ascii_bytes`、`parse_binary`、`encode_binary`、`parse_aiger`、`transcode_aiger` | `.aag` 与 `.aig` 完整双向无损编解码；支持 `M I L O A [B [C [J [F]]]]`（含空 Justice 集合与尾随显式 `0`）、无符号 LEB128 变长差分编解码与严格 `lhs > rhs0 >= rhs1` 校验、UTF-8 / UTF-8 BOM / **UTF-16 LE & BE BOM** / CRLF / LF 编码不变性、非法 UTF-8/UTF-16 代理项与截断/溢出 varint 失败关闭（附 1-based 行号或字节偏移） |
| `builder.mbt`、`circuits.mbt` | `AigBuilder`（`mk_and`/`mk_or`/`mk_xor`/`mk_ite`/`mk_and_many`/`mk_or_many`）、`strash`、`prune_coi`、`build_miter`、`unroll_bmc`、`generate_circuit` | 2-输入结构哈希表 + 常量传播 + 幂等/互补化简 + 死门清扫；$O(N+S)$ 符号映射与影响锥（COI）反向可达裁剪（支持 `include_outputs` 控制）；组合 Miter 与时序 BMC 展开（严格处理 `ResetZero`/`ResetOne`/`ResetUndef` 及累积不变式约束） |
| `simulate.mbt` | `simulate_comb_words`、`simulate_comb_single`、`truth_table`、`init_latches_with_undef`、`simulate_seq`、`parse_aiger_witness`、`format_aiger_witness`、`replay_witness`、`replay_witness_bytes` | 64 位 `UInt64` 位并行组合仿真、$I \le 12$ 穷举真值表、多周期时序仿真（校验固定复位锁存器初值）、官方 HWMCC 见证双向导出/解析与属性标签严苛重放（遵循 FMV `aigsim` `'x'` 复位解析，防止错报属性假阳性） |
| `cnf.mbt` | `to_dimacs_cnf`、`format_dimacs`、`eval_cnf`、`solve_cnf`、`check_combinational_equiv`、`check_bmc` | 双射 Tseitin 3-子句编码（`aiger_var v -> dimacs_var v+1`，`[-1]` 固定常量 FALSE）；纯 MoonBit 2-Watched-Literals（2WL）DPLL SAT 求解器、逐拍 COI 裁剪 BMC 与反例独立仿真/重放复核 |
| `audit.mbt`、`svg.mbt` | `sha256_hex`、`audit_aig`、`diff_aigs`、`render_dag_svg`、`render_html_report` | 纯 MoonBit FIPS 180-4 SHA-256；6 门失败关闭独立审计证书（结构/二进制幂等/ASCII 等价/`strash` 与 COI 全 `O/B/C/J/F` + 双 `ResetUndef` 极性等价/100% 全与门 $O(A)$ Tseitin 紧性）；覆盖全部 AIGER 1.9 观测项与复位模式的结构/语义 `diff`；零外链分层 SVG DAG（含 `J`/`F` 节点）与离线 HTML5 报告 |
| `js/api.mbt`、`tools/aiger.cjs` | 14 个 CJS 导出与 `inspect` / `convert` / `strash` / `coi` / `simulate` / `cnf` / `miter` / `bmc` / `replay` / `audit` / `diff` / `gen` / `render-svg` / `render-html` | 统一 `"schema": "moonbit.aiger.v1"` JSON 信封、`--stdin`/`-`、`--out --exclusive` 原子写盘（临时文件 + `fsync` + 硬链接）、确定性退出码 `0` / `2` / `3` |
| `cmd/*`、`examples/public_consumer/` | `cmd/main`、`cmd/bmc_demo`、`cmd/cnf_export`、`cmd/render_svg`、`examples/public_consumer/` | 4 个可运行 MoonBit 示例程序 + 独立外部消费工程（经 `tools/ci-public-consumer.py` 在 `moon work` 隔离工作区三后端实测） |

### 5.2 已实测验证指标与误差边界（详见 `VALIDATION.md`）

- **三后端 Debug + Release 单元测试与文档测试**：`42 / 42` 全部通过（含 38 项核心/边界/算法/审计/白盒测试 + 4 项 `README.mbt.md` `mbt check` 可执行文档测试），在 `moonc v1.0.0-rc3+59b6157b9` 下的 `js`、`wasm-gc`、`native` 三后端 debug 与 `--release` 模式均启用 `--deny-warn` 零警告通过，且全仓所有非测试 `.mbt` 文件（含核心库、`js/api.mbt`、`cmd/*`、`examples/public_consumer`）保持零 `unwrap()` / `panic()` / `abort()` / 静默吞错（已纳入预言机自动检查）。
- **三后端 Release 实测性能（`tools/bench_perf.py`，`v0.2.0` 5 次中位数墙钟时间，含进程启动）**：
  - `cmd/main`（4-bit RCA vs CLA SAT Miter 证明 + 缺陷反例 + 100% 全门 6 门审计）：`js` `341.23 ms`、`wasm-gc` `127.49 ms`、`native` `61.22 ms`；
  - `cmd/bmc_demo`（3-bit 计数器第 5 拍 BMC 反例与见证重放 + AIGER 1.9 交通灯 8 拍安全验证 + 双极性 `ResetUndef` 审计）：`js` `263.02 ms`、`wasm-gc` `124.10 ms`、`native` `47.94 ms`。
- **独立 6 门 Python 3 对照预言机（`verification/verify_oracle.py`）**：
  - 独立重写的 Python AIGER 1.0/1.9 二进制与 ASCII 编解码器对照 30 个电路（10 个内置基准 + 20 个随机稀疏非拓扑、`B/C/J/F` 全扩展及宽位 LEB128 电路）及 6 组 UTF-8 BOM/CRLF/UTF-16 LE & BE BOM 编码变体：**0 字节差异（0-byte diff）**；
  - 独立门级组合与时序仿真器对照 **2,116 个向量（2,012 组组合真值表 + 104 拍完整时序轨迹，含 `counter3_bad5`、`traffic_light_19` 双 `ResetUndef` 极性及全部随机时序 AIGER 1.9 电路的 `O/B/C/J/F` 与 `next_latches`）**：**0 位误差（0 bit errors）**；
  - 独立 DIMACS CNF 解析与求值器对照 **118 次全电路校验（含常量与 100% 全部内部与门逐位翻转紧性检查）**：**0 子句错误（0 clause errors）**；
  - 独立 Python 验证 `strash`、`prune_coi`、SAT `miter` 反例（`adder4_ripple` vs `adder4_buggy`）以及 `bmc` + HWMCC `witness_text` `replay`（`counter3_bad5`）：**0 偏差**；
  - 4 个 `cmd/*` 示例程序在 `js` / `wasm-gc` / `native` 三后端标准输出：**0 字节差异**。
- **CLI 契约与包归档防篡改门禁**：`tools/ci-consumers.py` **34 / 34** 真实子进程契约通过；`tools/ci-package.py` 验证 `moon package --list` 真实归档（`3070815051-aiger-0.2.2.zip`，经 `.moonignore` 排除 `verification/`、`_build/`、`target/`、`.mooncakes/`，含精确 OSI Apache-2.0 SHA-256 及 `NOTICE` 上游完整 MIT 归属）并成功拦截全部 **10 / 10** 对抗篡改包变体。

### 5.3 规范外非目标边界（Out-of-Spec Non-Goals）

为保持核心库聚焦于完整 AIGER 1.0 & 1.9 标准而不产生定位冲突，以下**规范外扩展与上层应用**明确不在本库范围内：
- 不内置 Verilog / SystemVerilog / VHDL RTL 前端综合器（与现有 `moonbit-rtl` 等生态包分工协作）；
- 不包含非 AIGER 标准文件格式（如 BLIF、PLA、EDIF、BTOR2 解析器，其中 BTOR2 已有 `moonbtor`）；
- 不定位为面向百万子句工业级规模的完整 CDCL / IC3 / PDR / 活性（k-liveness）模型检测器（内置 2WL DPLL 面向中小型组合 Miter 与有界 BMC 自包含验证，超大规模实例应通过本库导出的标准 Tseitin DIMACS CNF 交由专用 CDCL 求解器）；
- 不提供桌面/浏览器交互式电路原理图编辑器 GUI（仅提供确定性纯 MoonBit SVG 与离线 HTML5 静态报告输出）。

---

## 6. 项目原创性说明

- 本项目所有 MoonBit 源代码（`types.mbt`、`validate.mbt`、`codec_ascii.mbt`、`codec_binary.mbt`、`builder.mbt`、`circuits.mbt`、`simulate.mbt`、`cnf.mbt`、`audit.mbt`、`svg.mbt`、`js/api.mbt`）、全部 5 个测试文件、4 个 `cmd/*` 示例、独立 `examples/public_consumer/`、Node.js CLI（`tools/aiger.cjs`）、包完整性与契约测试脚本、独立 Python 3 验证预言机（`verification/verify_oracle.py`）以及 10 个硬件基准电路均为 **Clean-Room 原创纯 MoonBit / 独立实现**。
- 在严格遵循 Armin Biere 公开的 FMV AIGER 1.0 & 1.9 规范（MIT 许可证，未拷贝任何上游 C 源码文件）的基础上，本项目独立设计并实现了 MoonBit 类型安全失败关闭诊断体系、结构哈希构建器、影响锥符号重映射、64 位位并行仿真、内置 2WL DPLL 求解器、6 门独立审计证书及纯 MoonBit 分层 SVG/HTML 可视化引擎。

---

## 7. 依赖与参考项目说明

- **运行时依赖**：**零第三方运行时依赖**（仅使用 MoonBit 官方标准库 `moonbitlang/core`，Apache-2.0 许可），零 C FFI。
- **规范与测试数据三级溯源（详见 `SOURCES.md` 与 `NOTICE`）**：
  1. **Tier 1（原创合成，Apache-2.0）**：`circuits.mbt` 中的 10 个硬件电路及 `examples/` 下的全部 8 个 `.aag`/`.aig` 样例文件均由本库 `AigBuilder` 确定性生成（逐字节对照 `generate_circuit` 8/8 一致），未拷贝任何第三方 HWMCC 基准文件；
  2. **Tier 2（公有领域）**：`audit_svg_test.mbt` 引用的 NIST FIPS 180-4 SHA-256 标准测试向量（依据美国联邦作品公有领域条款 17 U.S.C. § 105）；
  3. **Tier 3（规范事实示例与上游完整 MIT 归属）**：`codec_test.mbt` 引用的 AIGER 1.0 单门 LEB128 规范编码示例（对应 `fmv.jku.at/aiger/FORMAT`）；上游 `arminbiere/aiger/LICENSE` 默认 MIT 许可的完整 6 行共同作者版权（2006–2025）与许可原文已逐字保留于 `NOTICE`，且明确声明不包含上游仅针对 `bliftoaig.c` 的 CUDD 3-Clause BSD 例外代码。
- **离线验证工具隔离声明**：`verification/verify_oracle.py` 为本项目 Clean-Room 原创的 Apache-2.0 纯 Python 3 标准库对照脚本（零第三方包、零外部引擎源码或二进制），已通过 `.moonignore` 从发布归档中严格排除（并由 `tools/verify-package.py` 与 `tools/ci-package.py` 变异门禁强制拦截），未链接、未随 MoonBit 发布包分发。
- **本项目许可证**：采用 **Apache License, Version 2.0**；根目录 `LICENSE` 为逐字节未修改的 OSI 官方原文（11,358 字节，LF 换行已通过 `.gitattributes` 锁定，SHA-256 `cfc7749b96f63bd31c3c42b5c471bf756814053e847c10f3eb003417bc523d30`），在 `tools/verify-package.py` 与 `verification/verify_oracle.py` 中持续校验。

---

## 8. GitHub 仓库、Mooncakes 包与提交记录

- **GitHub 仓库 URL**：`https://github.com/3070815051/moonbit-aiger`（`moon.mod` 命名空间 `3070815051/aiger@0.2.2`，`HEAD` 与 `origin/main` 完全同步）
- **`mooncakes.io` 线上发布状态**：**已正式发布上线**（`HTTP 200`，`latest_version: 0.2.2`）——文档与包主页：`https://mooncakes.io/docs/3070815051/aiger`，外部项目可直接执行 `moon add 3070815051/aiger@0.2.2` 安装使用（包校验和 `0ae1ab5820bda559f1ac6b65057cfc06546d32c1fe11d8e1da16c1fe091b21ce`，`.moonignore` 已严格排除离线 `verification/`、`_build/`、`target/` 与 `.mooncakes/`）。
- **Git 提交记录与 CI 绿灯凭证**：仓库采用分阶段可追溯提交历史（共 **19 次**逻辑清晰的分阶段提交，完整覆盖脚手架与逐字节 OSI 许可、AIGER 1.0/1.9 编解码器与优化验证核心、42 项测试、34 项 CLI 契约、6 门独立预言机、`v0.2.0` UTF-16/HWMCC 见证/全观测项审计加固、`v0.2.1` 上游 `arminbiere/aiger` 逐字 6 作者 MIT 版权补齐与 `.moonignore` 10 组防泄漏门禁，以及 `v0.2.2` `moonc >= 1.0.0-rc3` 底线升级、CI 三后端 `--release` 测试、全仓非测试 `.mbt` 零 `unwrap()` 清零与 README 功能矩阵升级）；GitHub Actions 全量 12 项门禁实测全绿（Run `52773395011`：`https://github.com/3070815051/moonbit-aiger/actions/runs/52773395011`）。
- **GitHub Actions CI（`.github/workflows/ci.yml`）覆盖全部 12 项门禁**：`moonc >= 1.0.0-rc3` 编译器下限检查、`moon fmt --check`、`moon info` `.mbti` 快照比对、`moon check --target all --deny-warn`、JS/Wasm-GC/Native 三后端 debug 全量 42 项测试（含 `README.mbt.md`）、JS/Wasm-GC/Native 三后端 `--release` 全量 42 项测试、三后端 Release 构建、`moon package --list` + 10 组对抗篡改包拦截、34 项 Node.js CLI 契约测试、独立外部消费者三后端一致验证、4 个 `cmd/*` 示例实跑以及 6 门独立 Python 3 预言机验证。
