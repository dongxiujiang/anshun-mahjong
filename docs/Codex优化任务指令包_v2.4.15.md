# 东秀麻将（v2.4.15）安全、性能与 UI 优化 · Codex 任务指令包

> 适用仓库：`C:\Users\xiu\Desktop\anshun-mahjong`
> 适用分支：`remake/v2.4.0`（基线提交 `c05f49f`，v2.4.15 / Build 22）

## 使用说明（连续自动执行协议）

1. **按顺序连续执行**：`S1 → S2 → S3 → S4 → U1 → U2 → U3 → U4 → U5 → U6 → U7 → U8 → FINAL`。
2. **禁止中途停下来询问用户**：每完成一个细小任务并运行完「本步验收」且全部通过后，**直接记录结果并自动进入下一个任务**，不要停下来问「是否继续下一个任务」。仅在以下情况才暂停并向用户汇报：
   - 某步验收失败且修复 2 次后仍无法通过；
   - 缺少必须由用户提供的外部依赖（例如找不到本机 Godot 可执行文件路径、或缺少签名私钥）。
3. **每个任务独立闭环**：先读指定文件 → 最小改动实现 → 运行本步验收命令 → 确认通过且无脚本错误 → 自动推进下一步；每个任务完成后顺手做一个本地 Git 提交（或按任务记录进度）以便回溯。
4. **推荐模型对照**（每个任务下方也已单独标明；若单会话全程连续跑完，直接选 **GPT-6.2 Astra** 覆盖全部任务即可）：

| 阶段 / 任务 | 推荐模型 | 说明 |
| --- | --- | --- |
| `S1`、`S2`、`S3`、`S4` | **GPT-6.2 Astra** | 涉及验签、并发隔离、网络限流与算法缓存 |
| `U1`、`U2`、`U3`、`U4`、`U7`、`U8` | **GPT-6.2 Sol**（或 **GPT-6.1 Sol**） | 常规设置键、主题缩放、皮肤、帧率与结算/关怀模式 |
| `U5`、`U6` | **GPT-6.2 Astra** | 涉及 3D 牌桌输入拾取、HUD 避让与参谋联动 |
| `FINAL` | **GPT-6.2 Astra** | 全量自动化回归与验收汇总 |

---

## 通用前置约束（所有任务必须遵守）

- **工程布局**：客户端工程在 `remake/game`，服务端在 `remake/server`，构建与热更新工具在 `remake/tools`。
- **已确认参数**：
  - 引擎：Godot 4.7.2；渲染器：`gl_compatibility`（桌面与移动端均是）。
  - 设计画布：`1280×720`（`canvas_items` + `expand`）。本文所有像素值均以 **720p** 为基准：最小字号 `24px`、正文 `27px`、标题 `38px`、普通可点按钮高 ≥ `86px`、主操作按钮高 ≥ `114px`、相邻按钮间距 ≥ `16px`。
  - Autoload：仅有 `PatchBoot`，**禁止新增任何 Autoload**（保持 `.pck` 热更新兼容）。
  - 视觉风格：保持现有深翠玉石底、鎏金描边、圆角卡片与圆形局内动作按钮。
- **代码纪律**：
  1. **先读后改，严禁臆测**：动手前先读取任务列出的现有文件，基于真实接口与字段最小改动实现；代码里没有的功能、字段或页面不要自行脑补添加。
  2. **不要防御性编程**：不要堆砌多余的空值兜底、猜测式分支、重复校验或无意义 `try/except`，只在明确的系统边界入口做必要校验。
  3. **规则与协议冻结**：严禁修改麻将规则（`remake/game/src/anshun/`，仅 `S4` 允许不改语义地优化 `Shanten.gd` 缓存键）、联机协议版本（`Protocol.gd`）和旧存档格式；新增设置项只追加新键。
  4. **单步交付格式**：每个任务完成后必须输出：① 改动文件清单；② 验收命令的真实执行结果；③ 若有阻塞或未完成项，如实列出。

---

## 阶段 A：安全与底层加固（S1–S4）

