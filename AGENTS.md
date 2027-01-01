# AGENTS.md — MFL 多人斗地主 · Godot 工程大纲

**仓库根目录**：`D:\software\Godot\doudizhu\ddz-main`（当前工作副本）
**唯一主工程**：`godot/`
**引擎版本**：Godot 4.8（GL Compatibility）

## 公用 UI 约定

**控件强调色** 专指当前美术包的 `table_ui.accent` 与 `table_ui.accent_opacity` 合成的背景色。通过 `ArtManifest.palette_color(pack, "accent")` 读取。普通控件底色对应 `table_ui.surface` 与 `table_ui.surface_opacity`。开关选项统一使用 `Button` 的 `toggle_mode` 和 `TableToggleButton`。选中及选中悬停时以控件强调色填充，文字按底色选取对比色。切换主题时跟随主题刷新。用户名等文字专用的 `UiTheme.table_accent_color()` 会强制不透明，控件背景应保留美术包透明度。

## 当前版本 v0.4.0-alpha

- 欢乐豆和魅力名称与数值使用强调底色的对比文字，桃花和冬日主题均显示为白色。大厅与牌桌统一顶栏最低高度，页面切换时资源条平滑移动和缩放。 核心、UI、ENet 均通过。包内 PCK 的 1366×768 图形验收覆盖两套主题、进出房、快速切换、侧栏和设置弹窗。三端发布包通过 SHA-256 校验。

- 进房不再重复显示房号提示。可在「设置 → 操作设置」中开启实验性座位布局，默认关闭，即时应用于本机的牌桌与观战视角。
- 牌室启动时对保存的服务器端点尝试恢复账号会话，登出清理本机账号状态并请求服务端注销。账号切换时用服务器返回的 salt 通过现有登录证明流程验证密码。

- 出牌区共用底板显示出牌者、牌面、牌型与倒计时。行动席位使用主题粗色带和实底状态标记。取消底部重复手牌摘要，提示和错误改为手牌上方短时消息。默认只显示本局 AI 托管，开启后显示跨局托管。

- 设置页正文右侧留出 16px 滚动条间距。牌桌文字从实际底板取黑白对比色，阵营强调色不足时用加粗区分。3～12 人桌沿用顶部横排和两侧席位，调整间距和留白。展开侧栏后仍以剩余空间为中心。移除叠在主题桌布上的固定装饰边框。

- 大厅固定标题和导航，牌谱独立弹窗，牌室独立内容页，服务器参数和本机开服收在展开区。设置按项对齐，页签内各自滚动，音量滑块和滚动条复用主题样式。牌桌用行动席位边框和中央倒计时标明轮次，结算摘要可打开计分明细。 核心、UI、ENet 均通过。Linux 发布包通过图形点击启动，并用包内 PCK 验证长牌谱、音量拖动、计分榜，以及 1280×800、1366×768、1600×900 的 3 人与 12 人桌。三端产物通过 SHA-256 校验。
- 牌桌、结算、计分榜及礼物浮层的数值标签从绝对值 100 万起用科学计数法。席位和计分榜可悬停看完整十进制积分，导出沿用完整十进制格式。

- 设置的「操作设置 → 我的头像」提供自动、普通头像与魔女动效三种模式。所有真人可切换并保存本机偏好，同桌实时同步选择。普通头像优先显示账号图片，每个魔女席位独立播放头像动作。核心、UI、ENet 回归通过。使用最终 AppImage 内的 PCK 在 1366×768 图形窗口验收非房主设置、两位魔女同桌及恢复账号头像。三端产物通过 SHA-256 校验。

- 登录牌室后可上传或清除账号头像。客户端把 PNG、JPEG 或 WebP 居中裁剪为 48×48，服务端校验定长像素数据并持久化到当前账号。加入同一服务器的牌桌或进入观战时读取该资料。
- 房内顶栏显示在线观战人数。实时观战界面在被观看的席位旁显示观众头像和昵称，每个席位最多展示两位，其余以「+人数」折叠，悬停可查看完整名单。申请获批、切换视角、离开及断线后同步名单。
- 核心、UI、ENet 三套无头回归通过。新增覆盖头像上传校验、清除、持久化、席位与观众头像下发、待审批隔离和观战切换/退出同步。
- Linux AppImage 图形启动通过。使用最终 AppImage 内的 PCK 在 1366×768 图形窗口点击连接牌室和上传按钮，验证头像保存及预览，并验证观战人数、席位旁的视角标签和超量折叠。最终 PCK 的 12 人桌在 1280×800、1366×768、1600×900 下模拟 20 位观众，标签与席位及中央牌区均无重叠。Linux、Windows、Android 产物均通过 SHA-256 校验。

最近修复（2026-12-30）

- 大厅和牌桌顶栏均显示局外资源条，展示欢乐豆与魅力（大厅位于设置按钮左侧，牌桌使用紧凑样式）；默认欢乐豆 10000、魅力 1000，数字使用千位分隔。资源按账号独立保存到 `user://mfl_out_of_match_resources*.cfg`：旧版 v1 存档中的零魅力迁移为 1000，v2 明确保存的 0 保留。送礼只扣发送者魅力，积分与欢乐豆按 1:1 双向兑换，调整接口与展示组件独立模块化。
- 实时观战栏移到手牌上方的原操作按钮区，不再覆盖中央出牌区；观众仍可切换席位视角和退出观战，牌谱回放继续隐藏该栏。
- 观战权限重构为 `open` / `host_only` / `disabled` 三策略；纯 AI 对局自动批准，房主可批准或拒绝申请，申请 2 分钟过期，拒绝后冷却 5 分钟。等待阶段非房主可“离座观战”；待审批和未知角色只收到轻量公开快照，已批准的观众只读。新增实时观战底栏与视角切换，并与牌谱回放区分。
- 新增背景音乐音量设置，默认 20%，支持 0～100% 实时生效与持久化。左右侧栏改为覆盖式抽屉，展开只内收席位和公共区，不改变牌桌或桌布尺寸；同时修复真实鼠标按下时因右侧席位重排导致无法踢人的问题。
- 大厅和计分榜通过同一入口打开牌谱。控制条关闭和顶栏退出都返回原界面，联网期间保留最新房间快照。回放状态由 `table_match_state.gd` 按步生成，兼容仅记录 cardText 的旧牌谱。新牌谱在地主取牌完成后保存起手快照。
- 大厅连接反馈自动滚动到可见范围，首次加入超时后可重试。本机服务器在加载主场景时预加载。纯 AI 观众只读，房外观众可切换视角，退出清理观众和申请。纯 AI 观战对局结束后保留自动重开资格，5 秒后继续下一局。
- 打包脚本适配中文工作区路径和 Android Universal 文件名。核心、界面、ENet 回归通过。Linux 发布包点击验证覆盖大厅、牌谱回放和本机开服。两份实际牌谱逐步检查三个席位共 414 个状态。

本轮 AI 验证（2026-12-29）：在 9810001～9811000 共 1000 副、双方交换阵营的 2000 局中，角色化协同跟牌规则为 1006/2000，原 V4 对照为 1000/2000。地主均为 552 局，提升全部来自农民多赢 6 局。该规则已并入 V4 默认策略。核心、UI、ENet 回归均通过。

牌谱与观战功能（2026-12-29）：服务端房间默认保留 2000 局结束牌谱，牌谱带稳定 `archiveId`，收藏牌谱不参与普通上限裁剪。客户端按房间持久化牌谱，保留数量可在设置中选择，默认 50 局，收藏牌谱会继续保留。计分榜逐局增加收藏/取消收藏入口，服务端支持 `favoriteArchive` 与 `unfavoriteArchive` 动作。大厅“观战对局”入口由房外申请触发，按房间的 `open` / `host_only` / `disabled` 策略处理：纯 AI 对局自动批准，`host_only` 由房主审批，`disabled` 拒绝；待审批申请 2 分钟过期，拒绝后同一申请者 5 分钟内不能再次申请。房内主机开启纯 AI 对局后，原房间玩家自动进入只读观战席。观众不能聊天、选牌、执行牌局动作、送礼或换头像，但可切换实时观战视角并退出观战。牌谱/观战专项断言与核心回归需在允许绑定本机端口和本地文件访问的环境运行。

大厅“实验性对局 AI”默认关闭，展开后 V3 和 V4 fix-1 默认均选中，可分别切换。版本选择只决定本机房主可用的补位按钮。服务端通过 `Agent.make_advanced_policy` 分派，V4 fix-1 已并入六人局的角色化协同跟牌规则：中间农民仅在队友有接力可能且地主接牌风险低时消耗弱牌，末位农民面对低单或低对优先使用高牌拦截。六人三副牌残局搜索门槛为地主 10 张、农民 8 张。

每台专用服务器对应一个固定牌室。`scripts/server/mfl-house-admin.py` 以 `serverHouseId` 定位，兼容缺少引用的历史快照。按序号选中账号或邀请码，确认后以稳定 ID 在最新快照上执行。删除账号同时移除成员和会话，原创建者的牌室归属转为 `server-admin`，保留对局历史。

验收通过核心、UI、ENet 三套测试与管理工具隔离数据测试。Linux AppImage 实机检查了展开、版本选择和六人房补位。免费鸡蛋已验证牌室信息和两种策略各补齐五个空位并退出。三端产物通过 SHA-256 校验。

**历史更新**（2026-12-24）项目版本标记为 `0.2.0-alpha`。专用服务器新增账号挑战响应登录、牌室服务持久化、事件哈希审计、可选志愿计算任务和账本扩展字段。默认服务器本地计算，`--compute=assisted` 仅启用志愿节点辅助，`--data=...` 指定服务端 JSON 存储。牌室基础层已接入大厅“牌室”面板，可在游戏内创建/登录本地牌室、分别填写牌室名称和账号昵称、读取牌室、查看成员、生成或接受一次性邀请、导入/导出牌室文件，并切换牌室房间模式。房间状态携带 `roomScope` 和 `houseId`，服务器拒绝同一房间混用不同作用域。牌室支持动态成员、账号密码派生验证、设备身份、独立/匿名/牌室三种作用域、多人对局待确认记录和本地原子持久化。牌室没有固定成员上限，数量限制由创建者配置。设置弹窗新增“关于”页，显示项目 GitHub 链接并支持检查 Release 列表，正式版不存在时兼容最新预发布版。更新包下载后按 `SHA256SUMS.txt` 或 GitHub 资产自带的 SHA-256 digest 校验并暂存，提示关闭程序后手动替换并重启，避免覆盖正在运行的 EXE 或 AppImage。发布脚本会自动生成 Windows ZIP、Linux AppImage 和 SHA-256 清单。设置页签文字固定使用黑色，选中页签使用常规控件色填充和细强调色边框，不再使用难以辨认的深色填充。按点数合并的手牌支持逐张增减、Shift 整组操作，以及左/右键拖动时每个牌组每次手势只处理一次。名字强调色读取当前主题的 table_ui.accent，友方或敌方可切换。出牌区把名字和“出牌”拆开，当前行动只高亮头像区并填满左侧，不改变整张席位卡边框。 Android 导出预设已加入 `Android arm64`，更新检查在 Android 上仅打开 Release 页面，Windows/Linux 继续下载并校验后暂存更新包。牌室客户端流程现在严格按“先连接服务器并显示服务器牌室名称，再登录或注册账号”的顺序执行。服务器端账号登录支持用账号名称查询挑战，注册时要求二次确认密码和服务器发行的邀请码，客户端不能创建云端牌室或发行邀请码，连接成功后的牌室名称始终以服务器返回值为准。


服务器端牌室模型为一台服务器对应一个固定牌室，默认名称为“默认牌室”，客户端不能创建云端牌室；服务器已有名称由服务端数据返回。牌室登录资料会保存服务器端点、账号和密码派生记录，打开牌室面板时自动恢复端点并尝试登录；牌室成功连接后同步大厅网络地址。
本轮牌室流程修复后，客户端先连接服务器并显示服务器返回的牌室名称，再显示账号登录控件；注册账号才显示二次密码和服务器发行的邀请码。账号登录挑战可以按账号名称查询，客户端不发行邀请码。freeegg 测试服务的数据文件已恢复为 deploy 可读并固定为 0600 权限，实际 ENet info 返回“免费鸡蛋”。核心、UI、ENet 测试均在隔离可写数据目录下通过。
本次安全维护：ENet 加入/重连改为使用服务端签发的会话令牌，公共状态不包含令牌；同一 `playerId` 的无令牌冒用会被拒绝。服务器限制房间总数，并清理无活跃连接且超过 30 分钟的空房。
**维护要求**：每次修改代码后，同步更新本文件中的游戏大纲、工程状态和测试结论。本文只描述 Godot 主工程。

**工作区清理**（2026-12-28）：游戏运行入口为 `启动Godot联机.cmd` → `scripts/start-godot.ps1`，唯一主工程为 `godot/`。不再使用的历史运行源码、旧入口和旧版对局复盘工具（`replays/`）已移除；研究资料与原始配置表不属于当前游戏或 CI 的依赖。研究资料中的旧命令仅作历史记录。当前地图与实际工作区一致，本次未改游戏逻辑。

**导入缓存自恢复**（2026-12-28）：`project.godot` 的主场景改为 `scenes/boot.tscn`，由 `scripts/bootstrap.gd` 在源码启动时核对资源的 `.import` 记录、导入产物与 `.md5` 校验信息。发现缺失、空文件或与源资源不一致时，清理失效产物及编辑器文件扫描缓存，使用当前 Godot 可执行文件执行 `--headless --path <godot 目录> --import`，验证缓存恢复后才加载 `scenes/main.tscn`。导入子进程异常时显示明确错误并退出，不把缺少资源的界面当作正常启动；导出模板不执行编辑器导入。`启动Godot联机.cmd`、编辑器 F5 与直接运行源码共用此入口。按用户要求本次未运行自动测试，待用户实际启动验证。

---

## 1. 游戏定位

MFL 是一款面向桌面端的多人数斗地主，在经典三人规则骨架上扩展出多人牌桌。最终目标是让玩家在 Windows 桌面通过局域网或后续的其它网络方案联机，同时支持单人使用 AI 补齐座位进行测试。

当前原则：

- 玩法以“合理、好玩、便于多人桌扩展”为优先，不要求严格照搬既有规则。
- 人数、牌副数、地主数和胜利条件采用模式模板，当前公开模板已连续覆盖 3～12 人。
- 固定页面结构优先在 `.tscn` 中编辑；GDScript 只负责状态绑定、动态数据和动作发送。
- 先保证桌面端信息清楚和操作顺畅，再逐步确定美术方向与响应式方案。
- 当前视觉方向为“暖粉白牌桌 + 柔和玫瑰强调”的轻量现代东方牌桌，按钮和浮层尽量贴合粉色背景、不遮挡桌布；界面默认使用清晰的系统无衬线字体，原版书法字体仍可在设置的美术资产页中选用。

