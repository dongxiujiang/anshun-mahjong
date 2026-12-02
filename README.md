# 东秀麻将 · 安顺捉鸡（v2.4.13）

基于 **Godot 4.7.2** 打造的 **新中式 2.5D 安顺捉鸡麻将**。当前源码为 v2.4.13 / Build 20，包含 Android / Windows 客户端、协议 4 权威无头联机服务端（Python 目录接口与 Godot 无头牌桌进程）和官方门户网站前后端。

---

## 核心特性

- **原汁原味安顺捉鸡规则**：完整保留捉鸡、冲锋鸡/冲锋金鸡、翻鸡、干扣/大干扣、报听与杀报、杠开/抢杠胡/热炮、海底捞月以及真实的碰杠/冲锋鸡牌桌物理摆放区域。
- **单机与在线双模式**。主页可直接开始单机，也可刷新在线牌桌、选空座加入、按房号加入或创建房间。
- **沉浸式 2.5D 牌桌与人性化交互**：
  - **大号手牌与防误触**。牌桌布局将本家手牌放大至 `1.98×`、倾角设为 `60°`，配合点击容差与水平加权拾取。开局骰子视觉放大至 `2.25×`，使用红白高对比点数。
  - **100 个麻将专属昵称库**：玩家建档与资料页支持「挑昵称」5 列滚动选单与随机换名；人机座位从 100 昵称库中不重复抽取，彻底告别牌名昵称。
  - **常驻听牌提示 & 抬牌计数**：`听牌中 / 报听中` 常驻在底左玩家名片正上方，摸牌/出牌不消失、换听实时更新；抬起手牌仅在牌顶轻提示场上已出张数并高亮同牌；名片旁清晰展示 `[庄]`、`[听]` 印章。
  - **翻鸡时刻与结算明细**。胡牌且有翻出牌时展示「翻鸡时刻」，2 秒后自动进入结算，也可点击「查看结算」。结算显示具体牌型及分值，双方报听后放炮的明细分别显示 `报听胡+24` 和 `杀报+20`，冲锋鸡横置。
  - **双路语音对讲与实时遥测**。Android 在线房优先使用腾讯 GME 实时语音，支持回退至 ENet PCM。名片显示麦克风及发言状态，右上角显示 `FPS`，在线房另显示服务器往返延迟。
- **四档画质与启动预热**。可选「流畅」「精致」「柔光·流畅」「柔光·精致」。启动页预加载常用资源、预热牌桌并预建 108 张可复用的麻将显示节点。
- **官方门户网站 + 后端接口**：访问 `https://mj.dongxiu.fun/` 即可浏览实时在线房间、网页一键创建联机房、下载带 SHA-256 校验与计数统计的最新 APK，并可在页面内联调后端 REST 接口。

---

## 目录结构