### 任务 S1：恢复热更新清单 RSA 离线验签
- **推荐模型**：GPT-6.2 Astra
- **先读文件**：
  - `remake/game/project.godot`
  - `remake/game/src/app/UpdateManager.gd`
  - `remake/game/src/app/PatchBoot.gd`
  - `remake/server/portal_api.py`
  - `remake/tools/prepare_hot_patch.py`
  - `remake/tools/test_prepare_hot_patch.py`
- **实现要求**：
  1. 在 `remake/game/project.godot` 的 `[updates]` 增加 `manifest_public_key`（RSA 公钥 base64）。
  2. 在 `UpdateManager.gd` 解析 `/v1/updates/manifest` 后校验离线 RSA 签名；导出包（`OS.has_feature("template")`）在签名缺失或验签失败时拒绝应用任何 hotpatch；编辑器/无头测试沿用现有 `allow_insecure_loopback` 机制。
  3. 在 `prepare_hot_patch.py` 支持使用私钥为 manifest 生成签名字段。
  4. 用户自定义 `directory_url` 时，不得覆盖默认官方热更新清单地址（仅显式配置 `update_manifest_url` 时允许覆盖）。
- **本步验收**：
  - 补充验签通过与篡改失败用例。
  - 运行 `python -X utf8 remake/tools/test_prepare_hot_patch.py` 全部通过。
  - 运行 `python -X utf8 remake/server/test_portal_api.py --godot "<godot路径>"` 全部通过，无脚本错误。

---

### 任务 S2：隔离 `online` 与 `solo/lan` 牌谱校验并发及归档配额
- **推荐模型**：GPT-6.2 Astra
- **先读文件**：
  - `remake/server/round_records.py`
  - `remake/server/room_directory.py`
  - `remake/server/test_record_store.py`
- **实现要求**：
  1. 在 `RecordStore` 中将无头校验信号量拆分为 `online` 专用槽与 `solo/lan` 独立槽，确保匿名 `solo/lan` 提交无法占满校验槽导致在线房间提交报 503。
  2. `_prune()` 按 `authority_verified` 区分保留配额，确保匿名 `solo/lan` 牌谱无法把在线权威牌谱挤出数据库。
- **本步验收**：
  - 在 `test_record_store.py` 补充并发隔离与归档不互挤测试。
  - 运行 `python -X utf8 remake/server/test_record_store.py --godot "<godot路径>"` 全部通过。

---

### 任务 S3：APK 下载并发隔离与 `GameClient.client_request` 频率限制
- **推荐模型**：GPT-6.2 Astra
- **先读文件**：
  - `remake/server/room_directory.py`
  - `remake/server/test_room_directory.py`
  - `remake/game/src/network/GameClient.gd`
- **实现要求**：
  1. 在 `room_directory.py` 中为 `/v1/downloads/` 本地流式下载增加独立并发上限（如 `BoundedSemaphore(6)`），超限返回 503，防止占满全服 32 个 HTTP 槽位。
  2. 在 `GameClient.gd` 的 `client_request()` 入口增加每连接滑窗限流（每秒上限 40 次），并在 `_on_peer_disconnected()` 与 `_reset()` 中清理对应记录。
- **本步验收**：
  - 补充下载并发上限与指令限流测试。
  - 运行 `python -X utf8 remake/server/test_room_directory.py --godot "<godot路径>"` 全部通过。
  - 运行 `python -X utf8 remake/game/tools/run_checks.py --godot "<godot路径>" --timeout 300` 全部通过。

---

### 任务 S4：`Shanten.gd` 缓存键整数化优化
- **推荐模型**：GPT-6.2 Astra
- **先读文件**：
  - `remake/game/src/anshun/scoring/Shanten.gd`
- **实现要求**：
  1. 将 `_suit_states()` 改为接收 `counts` 与花色起始偏移 `offset`，用 5 进制整数编码 9 张牌计数（`key = key * 5 + counts[offset + i]`）作为缓存键，移除 `counts.slice()` 和 `str(counts)` 临时分配。
  2. `shanten()` 的总缓存键改为由 3 个花色整数与 `melds.size()` 组合；保持算法结果与原实现完全等价。