## 2. 当前完成度

### 已实现模式

| 模式 ID | 人数 | 牌副 | 地主名额 | 农民手牌 | 每组地主牌 |
|---|---:|---:|---:|---:|---:|
| `classic3` | 3 | 1 | 1 | 17 | 3 |
| `four2` | 4 | 2 | 2 | 25 | 4 |
| `five2` | 5 | 2 | 2 | 20 | 4 |
| `six3` | 6 | 3 | 2 | 26 | 3 |
| `seven3` | 7 | 3 | 3 | 22 | 3 / 3 / 2 |
| `eight3` | 8 | 3 | 3 | 18 | 6 |
| `nine4` | 9 | 4 | 3 | 22 | 6 |
| `ten4` | 10 | 4 | 4 | 20 | 4 |
| `eleven5` | 11 | 5 | 4 | 23 | 5 / 4 / 4 / 4 |
| `twelve6` | 12 | 6 | 4 | 26 | 3 |

公开模式通过 `Modes.PUBLIC_MODE_IDS` 严格按 3～12 人连续排列；7 人和 11 人使用不等长地主牌组，其余模式可复用统一模板。`six2`、`six3test` 等内部模式仅保留给测试，不进入大厅和启动参数。

### 已实现功能

- 经典叫分与多地主标记流程。
- 多人数发牌、牌型判断、跨序列炸弹比较、边打边算计分和动态胜利判定。炸弹与带牌规则：纯 4 张及以上同点数牌只能作为星炸，不能拆成三张、四带零或把同点余牌当带牌；带牌必须包含异点牌，四张及以上星炸带牌固定带二单或二对（如 `3333+5+6`、`33333+6` 可作四带二单），不支持四带一。同形态的带单/带对牌先比较主牌张数，主牌张数多者更大；张数相同再比较主牌点数，因此五带二可压四带二。计分时 n 星炸将本局总分和倍率 ×n，n 王炸将本局总分和倍率 ×(2×n)，后续结构分仍会在当前总分上累加。
- 对局中可右键其他玩家或 AI，选择臭鸡蛋、烂番茄、鲜花、白银、黄金或钻石。服务器校验并转移积分后，全房可见礼物沿弧线飞到对应席位。鸡蛋溅出蛋黄，番茄溅出果汁和籽，鲜花绽放，金银元宝弹起散出硬币，钻石闪光并散出碎晶。沿用原有价格和积分规则。
- 房主可选经典、战术或在大厅启用的 V3、V4 补齐空位。经典AI 保留原出牌策略与权重。战术AI 结合下家阵营、公开余牌及接完概率拦截或让牌，并规划短手、推演三人和六人残局。空位卡片、托管、提示和超时保持原策略。
- 参考 [PerfectDou](https://proceedings.neurips.cc/paper_files/paper/2022/file/e26f31de8b13ec569bf507e6ae2cd952-Paper-Conference.pdf) 的剩余手数和阵营协作、[DeltaDou](https://www.ijcai.org/Proceedings/2019/0176.pdf) 的未知手牌推断与前瞻、[DouZero+](https://arxiv.org/abs/2204.02558) 的对手建模。以项目原有候选、评分和采样推演实现，未下载模型或复现论文训练。
- AI 昵称加入时随机分配，同一房间内不重复。旧客户端发出的手动改名请求会被服务端拒绝。真人可在设置或自己的头像信息中切换魔女与普通头像，自动重连保留当前显示方式。
- 多人局有人出完但尚未分胜负时，其他人可以接最后一手。全过后，出完者之后第一位仍有手牌的人先出。战术AI 优先自己接完。六人双地主、农民须走两家时，首个农民走完，紧接的地主一般过牌等领出。若先手会交给另一名农民，地主优先用普通牌抢回，临近输牌才考虑交炸或拆炸。农民会让有利的先手留在己方，也可接已走队友的牌阻止地主先出。胜利门槛按本局名额判断。
- AI 机器人、AI 托管、出牌提示和跨局保留托管；提示按正常斗地主语义判断当前手牌能否压过桌面牌，能压时自动选出一组合法牌，要不起时清空选牌并显示“提示：要不起”，不会被 AI 的战略性过牌影响。连续点击“提示”会在服务端排好序的全部合法候选间循环，文案显示“提示 1/N”并提示可继续切换。三张领出时优先带最小的附件，按附件点数从小到大轮换；同一点数可成对时优先三带对，否则提示三带一，只有没有可带牌时才提示三不带。领出时优先完整牌组和自然结构，拆三张、拆炸弹会被显著惩罚。托管开关会发送明确的目标状态。机器人每手动作默认间隔 1.5 秒，且一次 tick 不会连续推进多手，便于玩家看清出牌。
- 服务端权威 30 秒出牌限时：真人进入出牌回合后开始计时；跟牌超时自动“不要”，首家超时自动打出一手合法牌，并复用提示候选的同套排序，避免超时自动拆掉完整三张或炸弹。聊天、广播、提示、托管预览和重连都不会重置当前回合倒计时；只有实际行动座位变化才重新获得完整 30 秒。AI 机器人仍按 1.5 秒节奏行动，不占用真人超时窗口。
- 加倍/明牌询问：发完地主牌后进入 `postLandlordDecision` 阶段并限时 5 秒。真人可独立选择使用加倍卡（本局总分与倍率各 ×2）和明牌（本局总分与倍率各 ×2），两项可叠加为 ×4；AI 不主动使用加倍卡。超时或阶段结束时未选择玩家默认不加倍、不明牌，已选择结果保留。重复请求或非本阶段请求会被服务端拒绝；明牌不会改变当前行动座位或回合计时。明牌者席位显示“明 / 已明牌”，其他玩家把鼠标移到其席位可悬停查看当前剩余手牌；若该玩家是地主，橙色地主边框优先保留。
- 地主选牌限时：标记模式的 `landlordCardSelection` 阶段限时 20 秒；超时后系统按 `pending_group_picks()` 与地主名额，把未领取地主牌组随机补齐并继续进入加倍/明牌询问，不丢牌、不重复分配。
- 创建/加入房间、本机开服、房间码、换座、移出玩家、添加 AI。等待或结束后，普通真人可移动到空位，也可与任意已入座玩家（含 AI）交换座位；机器人不能自主换位。房主可踢出其他真人或 AI，不能踢自己；被踢真人加入该房间禁入名单，不能重新加入。换座和踢人操作位于圆桌席位卡片上，普通玩家看到“去此座 / 换位”，房主额外看到“踢出”，自己的席位不显示操作按钮。已入座席位左侧显示方形默认头像，头像下方显示当前积分；右键头像可查看个人信息和送礼。联机准备：非房主玩家在等待/结束阶段显示“准备/取消准备”，房主看到“开始游戏/开始下一局”并必须等待所有非房主真人准备后才能开始；加入房间、等待阶段重连、每局结束返回等待阶段都会自动准备，新局发牌会清空非房主真人准备状态；机器人和房主视为始终就绪，取消准备会清理自动重开任务。
- 大厅已移除测试模式入口。内部测试房间配置：农民手牌数、地主胜场名额、农民胜场条件和地主牌可见性；配置入口位于设置弹窗“系统设置”页。
- 牌谱归档由 `Room` 管理服务器上限与收藏，`RoundArchive` 生成稳定 ID，`ReplayArchiveStore` 负责客户端每房间 50 局本地缓存。`RoomSessionController` 与 ENet 会话支持只读纯 AI 观众，房间广播沿用现有状态增量链路。
- 手牌滑过选牌与居中：出牌阶段按住鼠标左键横向滑过手牌，可连续选中或取消经过的牌，快速拖动会补全中间牌；不可选牌阶段自动禁用。按点数合并时，左键拖动逐组增加一张，右键拖动逐组减少一张，按住 Shift 的左右键拖动分别整组全选或清空，同一组在一条手势中只处理一次。单张手牌和多张手牌都按整体宽度水平居中，悬停上浮不改变水平位置。
- 背景花絮：牌桌背景上方偶尔随机生成淡粉或白色花絮，形状在长条花絮、黑桃、红桃、梅花、方片五类中随机选择；每类的长度、宽度、弯曲、分叉/轮廓参数、颜色、寿命、漂移、摆幅和旋转规则均独立随机，缓缓飘落并在下落一定高度后逐渐淡出消失。
- 聊天记录保留至退出房间：不再按 10 秒时间过期，跨牌局保留（清空聊天仅由用户主动操作），单房间最多保留最近 500 条；聊天面板使用 `ScrollContainer` 全量渲染并自动滚动到最新一条。
- 牌局历史、聊天、记牌器、结算展示和当前回合提示；左侧记牌器栏与右侧信息栏默认收起为窄把手，展开时作为覆盖式抽屉浮在牌桌之上、不挤压牌桌，左右抽屉互斥并可用遮罩或 Escape 收起，中央牌桌优先占用横向空间。动态重复内容由独立 UI 视图模块构建，`table.gd` 保留状态接线与动作转发；历史记录、聊天和记牌器已拆为独立 `.tscn` 子场景实例，由各自组件脚本封装输入、事件流和折叠状态。展开后左侧按钮显示 `<`、右侧按钮显示 `>`，收起时分别显示 `>`、`<`；记牌器在展开的左侧栏内使用 `▾` / `▸` 独立折叠。地主底牌默认只显示顶部高对比度的“地主牌 ▸”紧凑入口，点击后在出牌区右侧展开独立的 `BottomCardsPanel` 浮层（窄到放不下时才避让到出牌区下方），不占用 `FeltPanel` 或出牌区空间，再次点击即可收起。记牌器按点数只显示外部余牌。每副普通点数 4 张、大小王各 1 张，分别扣除本家当前手牌与全桌累计已出牌。自己出牌两项抵消，别人出牌按张扣减，地主领取的底牌同步扣除，重连直接依据快照恢复。出牌阶段在公共牌区顶部显示独立倒计时面板：主提示为“轮到你了”或“等待某某”，右侧大字写明“剩余 N 秒”，下方进度条同步缩短，最后 10 秒整体变红，到点显示“超时处理中”和“剩余 0 秒”。
- 修复 `toggleAutoPlay` / `toggleKeepAutoPlay` 缺少 `enabled` 字段时服务端始终按关闭处理的问题；预览条“取消托管”也会显式发送关闭状态。
- 重写炸弹计分倍率：`n` 星炸 ×`n`，`n` 王炸 ×`2n`（例如 4 星炸 ×4、2 王炸 ×4、3 王炸 ×6），倍率与总分同步累计。
- 修复带二牌型跨主牌张数无法比较的问题：同形态（同为带单或同为带对）且附件组数相同时，先比较主牌张数，五带二可压四带二，主牌张数相同再比较点数；带单与带对仍不能互压。`Combo.can_beat()` 是房间校验、AI 与提示共用的唯一比较入口。
- 修复 ENet 叫分无响应：服务端兼容 `3.0` 这类整值浮点数并继续拒绝 `2.5`；同时在客户端连接信号回调内主动断线时避免继续访问已销毁的 connection。
- 修复出牌按钮未随选牌状态刷新：现在每次选牌/清空选择都会同步更新按钮可用状态。
- 出牌语音提示：牌桌监听权威快照中的最新动作，按动作与牌型自动播报本地男声语音。单张只读点数本身（例如单张 2 播报“2”、单张 K 播报“K”、小王播报“小王”、大王播报“大王”），普通对子动态播报具体点数（如“对三”“对K”）；顺子、连对、三带一/三带二、四带二单/二对使用对应固定语音；所有飞机（不带、带单、带对）统一播报“飞机”；“不要”播报“不要”；n 星炸依次播报“n 个主牌点数 + 炸弹！”，例如四张 3 播报“四个三，炸弹！”；n 王炸直接播报“n王炸”，例如两大王一小王播报“三王炸”。语音片段由纯模型 `scripts/ui/play_voice_model.gd` 映射，`scripts/ui/components/play_voice.gd` 只负责缓存、顺序播放与去重；Room 通过 `record_last_action()` 统一写入 `lastActionSeq` 与 `lastAction`，`commit_play()` / `commit_pass()` / `use_double_card()` / `declare_open_hand()` 以及 `landlord_phase_actions.gd` 的叫分入口共同复用，State 随快照下发，区分真实动作与新局/结算清空；首次收到快照不补播，同一动作签名不重播，离开房间重置会话。叫分（不叫/1分/2分/3分）、加倍、明牌分别播报“不叫”“1分”“2分”“3分”“加倍”“明牌”。当前默认资源与远端 `45f9c11` 的 `audio/voice/` WAV 一致，共 401 个文件，含 390 个编号变体和 11 个兼容文件。主题内提供的同名语音优先播放，缺失时回落到默认语音。
- 音源优化：在保留原男声、动作映射和播放组件的基础上，处理 15 段单张、不要、飞机、4 段叫分、加倍、明牌共 23 段 WAV。裁短首尾静音，保留语音边缘和短淡入淡出，按有效片段均方根音量调增益并限制峰值，时长约 0.23～0.68 秒，PCM 数据减少 414624 字节。
- 顶栏“设置”按钮进入设置，弹窗顶部只读显示当前网络延迟；下方分开调节“叫分和出牌语音”（默认 80%）和“落牌和礼物音效”（默认 55%）。两项均为 0～100%，0% 静音。实时应用，自动保存在 `user://mfl_audio_settings.cfg`。旧配置首次加载时，音效音量取旧语音值与 55% 的较小值，保留静音和低音量偏好。设置页签使用独立留白样式，内容和滚动条不贴边。关于页显示 GitHub 项目链接和当前版本，检查最新 Release 时下载当前平台资产与 `SHA256SUMS.txt`，验证通过后暂存到 `user://mfl_updates/`，不在进程运行期间覆盖自身文件。
- 大厅与牌桌共用系统、操作和美术资产页。常用设置提供壁纸、BGM、常规及强调控件的颜色与不透明度、字体来源和 90%～120% 界面缩放。“更多”可配置单张、花色或通用牌面、玩家及 AI 头像、主题字体、语音和音效目录，以及主题名称和版本。“全局设置”可编辑当前主题的 JSON 清单、导入完整 ZIP 或恢复默认主题。主题选择及显示偏好保存到 `user://mfl_art_pack.cfg`。
- `art/packs/default/manifest.json` 登记默认壁纸、大小王牌面、头像、字体、语音和音效。用户主题 ZIP 须将 `manifest.json` 放在根目录，声明唯一 `id` 和显示用的 `name`。资源由包内相对路径声明，字段包括 `background`、`card_back`、`card_faces`、`avatars.farmer/bot`、`fonts.latin/cjk`、`audio.voice_dir/effects_dir/music`。牌面可按卡牌 ID、`rank+suit`、花色或 `default` 依次匹配。选择“跟随主题”时采用包内字体。已安装的包保存在 `user://mfl_art_packs/`。导入支持 PNG、JPEG、WebP、TTF、OTF、WAV、OGG、MP3，最多 512 个条目，ZIP 文件和解压出的资源各限 128 MiB。
- ENet 客户端/服务器联机，默认端口 `27960`；服务器按会话缓存状态序号和上次快照，只广播变化的顶层字段，客户端发现序号断档会自动请求全量 `resync`。连接中断后按 1.2/2.5/4 秒重试，每次 6 秒超时，并以同一身份回到原房间和座位。`ping/pong` 走不可靠通道，状态与动作走可靠通道。

### 当前 UI 状态

场景化 UI 已完成并可运行：

- `scenes/main.tscn` 是入口场景，直接实例化大厅与牌桌。
- `scenes/lobby.tscn` 是大厅：左侧品牌与说明，右侧昵称、房间、模式、测试/调试和网络配置。
- `scenes/table.tscn` 是牌桌：全屏 `TextureRect` 使用 `art/background/background.png` 粉色云朵圆角桌布（保持比例铺满），其上方、界面下方叠加鼠标穿透的 `BackgroundPetals` 随机花絮层；顶栏按内容定宽并居中，保留房间+局号、可点击模式入口（点击打开规则）、阶段徽标、一行关键状态、设置和退出，正常状态不再显示网络延迟；左右侧栏开局默认折叠为 34px 宽的把手，展开后以覆盖式抽屉浮在牌桌之上、不挤压牌桌并显示轻量 `RailScrim`，左右抽屉互斥，可用遮罩或 Escape 收起。左栏只含记牌器；右栏 `InfoTabs` 为历史记录/聊天/计分榜三页，计分榜内置“导出本局记录”按钮且仅在本局结束后启用。底部手牌区自上而下是居中操作按钮（房主在等待/结束时为“开始游戏/开始下一局”，非房主为“准备/取消准备”）、水平居中的手牌、最底部 `HandHint`/托管预览信息栏与按需显示的 `TipLabel`。中央牌桌按人数分配顶部和两翼席位，本家固定在可用区域下方中央，其他席位随视角旋转。每个已入座席位卡片左侧显示模块化方形线描默认头像，右侧显示昵称、地主/农民、AI/离线、剩余牌数、积分和状态，地主席位和当前行动席位使用强调底色，地主保留徽章，当前行动席位显示对应状态文字。右键头像打开紧凑个人信息浮层和横向滚动送礼栏。出牌区以主题实色状态栏承载出牌玩家和倒计时，公共牌使用透明底区，长牌型通过缩小牌面和负间距控制宽度。本局结算独立为 `TableArea/SettlementOverlay`，通过 `CenterContainer + ElevatedPanel` 在牌桌内紧凑居中显示，标题栏关闭按钮使用高对比深玫瑰文字，面板出现 10 秒后自动关闭，手动关闭或自动关闭后同一局不会重复弹出，多人数分数按网格换行，不使用全屏遮罩。右键头像打开的个人信息浮层可用左键点击面板外或 Escape 关闭，内部按钮和滚动送礼栏保持正常点击。
- `scenes/components/table/history_panel.tscn`、`chat_panel.tscn`、`counter_panel.tscn`，第二阶段的 `top_bar_panel.tscn`、`table_board.tscn`、`left_rail_panel.tscn`、`right_rail_panel.tscn`、`hand_panel.tscn`，以及第三阶段的 `modal_layer.tscn`、`rules_modal.tscn`、`scoreboard_modal.tscn`、`export_dialog.tscn`、`gift_popup.tscn`、`play_voice.tscn`、`settings_modal.tscn`、`spectator_bar.tscn`、`spectator_policy_controls.tscn` 都是牌桌的独立组件子场景，已在 `table.tscn` 中以实例组合。`table.gd` 只持有组合根节点 `%TopBar`、`%TableBoard`、`%RailScrim`、`%LeftRail`、`%RightRail`、`%HandPanel`、`%ModalLayer`、`%GiftPopup`、`%ExportDialog`、`%PlayVoice`（以及组件 getter），不穿透访问其内部子节点；顶栏、侧栏、牌桌和手牌区分别通过事件信号向父场景提交意图，历史/聊天/记牌器状态封装在各自组件内。
- 固定布局、尺寸、间距和视觉样式已经迁移到场景和 `ui_theme.gd`；脚本不再从空白节点开始拼整页。牌桌的动态区域进一步按职责拆分：`round_table_layout.gd` 负责纯几何计算，`seat_panel_factory.gd` 负责席位卡片，`avatar_view.gd` 负责可替换的默认头像绘制，`table_actions_view.gd`、`table_counter_view.gd`、`table_status_view.gd`、`table_countdown_view.gd`、`table_center_view.gd`、`table_rail_view.gd`、`table_chat_view.gd`、`table_combo_choice_view.gd`、`table_test_config_view.gd` 和 `table_history_view.gd` 分别负责对应组合视图；`scripts/ui/components/history_panel.gd`、`chat_panel.gd`、`counter_panel.gd` 是独立子场景根脚本，分别封装历史游标与导出事件、聊天输入信号和记牌器折叠。 第三阶段进一步加入 `rules_modal_model.gd`、`scoreboard_model.gd`、`table_export_model.gd` 和 `table_number_format.gd`，规则分组、计分汇总、导出文本与分数格式化均不再留在 `table.gd`；`modal_layer.gd` 统一管理遮罩、标题、滚动正文、ESC/遮罩关闭，规则和计分榜内容分别由 `rules_modal.gd`、`scoreboard_modal.gd` 渲染，`export_dialog.gd` 封装原生文件保存窗口；`play_voice_model.gd` 把出牌状态映射为有序语音片段与去重签名，`components/play_voice.gd` 只负责缓存本地 WAV、顺序播放与状态同步；`components/settings_modal.gd` 负责系统/操作双页签设置内容、延迟只读显示、音量滑块（含背景音乐）、自动提示与测试配置事件，`audio_settings_store.gd` 负责 BGM/语音/音效设置持久化与分贝换算。
- 弹窗绘制层高于手牌与牌桌特效，打开时停止滑过选牌并把焦点移到弹窗。游戏默认以最大化窗口启动并允许自由缩放；固定场景根节点使用全屏锚点，配合 `canvas_items + expand` 跟随实际可用窗口尺寸，而不是固定显示在 1280×800 的中央区域。
- 牌桌已接入规则说明、计分榜、本局导出、自动提示、滑过选牌、背景花絮、炸弹动画与发牌动画；其中规则说明、计分榜与导出已由第三阶段子场景及纯模型承载，沿用场景节点与模块化组合根，不回退为单体式重建。
- 目前是桌面首版；圆桌席位数量、本家下方定位、席位积分和两种折叠逻辑均已由 UI 回归覆盖，但仍待真实画面与不同分辨率验收。大小王已接入 `art/king.png` 与 `art/small king.png` 并按普通牌相同尺寸显示；其他美术资源尚未完成。3～12 人牌局逻辑与无头测试已覆盖，实际画面仍待按分辨率验收。

## 3. 快速开始

### 运行游戏

1. 使用 Godot 4.5.1 打开 `godot/project.godot`。
2. 按 F5 运行启动场景 `scenes/boot.tscn`；它会按需恢复导入缓存，再加载 `scenes/main.tscn`。
3. 大厅中点击“本机开服并加入”即可单机开房。
4. 等待阶段在底部选择经典、战术或已启用的实验性 AI 补齐人数。非房主点击“准备”，房主在所有非房主准备后点击“开始游戏”。进入对局后右键其他席位可送礼，左侧 `>` 展开记牌器。

### 局域网联机

1. 主机点击“本机开服并加入”，默认监听 `27960`。
2. 同一局域网内的其他玩家在大厅填写主机的内网 IP、相同的端口和房间码。
3. 其他玩家点击“创建 / 加入房间”。

也可以直接双击根目录的 `启动Godot联机.cmd`：默认回车选择“3. 打开联机登录界面”（进入 `main.tscn` 大厅，不会自动跳到牌桌）；选“1. 本机开服并直接进入牌桌”或“2. 加入朋友已开的房间”才由启动参数自动联机。脚本会自动定位 `Godot_v4.x-stable_win64.exe`（即使配置的是 Godot 安装文件夹），并打印可直接发给朋友的房间码和地址。

- 同一 Wi-Fi/局域网通常使用脚本列出的第一条 WLAN 或以太网地址。
- 不在同一局域网时可双方加入同一个 Radmin VPN 等虚拟局域网，再使用脚本中带“Radmin VPN / 虚拟局域网工具”标签的地址。
- VMware、WSL、Hyper-V 等虚拟网卡地址仅作备用，朋友通常无法直接连接。
- 如防火墙自动放行失败且朋友连不上，请以管理员身份运行脚本或放行对应 UDP 端口。

## 4. 工程地图

```text
ddz-main/
├─ godot/                          # 唯一主工程
│  ├─ project.godot                # 入口项目配置
│  ├─ scenes/
│  │  ├─ main.tscn                  # 大厅 ↔ 牌桌入口
│  │  ├─ lobby.tscn                 # 场景化大厅布局（含设置左侧局外资源条）
│  │  ├─ table.tscn                 # 场景化牌桌布局（组合式组件实例）
│  │  ├─ components/table/           # 顶栏/圆桌牌区/左右侧栏/手牌区/历史/聊天/记牌器/弹窗/出牌语音独立子场景
│  │  └─ components/lobby_resource_bar.tscn # 大厅与牌桌共用的局外资源条（欢乐豆/魅力）
│  ├─ scripts/
│  │  ├─ core/                      # 纯规则与基础数据
│  │  ├─ game/                      # 局内纯编排模块（发牌、地主选组、先手决策等）
│  │  ├─ room/                      # 房间、状态快照、玩家动作
│  │  ├─ server/                    # 房间调度、AI 回合与托管
│  │  ├─ net/                       # ENet 传输、协议、客户端
│  │  ├─ house/                     # 牌室账号、身份和头像像素数据
│  │  ├─ ai/                        # 经典 AI、高级战术与领出规划、PIMC、价值模型
│  │  └─ ui/                        # 场景绑定、组合视图、默认头像模块、主题、牌面、手牌与局外资源配置
│  │     ├─ ui_motion.gd           # 短透明度过渡
│  │     ├─ out_of_match_resource_store.gd # 欢乐豆/魅力本地持久化、旧存档迁移与安全增减
│  │     └─ components/lobby_resource_bar.gd # 大厅与牌桌共用资源条展示组件
│  ├─ art/                          # 粉色云朵背景、字体与牌面图片资源
│  ├─ data/                         # AI 权重和价值模型
│  ├─ audio/effects/                # 7 段自行合成的落牌及礼物 WAV 和 Godot .import 资源
│  ├─ audio/voice/                  # 叫分/加倍/明牌/出牌提示音 401 个 WAV 与 Godot .import 资源
│  └─ tests/                        # 无头规则、UI、网络测试与固定种子 fixtures
├─ scripts/start-godot.ps1          # Godot 一键开服/加入/专用服务器启动脚本
├─ 启动Godot联机.cmd               # Windows 双击联机入口
├─ .github/workflows/godot-tests.yml # Godot 导入与三套 headless 测试 CI
├─ docs/                            # 规则、概率与 AI 研究资料及引擎许可；现行入口以本文为准
├─ scripts/package-godot.ps1        # Windows 打包、可选 WSL Linux 构建
├─ scripts/package-godot.sh         # Linux 打包与 Windows 归档
├─ scripts/package-release.sh       # Release 归档与 SHA-256 清单
├─ scripts/server/mfl-house-admin.py # 专用服务器管理 CLI 源码
└─ AGENTS.md                        # 本大纲与维护手册
```

### 关键脚本职责

- `scripts/core/modes.gd`：人数、牌副、地主名额和测试模式配置。`scripts/core/launch_args.gd`：解析 `--host`、`--join`、`--server`、`--port`、`--room`、`--name`、`--mode`、`--account`、`--test`、`--debug`、`--compute` 和 `--data`，生成大厅自动加入或专用服务器配置；不访问场景和网络。
- `scripts/core/combo.gd`、`bomb_rules.gd`：牌型与炸弹规则。
- `scripts/core/scoring.gd`、`finish_trick.gd`：计分与出完牌后的接牌规则。
- `scripts/game/round_setup.gd`：纯发牌与初始牌局构造器；按模式生成手牌、地主牌组、标记分布、地主席位和开局阶段提示，不写 Room、不写历史、不调度 AI。
- `scripts/game/landlord_group_planner.gd`：纯地主选组规划器；四个先手公开接口保留为兼容代理，实际转发到 `first_player_planner.gd`。
- `scripts/game/first_player_planner.gd`：纯先手决策模块；只读取地主座位、手牌特征和 AI 状态，输出直接开局或手动选择决策，不修改 Room、不写历史、不触发随机数。
- `scripts/game/turn_flow_planner.gd`：纯出牌轮转规划器；负责过滤未出完座位、计算下一位、生成出牌后的剩余手牌快照、处理不要后的牌权重置，并输出终手保留、出完名次与阵营胜利进度。不修改 Room、不写历史、不触发随机数。
- `scripts/room/state.gd`：为单个玩家构建脱敏状态快照；权限字段委托给纯只读能力模块，并在快照中提供 `socialGiftItems` 公开礼物目录（来自 `RoomSocial.gift_items_public()`）。`state_abilities.gd` 集中判定开始、重开、准备、管理、换座、测试配置与托管资格（非房主真人在等待/结束阶段可切换准备，房主和机器人视为始终就绪，全部非房主就绪后房主才可开始/重开；普通真人在等待/结束阶段存在任意其他座位即可换座，包括空位；机器人不具资格），不写状态、不依赖 UI 或网络。`scripts/core/seats.gd`：座位纯函数层，分别提供 `move_to_empty()`、严格有人座位 `swap_seats()`、越界保护与清理。`scripts/server/room_admin.gd`：房间管理用例层，按目标是否为空选择移动或交换并写历史；`kick()` 校验房主/阶段、禁止踢自己、真人写入 `kickedIds` 禁入名单、AI 不进禁入名单。`set_ready()` 管理非房主真人准备状态并拒绝房主/机器人/对局中操作，取消准备返回清理自动重开标记；`start_round()` 仅允许房主在全员准备后开始或重开。
- `scripts/room/open_hand_rules.gd`：明牌权限规则；只判断真人是否处于 `postLandlordDecision` 阶段且尚未明牌。`scripts/server/open_hand_actions.gd`：明牌用例层；校验权限后调用 Room 原子操作，不负责广播和计时。`scripts/server/double_card_actions.gd`：加倍卡用例层；校验询问阶段与真人权限后调用 Room 写入倍率和席位状态。`scripts/server/landlord_selection_timeout.gd`：地主选牌超时用例；随机补齐剩余未领取地主牌组并输出补齐数量与完成状态。`scripts/ui/table_open_hand_view.gd`：把快照中其他明牌者的实时手牌渲染为只读悬停浮层。
- `scripts/room/actions.gd`：玩家动作校验与状态变更。 其中 `setReady` 路由到 `RoomAdmin.set_ready()`，成功后由服务端按回执清理取消准备时的自动重开。
- `scripts/server/automation_planner.gd`：服务器自动化纯决策模块；只根据阶段、行动座位、地主待选次数与托管座位等显式输入，判断可托管真人、服务端超时是否生效、超时应出牌/不要以及托管预览动作归一化。不修改 Room、不写历史、不广播、不触发随机数；实际状态写入、计时和广播由应用控制器负责。
- `scripts/server/action_entry.gd`：动作入口纯路由；只归一化并分类 `escapeClose`、`toggleAutoPlay`、`toggleKeepAutoPlay`、`recommend` 与普通 Room 动作，不读取或修改 Room、不写历史、不广播。
- `scripts/server/room_session_controller.gd`：房间会话用例编排；负责加入/退出时的房间创建或复用、身份与成员变更，并把 runtime 清理、广播和主机关房等效果标记交回 `GameServer`，不依赖传输层。
- `scripts/server/server_action_controller.gd`：服务端动作编排；负责房间/玩家校验、特殊动作路由、普通动作执行、计时同步、状态快照、广播和机器人补排。通过注入 `broadcast` Callable 与传输层、UI 解耦，`escapeClose` 以房间事件结果交回门面发射。
- `scripts/server/server_tick_controller.gd`：全局 tick 编排；严格按阶段限时（`landlordCardSelection` 随机补齐、`postLandlordDecision` 结束询问）→ 真人回合超时 → 机器人逐手 → 托管预览 → 自动重开的顺序推进，并在每个真实动作后广播。控制器不持有服务器状态，不依赖 `GameServer`、ENet 或 UI。
- `scripts/server/game_server.gd`：薄应用门面；持有房间字典与调度器，负责 `join`/`leave`/`broadcast`、Godot 信号和兼容代理，实际动作与 tick 编排委托控制器。
- `scripts/server/open_hand_actions.gd`：明牌动作用例；通过 `OpenHandRules` 判定 `postLandlordDecision` 阶段资格后写入 Room，服务器再统一回传各玩家脱敏快照。
- `scripts/server/server_tick_scheduler.gd`：每房间 runtime、测试时钟和任务截止时间的唯一持有者；维护 `phaseAt` / `phaseKey` 阶段限时、机器人、托管、回合计时与自动重开任务，但不直接执行业务动作或广播。
- `scripts/server/turn_timer_planner.gd`：纯计时规划；判断阶段限时（`phaseTimeout`）、回合计时、到期任务和执行顺序，不修改 Room 或 runtime。
- `scripts/server/bot_turn_planner.gd`：纯机器人回合规划；判断当前机器人行动者并选择兜底牌，不写牌局。
- `scripts/server/bot_turn_controller.gd`：串联机器人行动者判定、动作规划和执行，不持有服务器计时器、不广播。
- `scripts/ai/agent.gd` 生成观测。高级策略额外读取对局公开的明牌及可见、已认领且尚未打出的地主牌，排除调试手牌和隐藏牌。原有 `heuristic_policy.gd` 和权重不变。
- `scripts/ai/advanced_policy.gd` 评估候选与让牌时机。`next_reply_model.gd` 对下家仅剩一张的局面按未知牌池计算概率，剩 2～6 张时对未知部分无放回采样 16 次，已知整手直接计算。所有候选共用样本，以 `Combo.can_beat()` 比较。超过 6 张时仅估算单张接牌机会。
- `scripts/ai/finished_trick_policy.gd` 处理出完者仍留在桌面的最后一手，结合全过后的领出方、剩余表态机会、胜利门槛及下家接完风险决定是否压牌。`scripts/ai/simulator_rules.gd` 复用 `TurnFlowPlanner.plan_finish()`、`plan_pass()` 与 `FinishTrick.can_beat_finished_play()`，对局模拟和残局采样遵守房间的出完与全过规则。
- `scripts/ai/advanced_lead_planner.gd` 对三人单副牌常规领出进行按点数分组的记忆化搜索，上限 2000 个状态。新增 `scripts/ai/hand_distance.gd` 在本家不超过 10 张时，根据生成器的可选牌组计算出牌后剩余最少手数，同点数组合只计一次。
- `scripts/ai/advanced_endgame.gd` 在三人本家不超过 8 张时最多选 4 手、采样 10 局，六人本家不超过 7 张且全桌不超过 48 张时最多选 3 手、采样 6 局。另按牌权和威胁情况决定是否考虑过牌。`pimc.gd` 按已知归属固定明牌和公开底牌，再分配其余未知牌。原始策略沿用原采样规则。`simulator_dealer.gd` 与 `simulator_rules.gd` 同步公开且尚未打出的已认领底牌。
- `scripts/server/advanced_bot_job.gd` 使用 WorkerThreadPool 在机器人原有 1.5 秒等待时间内预先计算。战术AI 的实时推演设置 1100 ms 预算，按相同样本比较所有候选，丢弃没算完的一组，无完整样本时沿用战术排序。调度器保存任务，执行前核对局号、动作序号、行动座位和玩家。未及时完成时走快速战术决策，过期结果不写回房间。
- `scripts/server/bot_action_planner.gd`：把机器人当前阶段转换为可执行动作，不修改 Room。
- `scripts/server/bot_action_executor.gd`：把机器人决策安全写入 Room，不安排计时、不广播。
- `scripts/server/auto_play_planner.gd`：生成各阶段 AI 托管预览，只读取牌局并复用机器人动作策略。
- `scripts/server/auto_play_executor.gd`：校验托管预览仍属于当前牌局并写入 Room，不广播、不管理计时。
- `scripts/server/auto_play_controller.gd`：管理托管集合、预览快照和自动重开资格，不持有服务器计时器。
- `scripts/server/turn_timeout_controller.gd`：把真人超时规划转换为一次真实出牌阶段动作，不广播、不建立下一回合计时。
- `scripts/room/room.gd`：牌局聚合根；持有座位、阶段、手牌、历史与计分等一致性状态，并只保留兼容门面，将记录、成员、结算、计分、生命周期与回合事务委托给六个专职模块。
- `scripts/room/room_event_log.gd`：历史、聊天、最近动作、开局复盘与低牌提醒写入；Room 不再直接依赖底层记录存储。
- `scripts/room/room_membership.gd`：成员/座位只读查询、地主席位规范化与模拟用户补齐；Room 仍是座位表的唯一持有者。
- `scripts/room/room_settlement_flow.gd`：局末结算写回、剩余手牌快照与对局归档；胜负与积分公式继续由 game 层纯模块提供。
- `scripts/room/room_scoring_flow.gd`：倍率、出牌计分、加倍卡与明牌的状态一致性，以及统一分数格式化。
- `scripts/room/room_round_lifecycle.gd`：发牌重置、叫分落定、地主选组、胜利条件、加倍/明牌询问与先手准备。
- `scripts/room/room_turn_transaction.gd`：出牌、不要、出完收尾与地主选组的原子状态写回，轮转和终手规则由纯规划器提供。
- `scripts/net/protocol.gd`：Godot 原生 Variant 二进制报文编解码（`var_to_bytes` / `bytes_to_var`），仅接受 Dictionary，不反序列化对象；协议与 Godot 版本绑定，旧 JSON 客户端不兼容。`scripts/net/enet_server.gd`：ENet 服务端、玩家会话、服务端会话令牌、可靠/不可靠双通道、按会话的 `seq/base/patch/full` 增量状态与 `resync`。`scripts/net/game_client.gd`：ENet 客户端、令牌持久化、补丁合并、断档恢复、自动重连与延迟探测。
- `scripts/server/game_server.gd`：维护房间总数上限和无活跃连接空房的 30 分钟清理。`scripts/ui/main.gd`：大厅与牌桌切换、网络客户端与本地/专用服务器生命周期、启动参数落地和重连状态提示。`scripts/ui/client_identity_store.gd`：持久化玩家身份与会话令牌；`--account` 可为同机多开分配独立身份，便于本地联调。
- `scripts/ui/lobby.gd` 绑定大厅的表单提交和设置入口，固定结构位于 `lobby.tscn`。
- `appearance_settings.tscn` 和 `appearance_settings.gd` 提供共用美术设置、原生文件选择和清单编辑入口。`art_asset_store.gd` 安装主题并保存本地改动与显示偏好。`art_manifest.gd` 校验 JSON、资产路径和资源格式，`manifest_highlighter.gd` 为编辑器的 JSON 属性着色。
- `art/packs/winter-snowman/` 存放冬日雪人清单、边缘装饰背景和配乐。内置列表由 `art_asset_store.gd` 读取，导出包含 `art/packs/*/manifest.json`。
- `scripts/ui/table.gd`：牌桌组合根与兼容门面；负责场景组件接线、状态路由、动作转发与旧接口兼容，具体交互状态、弹窗编排、送礼校验、手牌一览计算委托给专职控制器/模型，不穿透访问子场景内部节点。
- `scripts/ui/table_modal_controller.gd`：牌桌弹窗控制器；持有计分榜归档缓存，编排规则说明、计分榜、设置音量与对局导出，不创建界面节点。
- `scripts/ui/table_gift_controller.gd`：头像右键信息/送礼控制器；校验目标席位、观众身份和玩家状态，驱动紧凑头像信息浮层并注入动作回调，不直接操作场景树；查看自己时允许打开但不允许送礼。
- `scripts/ui/table_hand_inspect_model.gd`：手牌一览纯模型；把房间快照整理为各席位手牌/剩余张数条目，支持明牌手牌优先与调试手牌兜底，不依赖节点或网络。
- `scripts/ui/table_play_controller.gd`：出牌交互控制器；持有选牌、待确认出牌、提示游标与自动提示去重状态，处理提示、出牌、牌型歧义恢复与托管提示。
- `scripts/ui/components/history_panel.gd`：历史记录子场景根脚本；维护增量游标、完整事件流和渲染，向父场景提供 `reset()`、`append_entries()`、`get_entries()`，不访问网络。
- `scripts/ui/components/chat_panel.gd`：聊天子场景根脚本；处理输入框、回车与发送按钮，只发出 `message_submitted(text)` 信号，不直接发送网络动作。
- `scripts/ui/components/counter_panel.gd`：记牌器子场景根脚本；渲染点数计数并在组件内部管理展开/折叠，只调用视图模块。
- `scripts/ui/components/top_bar_panel.gd`：顶栏子场景根脚本；渲染房间、模式、阶段、对局概览和延迟，向父场景发出规则/计分榜/导出/退房意图信号。
- `scripts/ui/components/table_board.gd`：中央圆桌子场景根脚本与组合门面；负责席位布局、子视图装配和兼容接口，炸弹/发牌特效、结算显隐状态与回合倒计时委托给专职控制器。
- `scripts/ui/table_gift_fx.gd` 按 `itemId` 绘制六种礼物，共用 0.48 秒弧线飞行、拖尾与 0.52 秒落点动画。单个鼠标穿透绘制层最多同时处理 12 个礼物，空闲时关闭逐帧处理，换房或换局清空。
- `scripts/ui/table_board_fx.gd`：牌桌轻量特效控制器；管理 `FxLayer`、炸弹提示动画和每局发牌动画，首帧不触发且 headless 模式直接跳过视觉演出。
- `scripts/ui/table_board_interaction.gd`：中央牌桌交互状态控制器；维护结算面板关闭记忆，确保同一结算不重复弹出、下一局重新显示，内容渲染仍委托 `TableCenterView`。
- `scripts/ui/table_countdown_controller.gd`：牌桌回合倒计时控制器；持有本地/服务端 deadline 并同步/更新回合倒计时，渲染委托 `TableCountdownView`，不改变手牌区预览倒计时静态 API。
- `scripts/ui/components/left_rail_panel.gd`：左侧抽屉子场景根脚本；覆盖于牌桌左侧，只管理记牌器并处理折叠状态，测试配置已迁入设置弹窗。
- `scripts/ui/components/right_rail_panel.gd`：右侧抽屉子场景根脚本；覆盖于牌桌右侧，聚合历史记录、聊天与计分榜三页，计分榜内置导出按钮，并通过 `chat_message_submitted` / `scoreboard_requested` / `export_requested` 向父场景转发意图。
- `scripts/ui/components/hand_panel.gd`：手牌区子场景根脚本；操作按钮居中置于手牌上方，底部信息栏容纳 HandHint 与托管预览，TipLabel 按需显示；封装手牌滑过选牌、提示文案与预览倒计时。
- `scripts/ui/update_checker.gd` 与 `scripts/ui/components/about_settings.gd`：解析 GitHub Release 列表、选择正式版或最新预发布的当前平台资产、读取清单或资产 digest 并校验 SHA-256，以及关于页的检查和下载状态；`scenes/components/table/about_settings.tscn` 是设置中的关于页子场景。
- `scripts/house/house_model.gd`、`house_identity_store.gd`、`house_match_record.gd`、`house_scope.gd` 和 `house_store.gd`：牌室成员、邀请、账号设备、本地密码派生、独立/匿名/牌室作用域、多人对局待确认记录及本地 JSON 持久化基础。这是牌室数据基础层，不是独立游戏入口；大厅与牌桌是客户端固定入口，联机流程以第 5 节为准。
- `scenes/components/house_panel.tscn` 与 `scripts/ui/house_panel.gd`：大厅牌室管理面板，负责恢复并连接服务器、显示牌室，再登录或注册账号、查看成员，以及切换牌室房间作用域。
- `scripts/server/house_server_store.gd`、`house_audit.gd` 和 `compute_broker.gd`：专用服务器持久化、账号挑战响应登录、牌室服务、事件哈希审计、可选志愿计算任务租约、备份和经济账本扩展接口。专用服务器支持 `--compute=server|assisted` 与 `--data=...`，服务器本地计算始终作为回退路径。`scripts/server/mfl-house-admin.py` 安装为服务器 PATH 中的 `mfl-house-admin`，无参数进入固定牌室交互式 TUI，也支持 `status`、账号/邀请码列表、批量发行或撤销邀请码、撤销/删除账号和创建备份等命令行操作。管理工具直接原子替换快照，会把生产快照恢复为 `deploy` 服务用户可读的 0600 权限，服务在请求边界检测外部更新，发行邀请码后无需重启服务。服务端读取失败或牌室为空时拒绝带邀请码注册，避免覆盖原数据或生成意外的默认牌室。
- `scripts/ui/components/modal_layer.gd`：弹窗壳子场景根脚本；管理遮罩、居中面板、标题、关闭按钮、滚动正文和 ESC/遮罩关闭，并向牌桌暴露 `open()`、`close()`、`is_open()`、`get_body()` 等稳定接口。
- `scripts/ui/components/gift_popup.gd` + `scenes/components/table/gift_popup.tscn`：头像右键信息与送礼浮层组件；固定约 236px 紧凑面板，上半部为魅力值、欢乐豆、当前积分、段位、胜率等个人信息占位字段，底部为与面板等宽、较矮的横向滚动礼物栏；只把礼物 `id/name/price` 目录渲染为按钮，通过 `gift_selected(target_seat, item_id)` 回传选择。`gift_popup` 根节点 `MOUSE_FILTER_IGNORE`，仅内部 `Panel` 接收输入；礼物列表必须 `duplicate(true)`，`hide_popup()` 不得清空状态共享数组；查看自己信息时允许展示但禁用全部送礼按钮。席位卡片通过 `avatar` 元数据暴露头像，`table_board.gd` 提供 `seat_at_global_point()` / `get_seat_panel()`，统一由 `table.gd` 的 `_input()` 只命中头像区域右键、切换目标并打开浮层；不在底部操作区占位，也不走 `ModalLayer`。
- `scripts/ui/components/table_sounds.gd` 预载 `audio/effects/` 的 7 段 WAV。落牌独占一路，礼物共用三路，70 ms 内同款命中合并。出牌与语音共用去重签名，礼物由 `table_gift_fx.gd` 的 `impact` 触发，飞行及重复消息不播放。切换房间清空播放器。
- `scripts/ui/components/bot_name_modal.gd` 与 `scenes/components/table/bot_name_modal.tscn` 提供改名输入、回车、取消和保存，复用 `ModalLayer`。房主失去资格或目标消失时关闭。服务端使用 `scripts/server/room_admin.gd` 的 `rename_bot()` 更新 AI 名字。
- `scripts/ui/play_voice_model.gd` + `scripts/ui/components/play_voice.gd` + `scenes/components/table/play_voice.tscn`：动作语音纯模型、播放组件与子场景。模型根据权威快照的 `lastAction`（叫分/加倍/明牌/出牌/不要）和 `currentCombo` 生成去重签名和有序语音片段（叫分 0～3 分、加倍、明牌、三带二、n 星炸“四个三，炸弹！”、n 王炸“三王炸”等），不依赖场景节点；组件缓存并顺序播放 `res://audio/voice/*.wav`，处理首次快照基线、重复广播去重与 `reset_session()`。
- `scripts/ui/components/rules_modal.gd` + `scripts/ui/rules_modal_model.gd`：规则说明内容组件与纯模型；模型把模式与状态映射为分组规则文本，组件只负责把文本渲染到 `rules_modal.tscn` 中。
- `scripts/ui/components/scoreboard_modal.gd` + `scripts/ui/scoreboard_model.gd`：计分榜内容组件与纯模型；模型汇总归档玩家、胜率、累计分与单局变化，组件渲染汇总卡片和逐局分数矩阵。
- `scripts/ui/components/export_dialog.gd` + `scripts/ui/table_export_model.gd`：原生导出对话框组件与纯模型；组件处理保存窗口和文件写入，模型生成导出文件名、时间戳、模式描述、完整事件流与结算文本。
- `scripts/room/spectator_state.gd`：观战角色（玩家/待审批观众/已批准观众/未知）与 `open` / `host_only` / `disabled` 策略、申请审批权限和观众能力计算；只读，不写房间状态。
- `scripts/server/spectator_controller.gd`：观战申请、自动或房主审批、2 分钟过期、5 分钟拒绝冷却、纯 AI 对局自动批准、离座观战和视角切换的服务端用例编排。
- `scripts/ui/components/spectator_bar.gd` + `scenes/components/table/spectator_bar.tscn`：实时观战底栏组件；显示当前视角和状态，发出切换视角、审批、切换策略与退出观战意图。
- `scripts/ui/components/spectator_policy_controls.gd` + `scenes/components/table/spectator_policy_controls.tscn`：房主观战策略与待审批队列控件组件。
- `scripts/ui/audio_settings_store.gd`：背景音乐、语音与音效音量的持久化和分贝换算，BGM 默认 20%、范围 0～100%。
- `scripts/ui/table_number_format.gd`：牌桌数值格式模块；统一整数和一位小数展示，供规则说明、计分榜与导出模型复用。
- `scripts/ui/background_petal_model.gd`：背景花絮纯模型；随机选择长条花絮、黑桃、红桃、梅花、方片五种形状，分别为每类生成独立随机轮廓参数，颜色只取淡粉/白色调色板；计算每条花絮任意时刻的位置、角度、透明度、漂移、旋转和淡出进度，不依赖节点。
- `scripts/ui/background_petal_field.gd`：背景花絮轻量自绘层；负责随机生成调度、寿命清理、数量上限、统一几何绘制、去重顶点与安全三角化；顶部 `@export` 可调 `max_petals`、随机生成间隔、初始数量、`opacity_scale`、轮廓细分和固定调试种子；调观感优先改这里的调度参数和 `background_petal_model.gd` 的形状/颜色/运动规则。
- `scripts/ui/table_hint_controller.gd`：提示交互状态机；只维护候选游标、局面变化重置和提示结果规范化，不访问节点、不发网络请求；`table.gd` 仅应用选牌与文案。
- `scripts/ui/round_table_layout.gd`：纯牌桌几何计算，输出席位尺寸、相对顺序、位置及中央公共区尺寸。`scripts/ui/table_round_view.gd` 将布局应用于席位和牌区。
- `scripts/ui/avatar_view.gd`：默认头像模块；在方形区域内绘制贴合暖粉主题的线描小人，按玩家身份微调强调色并保留加倍标记，后续替换为正式头像图片时只需替换该模块。
- `scripts/ui/seat_panel_factory.gd`：构建真人、AI、空位和地主席位卡片，已入座席位左侧为 `AvatarView` 方形头像、头像下方显示当前积分，右侧显示身份、行动、叫分、离线和管理状态；按状态快照显示席位操作，其他已入座席位显示“换位”及房主“踢出”，空位卡片显示“去此座”及房主“添加经典AI”；头像提示“右键头像查看信息与送礼”，卡片被动子控件忽略鼠标，使牌桌根节点可直接按坐标命中席位/头像。`scripts/ui/table_round_view.gd`：只负责席位工厂节点的生成与圆桌布局，把席位动作 Callable 接到 `moveSeat` / `adminKick` / `addBots`，不再重复连接席位右键事件。
- `scripts/ui/table_actions_view.gd`：按阶段构建叫分、明牌、出牌、不要、提示、托管、地主指定、先手和房间操作按钮；等待/结束阶段房主看到开始/下一局或等待准备提示，非房主看到“准备/取消准备”；送礼不再占用底部操作区。
- `scripts/ui/table_counter_view.gd`：构建 15 点记牌器，兼容整数及 JSON 字符串点数键，只显示外部剩余张数并复用格子。
- `scripts/ui/table_status_view.gd`：渲染顶栏房间/模式/阶段和单行关键状态，不再输出旧三条概览。
- `scripts/ui/table_countdown_view.gd`：渲染真人回合计时和托管动作预览倒计时，只换算本地显示时间。
- `scripts/ui/table_center_view.gd`：构建地主底牌、地主牌组、当前出牌和结算摘要。
- `scripts/ui/table_rail_view.gd`：管理覆盖式左右抽屉的展开宽度、外观、折叠/展开按钮及记牌器内部折叠；左右互斥由 `table.gd` 协调。
- `scripts/ui/table_chat_view.gd`：只把聊天消息渲染为气泡，不负责输入、发送或网络动作。
- `scripts/ui/table_combo_choice_view.gd`：构建多种牌型解释的选择按钮，具体动作通过 Callable 注入。
- `scripts/ui/table_test_config_view.gd`：构建测试配置控件并把控件状态整理为动作载荷。
- `scripts/ui/table_history_view.gd`：按序号增量合并历史文本并维护显示内容。
- `scripts/ui/ui_theme.gd`：统一颜色、字体、按钮、输入框、面板和标签样式；通过 `FontVariation` 将英文 `art/word/Romance-Frances-2.ttf` 与中文回落字体 `art/word/YeZiGongChangYouLongXingKai-2.ttf` 组成全局默认字体。
- `scripts/ui/card_view.gd`、`hand_view.gd`：绘制牌面并处理手牌排列、重叠、点击选择和按住左键滑过连续选择/取消。
- `game`：一局牌局的状态机与规则编排，不依赖服务器、ENet 或 UI。
- `application`：房间生命周期、动作入口、AI 调度、托管与超时等用例编排，不依赖具体 UI。
- `UI`：只渲染应用层状态并发送意图，不直接依赖 `Room`、`GameServer` 或 ENet 细节。
- 跨层通信优先使用明确的数据结构和稳定接口；避免 UI 直接读取或修改牌局内部字段。
- 每一步拆分都先运行 `run_tests.gd` 的固定种子基线，再运行对应 UI/网络测试，行为变化必须是有意修改并同步重建基线。

### 模块化进度

- 第 0 步（已完成）：建立固定种子回放基线，覆盖叫分、地主选组/先手、动作结果和 AI 自博弈。
- 第 1 步（已完成）：抽出 scripts/game/landlord_group_planner.gd，Room 保留同名公开代理以维持接口兼容；纯规划器单独测试，状态写入仍留在 Room。先手相关接口现已代理到 `first_player_planner.gd`。
- 第 2 步（已完成）：抽出 scripts/game/round_setup.gd，Room 的 make_round() 只负责归档/重置/应用初始快照/写历史和阶段切换；新模块保持原 RNG 调用顺序并用固定种子基线验证行为等价。
- 第 3 步（已完成）：抽出 scripts/game/first_player_planner.gd，Room 的 `prepare_first_player()` 只应用纯决策快照并执行历史/阶段切换；唯一候选、并列候选和全 AI 地主先手优势均有独立测试，兼容代理保持旧接口可用。
- 第 4 步（已完成）：抽出 `scripts/game/turn_flow_planner.gd`，Room 的 `commit_play()`、`commit_pass()` 和 `finish_player()` 只应用纯轮转/终手决策；未出完座位轮转、不要后的牌权、出完名次、终手保留和阵营胜利进度均有独立测试，固定种子回放保持一致。
- 第 5 步（已完成）：抽出 `scripts/server/automation_planner.gd`，把各阶段可托管座位、真人回合超时判定、超时出牌/不要动作及托管预览归一化移出 `GameServer`；状态写入、历史、广播和真实计时器仍留在服务器应用层，固定种子回放保持一致。
- 第 6 步（已完成）：抽出 `scripts/server/action_entry.gd`，把动作入口归一化与 `escapeClose`、托管开关、提示、普通 Room 动作的分类移出 `GameServer`；房间/玩家校验、`Actions.handle()`、计时同步、状态快照与广播顺序保持不变。
- 第 7 步（已完成）：抽出 `scripts/server/room_session_controller.gd`，加入/退出所需的房间创建、身份和成员变更由控制器完成，`GameServer` 只应用 runtime 与房间清理效果、发射事件并广播。
- 第 8 步（已完成）：抽出 `scripts/server/server_action_controller.gd`，房间/玩家校验、特殊动作、普通动作执行、计时同步、状态快照、广播和机器人补排均集中到无传输依赖的动作控制器；`GameServer.handle_action()` 只转发结果与房间事件。
- 第 9 步（已完成）：抽出 `scripts/server/server_tick_controller.gd`，按真人超时、机器人逐手、托管预览和自动重开的原顺序接管全局 tick，并通过注入广播回调保持应用边界清晰。
- 第 10 步（已完成）：抽出 `round_table_layout.gd`、`seat_panel_factory.gd`、`table_actions_view.gd` 和 `table_counter_view.gd`。圆桌布局成为可单测的纯计算；席位卡片与操作区通过显式参数和 Callable 注入构建，不反向访问牌桌。
- 第 11 步（已完成）：抽出 `table_status_view.gd`、`table_countdown_view.gd`、`table_center_view.gd`、`table_rail_view.gd`、`table_chat_view.gd`、`table_combo_choice_view.gd`、`table_test_config_view.gd`。顶栏/概览、回合计时、公共牌区、侧栏/聊天/候选牌型/测试配置与手牌提示不再堆叠在 `table.gd`。
- 第 12 步（已完成）：抽出 `table_history_view.gd`，历史增量合并可独立测试；`table.gd` 收敛为状态绑定、节点接线、动作转发与视图组合根。
- 第 13 步（已完成）：新增 `scripts/room/state_abilities.gd`，把单玩家视角的权限判定从状态快照中拆成无副作用模块；新增 `scripts/ui/table_hint_controller.gd`，把提示候选游标与提示结果解释从 `table.gd` 拆出。两个模块均有独立单元测试并接入核心/UI 回归。
- 第 14 步（已完成）：完成牌桌 tscn 第一阶段组件化：新增 `history_panel.tscn`、`chat_panel.tscn`、`counter_panel.tscn` 及对应组件根脚本，将三棵内部节点树从 `table.tscn` 拆出为实例；`table.gd` 只连接组件根节点，聊天通过 `message_submitted` 信号提交，历史事件流与记牌器折叠状态分别封装在组件内。
- 第 15 步（已完成）：完成牌桌 tscn 第二阶段组件化：新增 `top_bar_panel.tscn`、`table_board.tscn`、`left_rail_panel.tscn`、`right_rail_panel.tscn`、`hand_panel.tscn` 及对应组件根脚本，从 `table.tscn` 拆出顶栏、圆桌牌区、左右侧栏和手牌区；`table.gd` 进一步收敛为组合根，仅保留状态刷新、弹窗/导出/计分榜、动作转发、旧接口兼容与组件 getter。
- 第 16 步（已完成）：完成牌桌 UI 模块化第三阶段，新增 `modal_layer.tscn`、`rules_modal.tscn`、`scoreboard_modal.tscn`、`export_dialog.tscn` 及对应组件脚本，新增 `rules_modal_model.gd`、`scoreboard_model.gd`、`table_export_model.gd`、`table_number_format.gd`；`table.gd` 删除弹窗节点构建与规则/计分/导出文本逻辑，只保留组合根接线与兼容接口。
- 2026-12-18 模块化审计（牌桌七步拆分后）：当前 `godot/` 下共 18 个 `.tscn`、188 个 `.gd`（133 个 `scripts/`、55 个 `tests/`）；`scenes/components/table/` 下有 15 个牌桌组件子场景，`table.tscn` 为组合根，`main.tscn` 实例化 `lobby.tscn` 与 `table.tscn`。固定 UI 结构已完整场景化，UI 层除入口组合根 `main.gd` 外基本不直接依赖 `GameClient` / `LocalServerHost`。`room.gd` 已从 950 行拆分为 402 行聚合根，新增 `room_event_log.gd`（90 行）、`room_membership.gd`（66 行）、`room_settlement_flow.gd`（85 行）、`room_scoring_flow.gd`（82 行）、`room_round_lifecycle.gd`（266 行）、`room_turn_transaction.gd`（154 行）。牌桌侧完成七步拆分：`table.gd` 由 612 行收敛至 497 行，`table_board.gd` 由 523 行收敛至 339 行，新增 `table_modal_controller.gd`（162 行）、`table_gift_controller.gd`（79 行）、`table_hand_inspect_model.gd`（46 行）、`table_play_controller.gd`（87 行）、`table_board_fx.gd`（154 行）、`table_board_interaction.gd`（61 行）、`table_countdown_controller.gd`（67 行）。其余偏大脚本为 `ai/policy.gd`、`core/combo.gd`、`ai/movegen.gd`，三者属内聚算法/规则，建议保留职责边界。
- 第 17 步（已完成，牌桌七步拆分）：依次抽出弹窗编排、头像右键信息/送礼、手牌一览模型、出牌交互、中央牌桌特效、结算交互状态、回合倒计时七个模块；每完成一步均验证核心、UI、联机三套无头测试通过，`table.gd` 与 `table_board.gd` 保留兼容门面，行为等价。
- 收口结论：应用层、规则层与牌桌 UI 的模块化目标已完成，牌桌固定结构、弹窗壳和导出窗口均已场景化。`GameServer` 不再承载动作/tick 业务编排；`Room` 作为牌局聚合根保留 `commit_play`、`commit_pass`、`finish_player`、`claim_landlord_group`、`make_round`、`reset_to_waiting` 等兼容入口，具体原子事务委托给 `room_turn_transaction.gd` 与 `room_round_lifecycle.gd`，仍由 Room 统一保证同一份牌局状态的一致性；`hint_planner.gd`、`combo.gd`、`movegen.gd`、`policy.gd`、`ui_theme.gd` 分别保持纯提示规划、牌型规则、合法出牌生成、AI 策略与主题职责；`table.tscn` 以固定布局和独立组件实例组合，动态重复内容由小型视图模块负责。后续新增玩法优先扩展 game/application 模块，不在 `table.gd` 重新堆叠具体视图构建，也不为追求行数把内聚算法或原子事务切碎。
- 联机融合验收（2026-12-14）：核心、UI、联机测试全部通过，日志无 `SCRIPT ERROR`、`Parse Error`、`Invalid call`、`Invalid access` 或失败断言。此次新增 `test_launch_args.gd`、`test_protocol.gd`，并补充网络历史广播、断档 `resync`、自动重连和归档字典传输回归。 本次合并采用保守策略：保留模块化 `table.gd`、房间状态快照、ENet 动作回执语义与归档实现，只吸收远端新增的 CI、启动脚本、功能面板和动画尾部；未提交根目录实验副本。


## 5. 网络架构

- 传输：Godot `ENetConnection` / `ENetPacketPeer`。
- 报文：Godot 原生 Variant 二进制 Dictionary，编解码见 `scripts/net/protocol.gd`（`var_to_bytes` / `bytes_to_var`）。协议与 Godot 版本绑定，不兼容旧 JSON 客户端；状态消息使用 `seq/base/patch/full`，客户端按序号合并顶层字段，断档时发送 `resync` 获取全量。`join` 首次成功后由服务端签发 32 字节随机会话令牌，令牌只在 ENet joined/reconnect 报文和本地身份存储中使用，不写入公共状态；恢复已有 `playerId` 必须通过令牌校验。
- 六种礼物共用原有 `gift` 动作。ENet 通过 `event_received("gift", data)` 将服务器确认的事件发给全房，含 `id/fromSeat/toSeat/itemId`。客户端按事件 ID 去重，不从动作回执、历史、重连或重同步快照补播。
- `addBots` 的 `aiLevel` 支持 `classic`（经典AI，默认）、`advanced`（战术AI）、`third`（V3）和 `fourth`（V4），未知策略返回 400。策略与显示名独立。
- 新增 `renameBot` 动作，参数为 `targetId` 和 `name`。服务器以当前连接核对房主，拒绝真人目标、失效 ID 及空白、超长和控制字符。修改玩家名称、追加历史，经原有快照广播并回传目标 ID 和名字。对局中不改变牌权、计时或积分。 新增 `setReady` 动作，参数为 `{ "action": "setReady", "ready": bool }`；服务器拒绝房主、机器人和非等待/结束阶段的请求，非房主真人的准备状态写入玩家快照，并作为房主开始/重开与自动重开的统一门槛；取消准备时返回 `clearAutoRestart: true`，由服务端清理自动重开任务。
- 客户端入口：`scripts/ui/main.gd` 创建 `GameClient`，连接后可加入房间。
- 本机开服：`main.gd` 创建 `EnetServer` 并监听大厅填写的端口；专用服务器可用 `--server[=端口]` 启动。常用参数另有 `--host[=端口]`、`--join=地址[:端口]`、`--room`、`--name`、`--mode`、`--account`、`--test`、`--debug`、`--compute=server|assisted` 和 `--data=服务端JSON路径`。
- 默认端口：`27960`。
- 房间码：服务端生成的短码，允许同一房间的客户端获得各自的脱敏状态快照。
- 服务器权威：牌局状态和动作校验在服务端，客户端只提交动作并渲染返回状态。状态、动作和 `joined` 走可靠通道；`ping/pong` 走不可靠通道。断线后客户端按 1.2/2.5/4 秒间隔自动重连，每次 6 秒超时，成功时使用同一 `playerId` 和会话令牌回到原房间和座位；缺少或错误令牌不能接管现有玩家。服务器最多保留 1000 个房间，无活跃 ENet 连接且超过 30 分钟的房间会在新 join 时清理；房间已不存在则拒绝重连，禁止凭空建房。
- 询问动作：客户端提交 `{ "action": "useDoubleCard" }` 或 `{ "action": "declareOpenHand" }`。服务端仅接受真人在 `postLandlordDecision` 阶段发出的首次请求；广播后的快照包含 `phaseDeadline`、`phaseRemainingMs`、`phaseTimeoutMs`、`canUseDoubleCard`、`canDeclareOpenHand`、`doubleCardSeats`、`yourDoubleCard`、`yourOpenHand`、`openHandSeats`、`openHands` 与玩家 `isDoubleCard`、`isOpenHand` 字段。`openHands` 只包含其他明牌者的实时手牌，不重复下发查看者自己的手牌。
- 牌室服务：ENet 管理报文支持 `house` 的账号注册、挑战 nonce、HMAC-SHA256 登录证明、牌室创建/读取/邀请/加入和对局提交；服务端持久化保存版本化 JSON 快照，事件以哈希链追加。`compute` 报文支持志愿节点注册、任务领取、状态哈希校验和结果提交。`--compute=server` 是默认模式，`assisted` 只作为可选加速，服务器本地计算仍是回退路径。当前经济系统只保留 `ledgerEntries` 和审计事件扩展字段，不定义货币规则。

- 牌室服务动作 `setAvatar` 使用现有账号会话令牌，由服务端写账号快照。进入同一服务器时附带牌室令牌以读取头像，公共快照仅投影头像资料。座位头像单列为 `playerAvatars`。观战按批准身份和在线连接计数，牌手快照只显示 `spectatorCount`，获准观众另收到 `spectatorProfiles` 和 `spectatorViewSeats`，切换视角只需更新席位数组。待审批视图沿用轻量快照。

未来若加入跨公网联机，应优先在现有多人房间与 ENet 架构上扩展。

## 6. UI 开发约定

- main.gd 在大厅、牌桌及跨页面牌谱切换时，用资源条的无交互副本连接新旧位置，新页面同步完成切换。ui_motion.gd 为牌室内容、弹窗和抽屉提供短透明度过渡，点击区域和游戏时序保持实时。

- `ui_theme.gd` 统一横向和纵向滚动条、音量滑块、页签和数值标签的样式。设置的滚动范围在各页签内部。牌桌只突出行动席位，头像、名字、身份和分数分区对齐。计分榜分数右对齐，逐局明细独立横向滚动。

- 积分标签通过 `table_number_format.gd` 格式化。百万起显示如 `3.4E6`，尾数最多一位小数，负号保留，尾数进位时调整指数。悬停详情与导出调用 `format_full_score`。 核心、UI 与 ENet 三套回归通过。使用最终 Linux AppImage 内的 PCK 在 1366×768 图形窗口点击展开计分榜，核对正负大额分数和完整值提示。

- 牌桌主题清单可用 `table_ui.surface` 和 `table_ui.accent` 声明两种 `#RRGGBB` 底色。普通面板、按钮、提示使用普通底色，阶段徽标、主操作与关键席位使用强调底色。主题统一加半透明效果并按底色选取前景色。未配置时使用默认暖白与深玫瑰。
- 牌室面板的上传按钮仅在成功登录后显示，原生文件对话框选图后展示已保存的头像预览。真人可通过「我的头像」选择魔女动效，已上传图片仍保存在账号资料中。
- `table_spectator_view.gd` 按观看席位分组，并给席位旁的标签定位。
- 顶栏在有人在线观战时显示人数。仅实时观众可看到桌面上的视角标签，标签使用现有头像组件，优先贴在对应席位的空闲一侧。每个标签显示最多两人，余数显示为「+N」，悬停显示全部昵称。牌谱回放隐藏观战人数和标签。
- `avatar_preference.gd` 定义选项及自动模式规则。入房报文携带本机偏好，房间动作 `setAvatar` 只更新请求者的头像。
- `avatar_animation.gd` 管理魔女头像播放时序，`combo_effect_model.gd` 判定应播特效，`table_combo_fx.gd` 绘制飞机和王炸动画。切回默认头像时，同一资源包的默认头像仍可使用。

- 固定层级、容器、尺寸、间距、静态文案和样式优先放到 `.tscn`。
- 使用 `VBoxContainer`、`HBoxContainer`、`GridContainer`、`MarginContainer`、`ScrollContainer` 等容器组织布局，避免绝对定位一大片控件。
- 场景内脚本必须访问的节点设置 `unique_name_in_owner = true`，脚本使用 `%NodeName` 引用。
- 动态生成内容只用于少量重复项，例如玩家席位、卡牌、动作按钮和历史行。
- 颜色、字体、按钮变体、面板样式和输入框样式集中放在 `ui_theme.gd`，不要在场景里散落大量临时颜色。字体通过全局主题应用，预设、包内字体或单独导入的字体均由 `ui_theme.gd` 组合。普通标签的文字阴影默认透明。
- 后续大改 UI 时保留“大厅 → 牌桌”的场景边界；不要在 `main.gd` 里重新用代码创建整个页面。
- 弹窗和系统对话框同样按场景拆分：`modal_layer.tscn` 固定遮罩/面板/标题/滚动区，规则与计分榜使用独立内容 `.tscn`（`rules_modal.tscn` / `scoreboard_modal.tscn`），导出使用 `export_dialog.tscn`；头像信息使用独立的 `gift_popup.tscn` 紧凑浮层，由右键玩家头像触发，上半部显示魅力值/欢乐豆/当前积分/段位/胜率占位，底部是同宽较矮的横向滚动礼物栏，禁止放回底部操作区或改为全屏大弹窗，面板位置需按头像锚点避让并 clamp 到视口内。`gift_popup` 根节点必须 `MOUSE_FILTER_IGNORE`，仅内部 `Panel` 接收鼠标，关闭/送出后再次右键必须能重新打开，浮层打开时右键另一玩家头像必须直接切换目标；查看自己信息时允许打开但禁用礼物按钮。头像右键统一由 `table.gd` 的 `_input()` 命中，不能依赖席位子按钮事件冒泡或席位本地 `gui_input`；浮层打开时右键空白处收起，右键另一头像直接切换目标；状态刷新仅在目标离开/换人时关闭浮层，正常刷新不得误关。新增弹窗不得在 `table.gd` 中重新拼节点，纯展示数据放对应模型脚本。
- 游戏默认以最大化窗口启动，缩放模式为 `canvas_items` + `expand`，所有页面根节点保持全屏锚点。大厅背景锚定四边，标题和导航固定在内容区上方。只有独立房间表单或牌室内容超出可用高度时滚动，牌谱在独立弹窗内滚动。修改左右栏宽度和手牌区高度后，至少检查 1280×800、1366×768、1600×900 和最大化窗口。
- 聊天面板的 `ChatScroll` 必须保留为 `ScrollContainer`，`ChatLog` 全量渲染房间消息（`limit <= 0`），状态未变化时不重建节点；消息更新后等待布局并自动滚到底部。
- 右键头像信息浮层继续使用同宽较矮的横向滚动礼物栏，确认事件对应的六种礼物飞行/落点动画均在 `FxLayer/GiftFx` 内绘制，未知类型与重复事件直接忽略。仅礼物积分变化时原地刷新历史、席位和本家手牌区积分，不重建手牌与席位。礼物按钮后续可直接改成图片，当前保留 `id/name/price` 文本接口；记牌器通过 `yourHand` 与 `playedCounts` 重算各点数余量。房主在底部选择经典AI或战术AI。左键点击自己的头像打开头像切换，右键头像打开信息与送礼。等待和结算时 AI 管理按钮放在卡片下方。
- 明牌席位使用“明”徽标和“已明牌”状态文案；悬停浮层只读、不接收鼠标事件，避免鼠标移入浮层后触发席位 `mouse_exited` 造成闪烁。地主通过徽章与主题强调底色标识，明牌后继续保留。
- 手牌悬停/选中上浮使用 `hand_view.gd` 的目标高度 + 逐帧指数插值，不要用 `Tween` 重建整排牌；任何阶段悬停均可上浮（点击选牌仍受 `selectable` 限制），悬停牌的 `z_index` 临时置顶，鼠标离开时用原位与上浮位的命中矩形并集避免底边抖动。出牌或“不要”后必须立即调用 `clear_selection()`，不可让选中牌保持上浮；不可选牌阶段刷新手牌必须清掉旧选牌；多牌型错误返回时若选牌已清空，用 `_pending_play_ids` 恢复选择后再展示牌型按钮。
- 出牌语音素材放在 `res://audio/voice/`，以 `<片段 key>_<正整数>.wav` 命名默认语音变体；不要从欢乐斗地主等商业游戏直接提取原版音频。牌型到语音只由纯模型 `scripts/ui/play_voice_model.gd` 决定，`scripts/ui/components/play_voice.gd` 只缓存、顺序播放和去重；单张使用 `single_rank_<rank>.wav`（3～17，内容只读点数本身，例如 `single_rank_13.wav` = “K”、`single_rank_15.wav` = “2”），对子使用 `pair_rank_<rank>.wav`（3～15，例如 `pair_rank_3.wav` = “对三”），不要使用 `pass.wav`（“不要”），所有飞机使用 `plane.wav`（“飞机”）；叫分/加倍/明牌使用 `bid_pass.wav`、`bid_1.wav`～`bid_3.wav`、`double_card.wav`、`open_hand.wav`。
- 出牌语音同步约定：`table.gd` 在每次权威快照刷新末尾调用 `_play_voice.sync_state(state)`；首次快照只建立基线不补播，同一动作签名不重播。Room 的 `lastAction`（`type=play/pass/bid/doubleCard/openHand` + `seq` + `seat` + `round`，叫分额外携带 `score`）是统一语音事件源：出牌按牌型映射，不要固定映射 `pass.wav`；叫分按 `score` 映射 0/1/2/3，`doubleCard`/`openHand` 各自使用独立签名；新局/结算只清空 `lastAction` 不触发“不要”。离开或切换房间调用 `reset_session()`。新增牌型先扩展纯模型和 `test_play_voice_model.gd`，再接入对应语音资源。
- 顶栏 `SettingsButton` 打开 `settings_modal.tscn`。设置分为系统设置与操作设置两个页签：系统页保留延迟、背景音乐音量、语音/音效音量和测试配置，操作页保留自动提示与滑过选牌说明。大厅和牌桌复用同一设置组件、壁纸与主题配色。提示气泡与下拉菜单都读取当前主题；主题与字体导入使用 Godot 原生文件对话框，背景音乐开关显示“开启”或“关闭”。弹窗通过 `LatencyValueLabel` 实时显示 `Table.set_latency()` 接收到的当前连接延迟，打开期间也持续刷新；`volume_changed` 连接 `PlayVoice.set_volume_percent()`，`music_volume_changed` 实时应用并自动保存背景音乐音量，`effects_changed` 连接 `TableSounds.set_volume_percent()`；自动提示开关只在勾选时请求一次 `recommend`。`audio_settings_store.gd` 分别读写 `musicVolumePercent`、`voiceVolumePercent` 与 `effectsVolumePercent`，音乐默认 20%、范围 0～100%，并保留同一配置文件的其他字段。
- 局内名字使用主题强调色区分阵营，默认强调与自己同阵营的用户名、等待提示和“某某出牌”，操作设置可反转为强调对手。地主和当前行动席位使用不同边框变体，减少状态误读。
- 席位卡按人数及可用宽高调整，9 人以上用紧凑尺寸。12 人桌顶部五席横向等距，左右各三席纵向等距，本家留在下方。中央公共牌区的空状态字号放大，出牌状态切换使用 0.24 秒的平滑缩放过渡。
- 操作设置新增普通排列、重叠排列、扇形排列和按点数合并（xN）。重叠排列按连续点数让同点牌部分覆盖，不同点数之间保留间距。扇形排列使用部分重叠的弧形卡组。两种排列仍逐张可点击。合并牌左键增加一张，右键减少一张，Shift+左键全选该点数，Shift+右键清空该点数，左右键拖动经过时分别逐组增减，按住 Shift 的拖动分别整组全选或清空，且每个牌组每次手势只处理一次。合并牌保存组内原始牌 ID，服务器仍收到原来的单牌 ID 列表。
- 局外资源条由大厅和牌桌顶栏共用：大厅固定位于设置按钮左侧，牌桌使用紧凑样式；显示欢乐豆与魅力，默认欢乐豆 10000、魅力 1000，数字使用千位分隔。资源由 out_of_match_resource_store.gd 独立持久化，传入 `--account` 时使用对应账号独立存档，启动、加入房间、状态刷新和返回大厅时刷新；v1 旧存档的零魅力迁移为 1000，v2 明确保存的 0 保留。lobby_resource_bar.gd 只负责渲染，送礼只扣发送者魅力，积分与欢乐豆固定 1:1 双向兑换；后续奖励/消费应调用资源存储接口而不是把逻辑写进场景。
- 大厅的房间表单居中，宽度随窗口收缩，上限为 760 个界面像素。昵称与房间码并排，网络地址和加入按钮保留在同一张随主题着色的卡片中。两类控件使用 `table_ui.surface` 和 `table_ui.accent`，可分别设置 `surface_opacity` 与 `accent_opacity`（0～1，旧主题默认 0.92）。规则弹窗、提示气泡和下拉菜单用相同配色的实底保持可读。
- `main.tscn` 的 `MusicPlayer` 在大厅与牌桌间持续播放，进出房间无需重启曲目。设置中的播放开关与曲目更换立即生效。缺少自选曲目时使用 `audio/music/peach-table.ogg`，支持 WAV、OGG、MP3。旧主题的自定义牌背字段在加载时略过，隐藏牌仍使用内置占位图案。
- 原生文件对话框按资源类型筛选文件或目录。文件校验成功后才复制到 `user://mfl_theme_edits/<主题 ID>/`，清单以 `@local/` 引用这些文件。应用成功后保留每个主题自己的本地清单。会话中校验失败的资源和 JSON 草稿保留当前主题。读取本地清单失败时使用内置主题并在大厅及设置中报错。
- 顶栏 `ModeButton` 是模式与规则合并入口，点击发出 `rules_requested` 打开规则弹窗；顶栏不再保留独立规则/计分榜/导出/手牌一览/自动提示按钮或正常延迟标签。左右侧栏均为覆盖式抽屉且互斥，展开时只内收席位与公共区并显示 `RailScrim`（点击遮罩或按 Escape 收起），不改变牌桌节点或桌布尺寸，且鼠标在侧栏内按下时不得提前重排席位导致点击丢失。左栏只保留记牌器。右栏 `InfoTabs` 固定三页：历史记录、聊天、计分榜（索引 2）；切到计分榜时发出 `scoreboard_requested` 请求归档并渲染到 `ScoreboardPanel`，内置导出按钮发出 `export_requested`，由 `table.gd` 控制仅结算后启用。
- 观众界面复用只读牌桌：实时观战使用底栏 `SpectatorBar` 显示视角与状态，可切换视角、退出观战；待审批时显示等待状态，房主可在等待/结算阶段通过策略控件切换 `open` / `host_only` / `disabled` 并处理申请，非房主在等待阶段可“离座观战”。观众禁止聊天、选牌/操作、送礼和换头像，隐藏更换头像入口；实时观战底栏与牌谱回放控制条保持区分。`n- 手牌区结构固定为 `ActionRow -> HandView -> Footer -> TipLabel`：操作按钮居中置于手牌上方（非房主等待/结束时为准备/取消准备，房主为开始/下一局或等待准备提示）；手牌按整体宽度水平居中；`HandHint` 和托管预览固定在最底部 `Footer`；空 `TipLabel` 隐藏。左键按住滑过手牌时按当前首张状态决定整段选择或取消，快速拖动必须补齐两端之间的所有牌，不可选牌阶段禁止开启拖动。
- 背景花絮保持模块化：`background_petal_field.gd` 负责随机生成调度、生命周期、绘制、透明度、安全三角化与鼠标穿透，`background_petal_model.gd` 负责五种形状（长条花絮/黑桃/红桃/梅花/方片，已移除雪花）的独立随机参数、淡粉白色调色板、速度/漂移/旋转及淡出曲线。要减弱或美化效果，优先调整 `background_petal_field.gd` 顶部的 `@export` 参数（`max_petals`、生成间隔、初始数量、`opacity_scale`、轮廓细分、调试种子）和模型中的颜色/运动常量；花絮节点必须位于背景之上、界面之下且 `MOUSE_FILTER_IGNORE`。

## 7. 测试与验收

`scripts/package-godot.sh` 和 `scripts/package-godot.ps1` 共用 `godot/export_presets.cfg`。PowerShell 可原生导出 Windows 文件夹，构建 AppImage 或构建两端时委托 WSL 执行 Linux 脚本。Windows 包包含 GUI EXE 与同名 PCK。两端都将默认资产包清单和 AI 数据 JSON 包入 PCK。`scripts/package-release.sh` 会进一步压缩 Windows 文件夹并生成 `SHA256SUMS.txt`，供 GitHub Release 和游戏内更新检查使用。构建步骤见 README。

所有命令在仓库根目录执行。PowerShell 无头测试模板：

```powershell
$cache = Join-Path (Get-Location) '.godot-test-run'
$env:APPDATA = Join-Path $cache 'appdata'
$env:LOCALAPPDATA = Join-Path $cache 'localappdata'
$env:TEMP = Join-Path $cache 'temp'
$env:TMP = $env:TEMP
New-Item -ItemType Directory -Force $env:APPDATA,$env:LOCALAPPDATA,$env:TEMP | Out-Null
$godot = 'H:\Downloads\Godot_v4.5.1-stable_win64.exe\Godot_v4.5.1-stable_win64_console.exe'
& $godot --headless --path godot --script res://tests/run_ui_tests.gd
```

本地测试缓存统一放在 `.godot-test-run*` 目录；这些目录与 Godot 导入缓存均已由 `.gitignore` 排除，不得提交。

GitHub Actions 在 `.github/workflows/godot-tests.yml` 中为 `godot/**` 的 push/PR 执行编辑器导入、核心测试、UI 测试和联机测试；仓库根目录的 `启动Godot联机.cmd` 与 `scripts/start-godot.ps1` 提供双击式联机登录、本机开服、加入和专用服务器入口。`README.md` 必须保留 Godot 4.5 下载、解压后打开 `godot/project.godot` / 双击启动脚本、朋友加入步骤和常见打不开原因，避免访客把 GitHub 源码页误当成可直接运行的网页。

测试入口：

- `res://tests/run_tests.gd`：核心规则、房间、AI、服务器规则、启动参数与二进制协议，以及固定种子回放、圆桌几何、记牌器、历史记录和明牌/加倍机制单元测试（含 `test_launch_args.gd`、`test_multiplayer_modes.gd`、`test_protocol.gd`、`test_play_voice_model.gd`、`test_open_hand.gd`、`test_post_landlord_decision.gd`）；其中 `test_multiplayer_modes.gd` 会逐一走过 3～12 人全部公开模式的发牌、地主组、标记、选组、先手、进入出牌阶段和状态快照。 准备规则覆盖权限、房间管理、加入/重连自动准备、自动重开、动作控制器与回合生命周期。
- `res://tests/run_ui_tests.gd`：主场景、大厅/牌桌场景绑定、模块化视图接线、历史/聊天/记牌器子场景实例化与聊天提交/滚动全量渲染回归、聊天保留至退出房间回归、手牌悬停平滑上浮/回落及选中保持回归、手牌和牌桌状态刷新；覆盖询问阶段倒计时、加倍卡/明牌按钮、席位标记与悬停手牌浮层、地主徽章和强调底色、右键头像打开个人信息与横向送礼栏、查看自己信息时禁用送礼、出牌/不要后清空选中。界面回归覆盖：顶栏单行关键状态精简、模式入口打开规则、覆盖式左右抽屉（默认窄把手、展开不改变牌桌尺寸、互斥、遮罩与 Escape 收起）、右侧三页签与计分榜导出（`archives` 请求、归档渲染、仅结算后导出）、设置双页签（系统设置与操作设置；延迟实时刷新、背景音乐/语音/音效音量及默认 20% 持久化、自动提示仅请求一次、测试配置载荷与测试入口）、手牌区操作按钮居中位于手牌上方且 HandHint/托管预览在最底部、空 TipLabel 隐藏、单张与多张手牌整体水平居中、按住左键滑过连续选择/取消与快速拖动补全、房主与准备/取消准备按钮（含 `setReady` 请求方向）、背景花絮模型与场生命周期（五种随机形状、明确移除雪花、每类参数随机变化、淡粉/白色、几何非空且保持长条比例、下落并淡出、鼠标穿透）。另含居中结算面板（关闭文字可读、10 秒自动关闭且状态刷新不重置、下一局重新计时、点击立即关闭）、个人信息浮层左键外部关闭与内部点击不误关、地主牌独立右侧浮层（不改变出牌区尺寸、不覆盖出牌区）、房间管理 UI、观战底栏与审批/策略/视角组件、真实鼠标按下并松开右侧席位踢人输入路由、动作语音组件回归和音量持久化回归。
- `res://tests/run_net_tests.gd`：ENet 加入、广播、动作、错误、主机踢人（含被踢者收到通知与禁止重入）、退房、历史广播、增量状态、断档 `resync`、自动重连与归档传输。
- 本轮专项 UI 回归：`_test_music_volume_settings()` 覆盖背景音乐默认 20%、滑块实时生效、保存与重载；`_test_right_rail_kick_input()` 使用真实鼠标按下/松开事件，覆盖按下时不提前重排、松开后发送一次正确座位的踢人动作并自动收起；`_test_spectator_ui()` 覆盖实时观战、策略/审批、观众只读与退出。核心、UI、ENet 三套无头测试均通过；无头环境未做实机窗口视觉检查或扬声器试听。

- `res://tests/test_advanced_policy.gd` 随核心套件执行，覆盖默认等级、高级补位、拦截报单、队友让牌、明暗牌约束、底牌去重、跳过已出完座位和保留炸弹领出顺子。`res://tests/benchmark_advanced_ai.gd` 是可单独运行的三人局同牌换边对照入口。
- `res://tests/test_finished_trick_policy.gd` 覆盖六人双地主的终手轮转、跳过已走者、接完取胜、农民让牌和反抢、地主保炸和紧急夺权。`res://tests/benchmark_six_trick.gd` 可独立执行六人同牌换边对照。

局内布局与手牌显示验收（2026-12-22，Arch Linux Godot 4.8.stable）

- UI 回归通过，新增验证四种手牌入口与保存。布局纯测试通过统一席位尺寸及 12 人顶部/左右分布。普通、重叠、扇形和按点数合并模式的独立烟测通过，合并模式验证单张/Shift 点击、左右键拖动、Shift 拖动及同一手势去重，最终仍返回原始牌 ID 列表。
- ENet 回归通过。

发布验收（2026-12-22，Arch Linux Godot 4.8.stable）

- 以 GitHub 主线 `45f9c11` 为基线合并 Godot 主工程，保持编号语音资源与上游一致。核心、UI、ENet 回归均通过。桃花和冬日主题的壁纸、曲目显示名省略文件扩展名，提示气泡保留完整资源路径。

冬日主题验收（2026-12-22，Arch Linux Godot 4.8.stable）

- 本机用户配置保存了音乐关闭状态。使用副本复现启动无声，再通过设置打开音乐并采集混音输出，确认切换主题会保留该开关。图形窗口验证冬日背景在大厅和发牌后的牌桌正确显示，配色及曲目同步切换。
- UI 套件通过。源码与导出 PCK 均通过冬日主题和音乐状态烟测。Linux AppImage 完成启动检查，Windows ZIP 通过完整性校验，两个平台的包均覆盖固定文件名。

本轮验收（2026-12-22，Arch Linux Godot 4.8.stable）

- 核心和 UI 套件通过。图形窗口检查了大小两种窗口中的首页尺寸和按钮。混音测试验证内置 OGG、WAV 与 MP3 替换、循环、关停、进房连续播放，以及不能读取的曲目保留原先音乐。
- 最终 Linux AppImage 通过解包模式启动，Windows 包通过归档校验和 Wine 无头启动。两平台产物已覆盖 `outputs/` 中的固定文件名，清理了旧包与中间产物。

主题编辑器初版验收（2026-12-22，Arch Linux Godot 4.8.stable）

- 核心和 UI 套件通过。主题编辑烟测在源码和导出 PCK 上验证壁纸、牌面、主题字体、BGM、音效目录、两类控件不透明度及主题 ZIP。也覆盖资源不兼容时保留上次配置、无效草稿提示、损坏清单回退和恢复默认。
- Godot 图形窗口复查居中大厅、常用和更多设置、带高亮的全局清单及原生文件选择器。Linux AppImage 经解包模式启动，Windows EXE/PCK 在 Wine 下通过无头启动检查。

本轮验收（2026-12-21，Arch Linux Godot 4.8.stable）

- 统一设置通过 UI 回归。Arch 图形窗口复查大厅、主题下拉菜单、提示气泡和规则弹窗遮盖手牌；导入测试主题验证双方壁纸、菜单与提示配色同步变更。更新后的 AppImage 通过解包启动。

- 全局文字阴影改动通过 UI 回归和 Arch 图形窗口的规则弹窗复查。PowerShell 7.5 与 Bash 在 Linux 上导出的 Windows 文件逐一一致，AppImage 经解包模式启动。Windows PowerShell 在 Wine 下遇到 CLR 崩溃，原生 Windows 和 WSL 路径尚未实测。

- 发布验收使用官方 Godot 4.8 模板完成 Windows GUI EXE/PCK 和 Linux AppImage。核心与 UI 套件通过；在 Arch 图形窗口检查了音乐开关与系统文件对话框，核对了导出包中的默认主题、AI 数据和新增 WAV。AppImage 经解包模式启动，Windows EXE 经 Wine 无头启动。

- 外观设置通过无头 UI 回归与导入烟测，覆盖大厅和牌桌入口、主题壁纸应用与回退、TTF 导入、缩放和本地配置。已在 Arch Linux 的 Godot 图形窗口检查最大化大厅与设置弹窗。

- 核心、UI、ENet 均通过（`run_tests.gd`、`run_ui_tests.gd`、`run_net_tests.gd` 全部 PASS，日志无脚本错误）。本轮新增覆盖：方形模块化默认头像与头像下方积分、右键头像个人信息浮层、魅力值/欢乐豆/当前积分/段位/胜率占位、横向滚动礼物栏、左键送礼载荷、查看自己信息但禁用送礼；暖粉白主题与轻量侧栏遮罩；五种花絮形状（移除雪花）、独立随机参数、淡粉/白色限制、几何非空、长条比例、飘落淡出与鼠标穿透；非房主准备/取消准备与手牌居中/滑过选牌回归保持通过。
- 本轮交互收尾验收：`run_ui_tests.gd` 覆盖个人信息浮层左键点击外部关闭、内部点击不误关；结算关闭按钮文字/颜色/字号、10 秒自动关闭、状态刷新不重置、下一局重新计时和手动立即关闭；地主牌入口对比度及独立右侧浮层不占用出牌区；`run_tests.gd` 与 `run_net_tests.gd` 同时保持通过。无头模式无法可靠做最终肉眼观感截图，按钮对比度与浮层位置仍建议在 Godot 实机窗口复核。
- 本轮头像信息浮层、五类花絮和暖粉主题已通过无头回归；头像与花絮的最终观感仍建议在 Godot 实机窗口中确认，头像可在 `avatar_view.gd` 替换模块，花絮可在 `background_petal_field.gd` 顶部参数与 `background_petal_model.gd` 快速微调。
- 安全修复复测：`run_net_tests.gd` 通过，新增覆盖服务端会话令牌、公共状态不泄露令牌以及伪造 `playerId` 返回 403；`run_tests.gd` 中新增的过期空房清理断言通过。Arch Linux Godot 4.8 环境使用临时可写 `HOME` 和 `XDG_DATA_HOME` 后，核心与 UI 测试均通过。此前音量配置、导出写入和结算计时失败来自沙盒用户数据目录不可写与过窄计时断言，已在测试环境与断言中修正。
- 字体替换验收：`godot/art/word/YeZiGongChangYouLongXingKai-2.ttf` 与 `godot/art/word/Romance-Frances-2.ttf` 已复制并导入；`ui_theme.gd` 的 `FontVariation` 英文主字体 + 中文回落链已通过 UI 回归断言（含拉丁字符与中文覆盖检查），核心、UI、联机三套测试均通过。
- 美术包验收：默认 manifest、zip 导入、路径安全校验、壁纸运行时加载、字体回退、牌背/王牌面接口和音乐开关已通过无头烟测；完整核心与 UI 回归再次通过。
- 粉色桌布与 U 形布局验收：`art/background/background.png`（原文件为 PNG 内容，按扩展名正确导入）通过 `TextureRect` 全屏覆盖牌桌；`test_round_table_layout.gd` 已改为验证 U 形路径顺序、视角旋转、席位边界、圆角采样与公共区尺寸；UI 回归确认背景贴图加载和本家下方定位；核心、UI、联机三套测试通过。
- GL Compatibility 图形窗口验证 1600×900 六人桌与 1280×800 十二人桌。鼠标左键点击 AI 席位，改名为“战神”并验证设置界面。使用 `AudioEffectCapture` 检查混音，落牌、鸡蛋和鲜花有非零输出，音效静音后峰值为零。未通过物理扬声器试听。
- 3～12 人各 3 局模拟自对弈均结束。实际服务器在模拟时钟下运行三人、六人、十二人各一局，增加预算后 32、98、444 次后台任务均在 1.5 秒内完成，最长分别约 1117、22、20 ms。不同硬件仍可能触发备用决策。
- 比较战术AI与经典AI，同一副牌两阵营交换。三人 203/384 对 181/384，领先 5.73 个百分点。六人双地主、农民走两家时 134/256 对 122/256，领先 4.69 个百分点。按局合计 337/640 对 303/640，领先 5.31 个百分点，未达 10 个百分点。结果只适用于本次离线出牌对照，不含真人叫分、明牌或实时时限。
- 复测入口为 `& $godot --headless --path godot --script res://tests/benchmark_advanced_ai.gd -- 145 96`，再从 401、501、601、701 各运行 24 组。六人使用 `res://tests/benchmark_six_trick.gd`，末尾参数分别为 `1 12 classic`、`101 12 classic`、`201 20 classic`、`301 20 classic`，再从 401、501、601、701 各运行 16 组，跳过农民须走三家的牌组。上一轮的相同牌组中，三人胜局从 97/192 变为 98/192，六人从 60/128 变为 63/128。

此前版本的验收记录（保留当时名称与数据）

- 导入成功。核心 `ALL TESTS PASSED`，UI `ALL UI TESTS PASSED`，联机 `ALL NET TESTS PASSED`。检查日志无脚本错误。新增覆盖 15 点数、自己出牌不重复扣减、23 段导入语音时长、三端送礼与重连不重播、并发上限、积分与选牌保持、后台任务准时执行与过期失效。
- GL Compatibility 图形窗口检查三人桌，覆盖最大化 1920×991、1280×800、1366×768 和 1600×900。RTX 4050 Laptop GPU 限帧 60，12 个并发礼物的 90 帧绘制间隔中位数约 16.6 ms，95 分位约 18.1 ms。该样本只测绘制，不能代表所有机器或网络延迟。
- 3～12 人每个模式 3 局高级 AI 自对弈，全部结束。实际服务端调度在模拟时钟下跑完 3、6、12 人各一局，552 次后台任务均在 1.5 秒内完成。
- 同牌换边可用 `& $godot --headless --path godot --script res://tests/benchmark_advanced_ai.gd -- 145 96` 复测。当时的策略在 145～240 共 96 个种子、192 局中作为地主赢 52 局、作为农民赢 45 局，合计 97/192。三人模拟器直接比较出牌策略，未模拟叫分、明牌和实际计算时限。胜率接近五成，未证明高级 AI 稳定强于经典 AI。

- 补充验收再次通过核心、UI 和 ENet 三套测试。模拟器原先在首名农民走完后提前清桌，已按房间规则保留终手。用真实 Room 核对 `six3` 种子 1 的 54 个动作和胜者，更新 `simulator_six3_seed_1.json`，原始 AI 评分、权重和正式房间规则保留。
- 六人双地主、农民走两家，同一组牌各打一次地主和农民。运行 `& $godot --headless --path godot --script res://tests/benchmark_six_trick.gd -- 1 256 previous`。两边使用相同的终手轮转，对照仅关闭新终手策略。新版地主赢 163 局，农民赢 97 局，共 260/512（50.78%）。紧接出完农民且可压但无法直接出完的地主，前版压 23/27 次，新版压 0/27 次。
- 与原始 AI 对照时将末尾三项分别换成 `1 12 classic`、`101 12 classic`、`201 20 classic` 和 `301 20 classic`。新版地主赢 35 局、农民赢 25 局，共 60/128（46.88%），原始 AI 赢 68 局。仅比较出牌，跳过农民须走三家的局，不模拟叫分、明牌和实时计算时限。终手行为有改变，样本未证明总体胜率领先。
- 另取前版高级 AI 自对弈的 256 局（起始种子 1，末个种子 304），同一局面分别询问两版地主。排除直接接完和无牌可压的情况。地主紧随已走农民，压牌由 23/27 次降为 0/27 次。若全过将由另一位农民领出，有普通牌且无需拆炸时由 15/16 次变为 16/16 次，只有交炸或拆炸才能压时由 48/54 次变为 0/54 次。紧急交炸另有定向测试。这些是决策次数，不能推断该手必胜。
- 三端验证六种礼物按序各到达一次、积分转移和重连去重。GL Compatibility 图形窗口在 1600×900 七人桌检查六种礼物同时飞行和命中。RTX 4050 Laptop GPU 限帧 60，混合 12 个并发礼物的 90 帧绘制等待时间中位数约 16.6 ms，95 分位约 18.9 ms。

当前已知限制：

- Headless 模式无法可靠读取 viewport 截图，视觉检查仍需在 Godot 编辑器中运行或由用户实际测试。
- UI 暂未加入正式响应式断点；默认美术资源现已登记为可替换资产包，导入包的最终视觉效果仍需在 Godot 实机窗口中确认。
- 3～12 人模式模板及无头端到端测试已覆盖；多人数桌位的最终布局仍需针对实际屏幕尺寸调整。
- 动作语音资源（含叫分/加倍/明牌 6 段）已通过路径加载与片段计划测试，但无头模式不能验证扬声器实际听感；男声语速、音量滑块听感和与音效的协调需在 Godot 中运行后试听微调。
- 多人局策略利用有限采样估计接牌机会，除三人和六人外尚缺分模式对照。真实跨设备局域网与扬声器听感仍待验证。


### 工作区与复测范围（2026-12-28）

- 清理后保留 22 个 `.tscn`、165 个游戏脚本和 63 个测试脚本；CI 与发布脚本仍只打包和测试 `godot/`。旧版对局复盘工具与独立概率炸弹研究工具已移除，其余历史研究与原始配置表未纳入构建。
- 脚本引用核对未发现 Godot 源码、场景、CI 或发布脚本依赖已移除的源码。未在独立的 Godot 4.8 环境运行三套回归；此前所列测试是该版本当时的结果，本次文档和目录清理不把它们当作新一次复测。
- 本机发现 Godot 4.5 控制台版，版本与主工程要求不同，尚未据此建立新基线。运行和测试以第 3 节、CI 或实际的 Godot 4.8 为准。当前说明可用 `scripts/package-godot.ps1`/`.sh` 构建。

## 8. 维护规则（强制）

每次修改代码后必须执行以下收尾：

1. 更新本文件顶部的“最近更新”和对应章节，确保文档与真实代码一致。
2. 改规则时同步检查 `scripts/core/modes.gd`、相关测试和本文第 2 节。
3. 改网络协议或联机行为时同步更新本文第 5 节。
4. 改 UI 时同步更新第 6 节，并记录布局是否经过实际运行验证。
5. 增删脚本或场景时同步更新第 4 节工程地图。
6. 运行与改动范围匹配的测试；至少运行 `run_ui_tests.gd`，涉及规则/网络时再加 `run_tests.gd` / `run_net_tests.gd`。
7. 提交前检查 `git status --short`；不要混入未跟踪的个人对局记录或临时文件。保留的历史分析和说明应和当前工程改动分别核对，悬空无关的导入要移除。
8. 提交内容按本次目标筛选，包括明确涉及的 Godot 工程、文档、研究工具和仓库配置；提交信息写清本次改动。删除的历史分析在 Git 中可追溯。
9. 本地发布使用现行打包入口，按相应构建说明选择输出目录，不覆盖正在运行的程序。Windows 产物的公开名称是 `MFL-DDZ-windows-x86_64.zip`，Linux 为 `MFL-DDZ-linux-x86_64.AppImage`，清单为 `SHA256SUMS.txt`；不要放入仓库，发布名与校验清单保持一致。

## 9. 后续优先级

1. 在 Godot 中实机试听叫分/加倍/明牌与出牌提示音，检查语速、音量和是否与牌局节奏协调；同时检查第三阶段弹窗、计分榜、导出窗口及牌桌子场景组合后的视觉表现。
2. 用实际运行反馈微调圆桌铺满比例、席位卡片尺寸、公共牌重叠密度和手牌大小。
3. 重点验收 3～12 人圆桌席位是否均匀、积分是否清晰，以及左右侧栏默认收起后中央区域是否真正铺满。
4. 在布局稳定后确定美术方向，替换临时颜色和绘制式牌面。
5. 继续完善局域网联机体验：地址提示、端口错误提示、重连和房间管理。
6. 再评估后续规则扩展和跨公网联机方案。
