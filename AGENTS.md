# AGENTS.md — MFL 多人斗地主 · Godot 工程大纲

**仓库根目录**：`D:\software\Godot\doudizhu\ddz-main`
**唯一主工程**：`godot/`
**引擎版本**：Godot 4.5.1（Forward Plus / GL Compatibility）
**最近更新**：2026-12-12（修复选中手牌后“出牌”按钮仍保持禁用的问题，并补充选牌到发送出牌动作的 UI 回归）
**维护要求**：每次修改代码后，同步更新本文件中的游戏大纲、工程状态和测试结论。本文只描述 Godot 主工程；根目录 HTML 版、旧副本和实验目录仅作为历史参考，不属于当前开发目标。

---

## 1. 游戏定位

MFL 是一款面向桌面端的多人数斗地主，在经典三人规则骨架上扩展出多人牌桌。最终目标是让玩家在 Windows 桌面通过局域网或后续的其它网络方案联机，同时支持单人使用 AI 补齐座位进行测试。

当前原则：

- 玩法以“合理、好玩、便于多人桌扩展”为优先，不要求严格保留旧版规则。
- 人数、牌副数、地主数和胜利条件采用模式模板，后续可继续增加 7~11 人等模式。
- 固定页面结构优先在 `.tscn` 中编辑；GDScript 只负责状态绑定、动态数据和动作发送。
- 先保证桌面端信息清楚和操作顺畅，再逐步确定美术方向与响应式方案。
- 当前视觉方向暂定为“深墨绿牌桌 + 暖金强调”的现代东方牌桌，后续可替换为正式主题资源。

## 2. 当前完成度

### 已实现模式

| 模式 ID | 人数 | 牌副 | 地主名额 | 农民手牌 | 每组地主牌 |
|---|---:|---:|---:|---:|---:|
| `classic3` | 3 | 1 | 1 | 17 | 3 |
| `five2` | 5 | 2 | 2 | 20 | 4 |
| `six3` | 6 | 3 | 2 | 26 | 3 |
| `twelve6` | 12 | 6 | 4 | 26 | 3 |

另有 `six2`、`six3test` 等内部/测试模式配置。7~11 人模式尚未实现。

### 已实现功能

- 经典叫分与多地主标记流程。
- 多人数发牌、牌型判断、跨序列炸弹比较、边打边算计分和动态胜利判定。
- AI 机器人、AI 托管、AI 出牌建议和跨局保留托管；托管开关会发送明确的目标状态。
- 创建/加入房间、本机开服、房间码、换座、移出玩家、添加 AI。
- 测试模式配置：农民手牌数、地主胜场名额、农民胜场条件和地主牌可见性。
- 牌局历史、聊天、记牌器、结算展示和当前回合提示。
- 修复 `toggleAutoPlay` / `toggleKeepAutoPlay` 缺少 `enabled` 字段时服务端始终按关闭处理的问题；预览条“取消托管”也会显式发送关闭状态。
- 修复 ENet 叫分无响应：Godot 4.5 的 JSON 数字会解码为 `float`，服务端现在接受 3.0 这类整数数值并继续拒绝 2.5；同时在客户端连接信号回调内主动断线时避免继续访问已销毁的 connection。
- 修复出牌按钮未随选牌状态刷新：现在每次选牌/清空选择都会同步更新按钮可用状态。
- ENet 客户端/服务器联机，默认端口 `27960`。

### 当前 UI 状态

首轮场景化 UI 已完成并可运行：

- `scenes/main.tscn` 是入口场景，直接实例化大厅与牌桌。
- `scenes/lobby.tscn` 是大厅：左侧品牌与说明，右侧昵称、房间、模式、测试/调试和网络配置。
- `scenes/table.tscn` 是牌桌：顶栏、左侧对局概览/记牌器/测试配置、中央玩家席位与出牌区、右侧历史/聊天、底部手牌与操作区。
- 固定布局、尺寸、间距和视觉样式已经迁移到场景和 `ui_theme.gd`；脚本不再从空白节点开始拼整页。
- 目前是桌面首版，尚未经过真实用户截图/交互验收，美术资源、响应式布局和多人数桌型自适应仍未定稿。

## 3. 快速开始

### 运行游戏