- **本步验收**：
  - 运行 `python -X utf8 remake/game/tools/run_checks.py --godot "<godot路径>" --timeout 300`，全部 72 套测试 100% 通过。

---

## 阶段 B：UI 底座与可读性（U1–U3）

### 任务 U1：追加新设置键与 720p 字号巡检脚本
- **推荐模型**：GPT-6.2 Sol（或 GPT-6.1 Sol）
- **先读文件**：
  - `remake/game/src/app/AppSettings.gd`
  - `remake/game/src/app/test_app_settings.gd`
- **实现要求**：
  1. 在 `AppSettings.gd` 的 `DEFAULTS` 与 `_valid()` 追加新键（不改旧键）：
     - `ui_scale`（`int`: `0/1/2`，默认 `0`）
     - `care_mode`（`bool`，默认 `false`）
     - `tile_skin`（`String`: `"classic"/"clear"/"colorblind"`，默认 `"classic"`）
     - `clear_priority`（`bool`，默认 `false`）
     - `fps_cap`（`int`: `30/60/90/120`，默认 `60`）
     - `smart_fps`（`bool`，默认 `true`）
     - `haptics`（`bool`，默认 `true`）
     - `reduce_motion`（`bool`，默认 `false`）
  2. 新增 `remake/game/tools/check_ui_fonts.py`，扫描 `remake/game/src/app/` 与 `remake/game/scenes/` 中小于 `24px` 的 `font_size` 设置并输出文件与行号清单（先返回退出码 0 作为基线）。
- **本步验收**：
  - 在 `test_app_settings.gd` 补充旧存档兼容性及新键校验测试并运行通过。
  - 运行 `python -X utf8 remake/game/tools/check_ui_fonts.py` 正常输出基线清单。

---

### 任务 U2：在 `AppTheme.gd` 落地三档 UI 缩放与 MSDF 字体
- **推荐模型**：GPT-6.2 Sol（或 GPT-6.1 Sol）
- **先读文件**：
  - `remake/game/src/app/AppTheme.gd`
  - `remake/game/src/app/SettingsPanel.gd`
  - `remake/game/src/app/Main.gd`（主题构建与应用部分）
  - `remake/game/src/app/assets/NotoSansSC-Regular.otf.import`
- **实现要求**：
  1. 检查并在需要时开启 `NotoSansSC-Regular.otf` 的 MSDF 导入选项。
  2. 在 `AppTheme.gd` 支持按 `ui_scale`（`0=1.0`、`1=1.25`、`2=1.5`）缩放字号与按钮最小高度，由 `Main.gd` 启动及设置变更时刷新主题；严禁影响 3D 牌桌，严禁新增 Autoload。
  3. 在 `SettingsPanel.gd` 接入「界面大小：标准 / 大 / 特大」三选一分段按钮。
- **本步验收**：
  - 运行 `python -X utf8 remake/game/tools/run_checks.py --godot "<godot路径>" --timeout 300` 全部通过。
  - 在 `1280×720` 与 `2400×1080` 下切换三档缩放，主菜单与设置页无截断、无重叠。

---

### 任务 U3：新增「清晰牌面 / 色弱友好」皮肤（`tile_skin`）
- **推荐模型**：GPT-6.2 Sol（或 GPT-6.1 Sol）
- **先读文件**：
  - `remake/game/src/presentation/TileArt.gd`
  - `remake/game/src/presentation/TableTilePool.gd`
  - `remake/game/src/app/SettingsPanel.gd`
- **实现要求**：
  1. 在 `TileArt.gd` 实现三套皮肤切换：
     - `classic`：保持现有牌面不变；
     - `clear`：提高万/条/筒线条对比度，并在左上角叠加高对比数字 + 花色字角标；
     - `colorblind`：通过不同几何框形/角标 + 文字区分万/条/筒，不依赖红绿对比。
  2. 在 `SettingsPanel.gd` 暴露「牌面样式」切换，切换后立即刷新牌桌贴图，无需重启；不改动牌河行列数与 3D 坐标。
- **本步验收**：
  - 运行 `python -X utf8 remake/game/tools/run_checks.py --godot "<godot路径>" --timeout 300` 全部通过。
  - 对局中切换三种牌面无脚本错误、无贴图闪烁。