```text
Mahjong-Godot/
├── remake/
│   ├── game/                  # Godot 4.7.2 游戏客户端与权威无头牌桌工程
│   │   ├── assets/            # 牌面纹理、15套角色立绘/语音包、音频与牌桌布局配置
│   │   ├── scenes/            # 主场景 Main.tscn
│   │   ├── src/
│   │   │   ├── anshun/        # 权威安顺捉鸡规则与计分引擎（严禁偏离规则）
│   │   │   ├── domain/        # 麻将牌墙、回合状态机、座位、100 昵称库与协议定义
│   │   │   ├── ai/            # 智能出牌 AI 与教打参谋
│   │   │   ├── app/           # 客户端界面、听牌辅助、遥测、结算与生涯战绩
│   │   │   │   ├── TableSettlementFlow.gd   # 胡牌反馈、翻鸡、结算与下一局
│   │   │   │   └── OnlineSessionFlow.gd     # 在线房间查询、建房、选座加入与重连
│   │   │   ├── audio/         # 音效及在线房间的 GME / ENet PCM 语音
│   │   │   ├── network/       # 在线房间目录、ENet 客户端与无头房间服务
│   │   │   ├── presentation/  # 2.5D 牌桌渲染、布局、手牌排序与动画
│   │   │   │   ├── TableTilePool.gd         # 预建、取用、更新及回收麻将显示节点
│   │   │   │   ├── TableMaterialPalette.gd  # 桌面、灯光、主题、牌背与画质材质
│   │   │   │   └── MotionConfig.gd          # 四档画质及界面、动作效果参数
│   │   │   ├── runtime/       # 权威对局、掷骰与牌谱提交
│   │   │   └── session/       # 房间、比赛、回合计时与牌谱
│   │   └── tests/             # 72 套自动化规则/不变量/渲染/UI/网络验证脚本
│   ├── server/                # Python 3 目录、牌谱校验与官网门户后端
│   │   ├── room_directory.py  # HTTP 主服务（协议 4 房间目录 + 门户接口 + 静态前端）
│   │   ├── portal_api.py      # 版本清单、APK 下载计数与静态资源安全分发
│   │   ├── round_records.py   # SQLite 权威牌谱归档与无头规则重演校验
│   │   └── gme_auth.py        # 在线语音鉴权签名
│   ├── web/                   # 新中式官方门户前端（零外部 CDN 依赖）
│   └── tools/
│       └── build_android_apk.ps1  # Windows 一键导出并校验 Android APK 脚本
├── docker/                    # 容器启动脚本与 Caddy 反向代理配置
├── docs/                      # 精简核心技术与发布文档
├── Dockerfile                 # 一体化在线服务镜像（Python + Godot Headless + Web）
├── compose.yaml               # 本地源码构建编排
├── compose.prod.yaml          # 生产预构建镜像编排
└── deploy.sh                  # 一键部署脚本
```

---

## 快速上手

### 1. 运行客户端全量自动化测试（72 套）

```powershell
# 使用本机 Godot 4.7.2 的实际路径
python -X utf8 remake/game/tools/run_checks.py --godot "C:\path\to\Godot_v4.7.2-stable_win64.exe" --timeout 300
```

### 2. 导出 Android APK

```powershell
powershell -ExecutionPolicy Bypass -File "remake\tools\build_android_apk.ps1"
```

默认使用 `Android Internal QA` 预设（`arm64-v8a` 与 `x86_64`），输出到 `build/dongxiu-remake-25d.apk`。脚本查找 JDK 17 和 Android SDK，检查包内资源、包名/版本号/`Release` 引擎，并在找到 `apksigner` 时验签。正式发布提供三套预设：`Android Release (arm64-v8a + x86_64)` 通用包、`Android Release (arm64-v8a)` 安卓真机精简版与 `Android Release (x86_64)` 模拟器精简版，官网支持单架构分流下载。本分支的 Android 验收状态见 [发布与测试记录](docs/发布与测试记录.md)。

### 3. 运行服务端 + 官方门户（本地或 Docker）

```bash
# 本地启动（同时提供协议 4 联机目录、牌谱校验与官网前端）
python3 remake/server/room_directory.py \
  --godot /path/to/godot \
  --project remake/game \
  --runtime build/room-server \
  --web-dir remake/web \
  --downloads-dir build/downloads \
  --public-host 127.0.0.1 \
  --bind 127.0.0.1 \
  --port 8080

# 服务端测试（门户接口 + 在线房间目录 + 权威牌谱重演）
python3 remake/server/test_portal_api.py --godot /path/to/godot
python3 remake/server/test_room_directory.py --godot /path/to/godot
python3 remake/server/test_record_store.py --godot /path/to/godot

# Docker 一键部署
sh deploy.sh mj.dongxiu.fun
```

---

## 文档导航

- 安顺捉鸡、报听、番型与碰杠摆放 [规则玩法与计分](docs/规则玩法与计分.md)
- v2.4.13 界面流程、画质与模块职责 [客户端架构与 UI](docs/客户端架构与UI.md)
- 协议 4 接口、门户 REST API 与部署架构 [服务端与官网前后端](docs/服务端与官网前后端.md)
- 版本变更、工程加固及验收状态 [发布与测试记录](docs/发布与测试记录.md)