1. 使用 Godot 4.5.1 打开 `godot/project.godot`。
2. 按 F5 运行主场景。
3. 大厅中点击“本机开服并加入”即可单机开房。
4. 等待阶段可点击“添加 AI”补齐人数，再点击“开始游戏”。

### 局域网联机

1. 主机点击“本机开服并加入”，默认监听 `27960`。
2. 同一局域网内的其他玩家在大厅填写主机的内网 IP、相同的端口和房间码。
3. 其他玩家点击“创建 / 加入房间”。
4. 如连接失败，先检查 Windows 防火墙是否允许 Godot 或端口入站访问。

## 4. 工程地图

```text
ddz-main/
├─ godot/                          # 唯一主工程
│  ├─ project.godot                # 入口项目配置
│  ├─ scenes/
│  │  ├─ main.tscn                  # 大厅 ↔ 牌桌入口
│  │  ├─ lobby.tscn                 # 场景化大厅布局
│  │  └─ table.tscn                 # 场景化牌桌布局
│  ├─ scripts/
│  │  ├─ core/                      # 纯规则与基础数据
│  │  ├─ room/                      # 房间、状态快照、玩家动作
│  │  ├─ server/                    # 房间调度、AI 回合与托管
│  │  ├─ net/                       # ENet 传输、协议、客户端
│  │  ├─ ai/                        # 启发式、PIMC、价值模型
│  │  └─ ui/                        # 大厅/牌桌绑定、主题、牌面与手牌
│  ├─ data/                         # AI 权重和价值模型
│  └─ tests/                        # 无头规则、UI、网络测试
├─ MFL-html-main/                   # 旧网页版参考，不维护
├─ docs/                            # 旧版规则/AI/实验文档，仅参考
└─ AGENTS.md                        # 本大纲与维护手册
```

### 关键脚本职责

- `scripts/core/modes.gd`：人数、牌副、地主名额和测试模式配置。
- `scripts/core/combo.gd`、`bomb_rules.gd`：牌型与炸弹规则。
- `scripts/core/scoring.gd`、`finish_trick.gd`：计分与出完牌后的接牌规则。
- `scripts/room/room.gd`：房间生命周期、发牌和座位数据。
- `scripts/room/state.gd`：为单个玩家构建脱敏状态快照。
- `scripts/room/actions.gd`：玩家动作校验与状态变更。
- `scripts/server/game_server.gd`：房间管理、机器人回合、托管计时和广播。
- `scripts/net/enet_server.gd`、`game_client.gd`、`protocol.gd`：ENet 联机层。
- `scripts/ui/main.gd`：大厅与牌桌切换、网络客户端与本地服务器生命周期。
- `scripts/ui/lobby.gd`：大厅表单绑定和提交。
- `scripts/ui/table.gd`：牌桌状态刷新、动态控件和动作发送。
- `scripts/ui/ui_theme.gd`：统一颜色、字体、按钮、输入框、面板和标签样式。
- `scripts/ui/card_view.gd`、`hand_view.gd`：绘制牌面与手牌交互。

## 5. 网络架构

- 传输：Godot `ENetConnection` / `ENetPacketPeer`。
- 报文：JSON 字典，编解码见 `scripts/net/protocol.gd`。
- 客户端入口：`scripts/ui/main.gd` 创建 `GameClient`，连接后可加入房间。
- 本机开服：`main.gd` 创建 `EnetServer` 并监听大厅填写的端口。
- 默认端口：`27960`。
- 房间码：服务端生成的短码，允许同一房间的客户端获得各自的脱敏状态快照。
- 服务器权威：牌局状态和动作校验在服务端，客户端只提交动作并渲染返回状态。
- `JSON.parse_string()` 会把 JSON 数字解析为 `float`；凡是网络动作中的座位、分数等整数字段，都必须接受数值上为整数的 `float`，但不能放宽小数。统一通过 `Util.is_int()` 判定。
- 信号发射是可重入的：`GameClient.poll()`、`EnetServer.poll()` 中的回调可能主动断开、销毁或重建连接。处理每个事件后必须重新检查连接/对端是否仍有效，禁止继续解引用旧连接。

未来若加入跨公网联机，应优先在现有多人房间与 ENet 架构上扩展，不要回退到旧版 HTTP/SSE 结构。

## 6. UI 开发约定