---

## 阶段 C：对局防误触与核心交互（U4–U6）

### 任务 U4：离开二次确认强化 + AI 代打常驻横幅
- **推荐模型**：GPT-6.2 Sol（或 GPT-6.1 Sol）
- **先读文件**：
  - `remake/game/src/app/LeaveConfirmOverlay.gd`
  - `remake/game/src/app/Main.gd`（离开确认与 `auto_play` 相关部分）
- **实现要求**：
  1. `LeaveConfirmOverlay.gd` 中「继续游戏」为默认金色主按钮，「确认离开」为次要红底按钮，间距 ≥ `28px`，高度 ≥ `86px`（720p 基准）。
  2. 开启 AI 代打后，牌桌顶部居中常驻横幅「AI 代打中」，带高 ≥ `96px` 的「取消代打」按钮；取消代打后立即隐藏。
- **本步验收**：
  - 运行 `python -X utf8 remake/game/tools/run_checks.py --godot "<godot路径>" --timeout 300` 全部通过。
  - 单机与在线房离开确认与 AI 代打横幅显隐状态正确。

---

### 任务 U5：手牌选中浮显牌名 + 禁打牌点击原因提示
- **推荐模型**：GPT-6.2 Astra
- **先读文件**：
  - `remake/game/src/presentation/TableView.gd`（手牌拾取、选中、上滑逻辑）
  - `remake/game/src/app/Main.gd`（手牌禁打与提示逻辑）
- **实现要求**：
  1. 严禁修改现有「点两次出牌」与「上滑出牌」的判定逻辑。
  2. 第一次点击抬起选中手牌时，在该牌上方浮显清晰牌名（如「九万」，字号 ≥ `27px`，深底浅字带描边）；换选或出牌时即时更新/隐藏。
  3. 当前回合禁打的手牌置灰显示；点击禁打牌时弹出简短一行说明原因，而不是无反应。
- **本步验收**：
  - 运行 `python -X utf8 remake/game/tools/run_checks.py --godot "<godot路径>" --timeout 300` 全部通过。
  - 验证点两次出牌与上滑出牌行为与改动前完全一致，选中牌名和禁打提示准确无遮挡。

---

### 任务 U6：碰/杠/胡/过固定顺序热区 + 参谋两行大字建议条
- **推荐模型**：GPT-6.2 Astra
- **先读文件**：
  - `remake/game/src/app/TableActionButton.gd`
  - `remake/game/src/app/Main.gd`（`ACTION_ORDER`、动作区布局与教打建议条）
  - `remake/game/src/presentation/HudLayout.gd`
- **实现要求**：
  1. 操作按钮采用固定顺序与固定槽位：胡（最大、金色）→ 杠 → 碰 → 过（灰色，固定最右侧且与碰/杠拉大间距，保持一键直达不做二次确认）。
  2. 响应他人出牌时，在按钮组旁显示被响应牌的放大预览，并高亮手牌中可参与碰/杠的牌。
  3. 教打参谋建议条字号提升至 ≥ `27px`（720p 基准），限制最多两行（结论一句 + 理由一句），并给被建议的动作按钮加星标。
- **本步验收**：
  - 运行 `python -X utf8 remake/game/tools/run_checks.py --godot "<godot路径>" --timeout 300` 全部通过。
  - 多按钮组合（碰+杠+过、胡+过）弹出时不遮挡手牌和牌河最新弃牌。

---

## 阶段 D：低端机流畅、结算总览与关怀模式（U7–U8）

### 任务 U7：智能降频、帧率上限与「清晰优先」开关
- **推荐模型**：GPT-6.2 Sol（或 GPT-6.1 Sol）
- **先读文件**：
  - `remake/game/src/presentation/MotionConfig.gd`
  - `remake/game/src/presentation/TableMaterialPalette.gd`
  - `remake/game/src/app/SettingsPanel.gd`
  - `remake/game/src/app/Main.gd`（帧率与画质应用部分）
- **实现要求**：
  1. 复用现有四档画质体系，接入 `fps_cap`（`30/60/90/120`，设置页自动隐藏高于当前屏幕刷新率的档位）与 `smart_fps`：牌桌连续 2 秒无触摸且无活动动画时将 `Engine.max_fps` 降至 `30`，有触摸或动画立即恢复至 `fps_cap`。
  2. 接入 `clear_priority`：开启时关闭降低牌面锐度的柔光/装饰特效，保持牌面清晰过滤。
  3. 在 `SettingsPanel.gd` 增加上述开关并即时生效。
- **本步验收**：
  - 运行 `python -X utf8 remake/game/tools/run_checks.py --godot "<godot路径>" --timeout 300` 全部通过。
  - 验证静止 2 秒后 FPS 降至 30，触摸或动画触发时立刻恢复。

---

### 任务 U8：结算总览卡 + 关怀模式一键预设与触觉反馈
- **推荐模型**：GPT-6.2 Sol（或 GPT-6.1 Sol）
- **先读文件**：
  - `remake/game/src/app/SettlementView.gd`
  - `remake/game/src/app/TableSettlementFlow.gd`
  - `remake/game/src/app/FlipChickenReveal.gd`
  - `remake/game/src/app/SettingsPanel.gd`
  - `remake/game/src/app/AppSettings.gd`
- **实现要求**：
  1. `SettlementView.gd` 默认先展示总览区（大字结果、四家带 `+`/`−` 的大号得失分、翻鸡结果），提供「展开明细 / 收起明细」按钮切换完整明细表；「准备下一局」为最大金色按钮，「离开」放在最远端并走离开确认。
  2. 实现 `care_mode` 一键预设：开启时保存开启前原设置快照并统一启用 `ui_scale=2`、`tile_skin="clear"`、`clear_priority=true`、`haptics=true`、`reduce_motion=true`，延长 `FlipChickenReveal.gd` 的自动停留时间并保留「点击继续」按钮；关闭 `care_mode` 时准确恢复原设置。
  3. 接入 `haptics`（`Input.vibrate_handheld`）：选牌 10ms、出牌 20ms、碰/杠 40ms、胡牌 80ms；`reduce_motion` 开启时关闭闪烁脉冲并缩短弹窗过渡。
- **本步验收**：
  - 运行 `python -X utf8 remake/game/tools/run_checks.py --godot "<godot路径>" --timeout 300` 全部通过。
  - 反复开关 `care_mode` 能完整还原开启前的设置项，结算总览与明细切换无错位。

---

## 阶段 E：总体验收（FINAL）

### 任务 FINAL：全量自动化回归与发布前验收
- **推荐模型**：GPT-6.2 Astra
- **执行命令（逐条运行，不得跳过失败项）**：
  1. `python -X utf8 remake/game/tools/run_checks.py --godot "<godot路径>" --timeout 300`
  2. `python -X utf8 remake/server/test_portal_api.py --godot "<godot路径>"`
  3. `python -X utf8 remake/server/test_room_directory.py --godot "<godot路径>"`
  4. `python -X utf8 remake/server/test_record_store.py --godot "<godot路径>"`
  5. `python -X utf8 remake/tools/test_prepare_hot_patch.py`
  6. `python -X utf8 remake/game/tools/check_ui_fonts.py`
  7. `powershell -ExecutionPolicy Bypass -File "remake\tools\build_android_apk.ps1"`（若本机已配置 JDK 17 与 Android SDK）
- **输出总体验收报告**：
  - 上述 7 条命令的真实通过/失败状态；
  - 剩余小于 `24px` 的控件清单（若有）；
  - 旧存档读取兼容性确认结果；
  - **OPPO A93s 真机人工核对清单**（5 项）：
    1. 静止 2 秒智能降频至 30 FPS，操作/动画瞬间恢复且对局流畅 ≥ 55 FPS；
    2. 三档 UI 缩放（标准/大/特大）在所有页面无截断、无重叠；
    3. 清晰牌面与色弱友好牌面在 30cm 距离下可轻松辨认四家牌河；
    4. 关怀模式开启/关闭能正确应用并还原原设置，震动反馈正常；
    5. 签名热补丁正常生效、篡改清单被拒绝。