- 固定层级、容器、尺寸、间距、静态文案和样式优先放到 `.tscn`。
- 使用 `VBoxContainer`、`HBoxContainer`、`GridContainer`、`MarginContainer`、`ScrollContainer` 等容器组织布局，避免绝对定位一大片控件。
- 场景内脚本必须访问的节点设置 `unique_name_in_owner = true`，脚本使用 `%NodeName` 引用。
- 动态生成内容只用于少量重复项，例如玩家席位、卡牌、动作按钮和历史行。
- 颜色、字体、按钮变体、面板样式和输入框样式集中放在 `ui_theme.gd`，不要在场景里散落大量临时颜色。
- 托管类开关动作必须发送明确的 `enabled` 目标状态，不能依赖服务端根据缺失字段猜测。
- 手牌选择状态变化时，必须同步更新依赖选牌结果的操作按钮；不要只刷新手牌数量提示。
- 后续大改 UI 时保留“大厅 → 牌桌”的场景边界；不要在 `main.gd` 里重新用代码创建整个页面。
- 当前桌面基准分辨率为 1280×800，缩放模式为 `canvas_items` + `expand`。在修改左右栏宽度和手牌区高度后，至少检查 1280×800、1366×768 和 1600×900。

## 7. 测试与验收

所有命令在仓库根目录执行。PowerShell 无头测试模板：

```powershell
$env:APPDATA='D:\software\Godot\doudizhu\ddz-main\.godot-test-run\appdata'
$env:LOCALAPPDATA='D:\software\Godot\doudizhu\ddz-main\.godot-test-run\localappdata'
$env:TEMP='D:\software\Godot\doudizhu\ddz-main\.godot-test-run\temp'
$env:TMP=$env:TEMP
& 'D:\software\Godot\Godot_v4.5.1-stable_win64_console.exe' --headless --path 'D:\software\Godot\doudizhu\ddz-main\godot' --script res://tests/run_ui_tests.gd
```

测试入口：

- `res://tests/run_tests.gd`：核心规则、房间、AI、服务器规则。
- `res://tests/run_ui_tests.gd`：主场景、大厅/牌桌场景绑定、手牌和牌桌状态刷新；包含选牌后启用出牌按钮并发送当前牌、叫分按钮发送 `action=bid, score=3`、托管按钮发送 `enabled=true` 的回归测试。
- `res://tests/run_net_tests.gd`：ENet 加入、广播、动作、错误、踢人、断线和退房流程；另有完整 JSON + ENet 叫分回归，以及 `joined` 回调内主动断开连接的防空引用回归。

当前已知限制：

- Headless 模式无法可靠读取 viewport 截图，视觉检查仍需在 Godot 编辑器中运行或由用户实际测试。
- UI 暂未加入正式响应式断点和美术资源。
- 模式模板已支持 3/5/6/12 人，但多人数桌位的最终布局仍需针对实际屏幕尺寸调整。

## 8. 维护规则（强制）

每次修改代码后必须执行以下收尾：

1. 更新本文件顶部的“最近更新”和对应章节，确保文档与真实代码一致。
2. 改规则时同步检查 `scripts/core/modes.gd`、相关测试和本文第 2 节。
3. 改网络协议或联机行为时同步更新本文第 5 节。
4. 改 UI 时同步更新第 6 节，并记录布局是否经过实际运行验证。
5. 增删脚本或场景时同步更新第 4 节工程地图。
6. 运行与改动范围匹配的测试；至少运行 `run_ui_tests.gd`，涉及规则/网络时再加 `run_tests.gd` / `run_net_tests.gd`。
7. 提交前检查 `git status --short`，不要用 `git add -A` 把根目录旧版 HTML、报表、实验包或对局记录混入提交。
8. 只提交 `godot/`、`AGENTS.md` 及明确需要的仓库级配置，提交信息写清本次改动。

## 9. 后续优先级

1. 用实际运行反馈调整大厅双栏比例、牌桌中央密度、左右侧栏宽度和手牌大小。
2. 为 3/5/6/12 人桌型分别确定席位排布和响应式断点。
3. 在布局稳定后确定美术方向，替换临时颜色和绘制式牌面。
4. 继续完善局域网联机体验：地址提示、端口错误提示、重连和房间管理。
5. 再评估规则扩展、7~11 人模板和跨公网联机方案。
