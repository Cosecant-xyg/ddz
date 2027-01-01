# MFL 多人斗地主（Multiplayer_Fight_the_Landlord）

3~12 人多人斗地主，公开模式从 `classic3`（3 人 1 副）到 `twelve6`（12 人 6 副 4 地主）。项目使用 **Godot 4.8** 开发，主工程位于 `godot/`。

当前版本为 **v0.4.0-alpha**。本次更新见 [更新说明](CHANGELOG.md) 和 [英文 Release 说明](RELEASE_NOTES_v0.4.0-alpha-en.md)。

- 牌室在启动后尝试恢复上次有效的会话，可登出切换账号或服务器。登录后可上传头像，所有玩家都可在操作设置选择普通头像或魔女动效。
- 房间顶栏显示观战人数。观众能在对应席位旁看到其他观众的头像、昵称和正在观看的视角。
- 大厅和牌桌显示欢乐豆与魅力。礼物消耗送礼者的魅力，房间积分可与欢乐豆双向兑换。
- 大厅固定页眉，进出房间时资源条平滑移动。牌桌突出当前行动席，百万级积分以科学计数法显示。实验性座位布局可在客户端自行选择。

## 运行发行版

- Windows x86_64：解压后打开 `MFL-DDZ.exe`，保留同目录的 `MFL-DDZ.pck`。
- Linux x86_64：在文件属性中允许执行 `MFL-DDZ-linux-x86_64.AppImage`，然后双击运行。缺少 FUSE 时可用 `./MFL-DDZ-linux-x86_64.AppImage --appimage-extract-and-run`。
- Android：安装 MFL-DDZ-android.apk，同一个安装包支持 ARM64、ARMv7 和 x86_64。
- 房主在大厅展开「连接与本机开服」，点击「本机开服并加入」，再把房间码和服务器地址发给朋友。

## 构建发行版

Windows 和 Linux 构建共用 `godot/export_presets.cfg`。请安装 [Godot 4.8 标准版](https://godotengine.org/download/archive/4.8-stable/)和同版本导出模板。默认输出至 `dist/`，再次构建时可指定新的输出目录。

### 从 Windows 构建

在 PowerShell 中进入仓库根目录。只构建 Windows 版时，使用本机的 Godot 编辑器，默认从 PATH 寻找 `godot`。

```powershell
.\scripts\package-godot.ps1
.\scripts\package-godot.ps1 windows 'C:\Builds\MFL DDZ' -GodotBin 'C:\Tools\Godot_v4.8-stable_win64_console.exe'
```

构建 AppImage 或同时构建两个平台时，PowerShell 会将整个构建交给 WSL。先在 WSL 的 Linux 发行版中安装 Godot、匹配的导出模板和 [appimagetool](https://github.com/AppImage/appimagetool/releases)。让工具在 WSL 的非交互式 PATH 中可用，例如安装到 `/usr/local/bin`。只构建 AppImage 可将 `all` 改成 `linux`。

```powershell
.\scripts\package-godot.ps1 all 'C:\Builds\MFL DDZ' -WslDistribution Ubuntu
```

### 从 Linux 构建

构建 AppImage 时需要 [appimagetool](https://github.com/AppImage/appimagetool/releases)。可用 `APPIMAGETOOL` 指定已下载的工具。

```bash
./scripts/package-godot.sh all
./scripts/package-godot.sh windows /tmp/ddz-windows-release
./scripts/package-godot.sh linux /tmp/ddz-linux-release
```

两种脚本均生成 `MFL-DDZ-windows-x86_64/`（内含 EXE、PCK 和声明文件）或 `MFL-DDZ-linux-x86_64.AppImage`，目标均为 x86_64。使用 `./scripts/package-godot.sh --help` 或 `Get-Help .\scripts\package-godot.ps1` 查看参数。

准备 GitHub Release 时使用 `./scripts/package-release.sh /tmp/mfl-release`。它会生成 `MFL-DDZ-linux-x86_64.AppImage`、`MFL-DDZ-windows-x86_64.zip` 、`MFL-DDZ-android.apk` 和 `SHA256SUMS.txt`，四个文件都应作为同一 Release 的资产上传。游戏设置中的“关于”页会读取 Release 列表，正式版不存在时也能识别最新预发布版，下载当前平台包并校验 `SHA256SUMS.txt` 或 GitHub 资产自带的 SHA-256 digest。校验通过的文件会暂存到 `user://mfl_updates/`，需要关闭当前程序后再替换并重启，程序不会在运行期间覆盖自身。

## 美术主题配色

导入 ZIP 主题时，可在根目录的 `manifest.json` 内加入这两个可选字段。普通信息和按钮用 `surface`，主操作和阶段提示用 `accent`。游戏按这两种底色选择文字颜色。

```json
"table_ui": { "surface": "#fff5f0", "accent": "#7c3547" }
```

## 运行源码

### 方式一：直接运行源码（Windows，推荐先按这个排查）

1. 在 GitHub 页面点击 **Code → Download ZIP**，解压到一个**不含中文和空格的短路径**，例如 `D:\games\ddz-main`。
2. 安装 **Godot 4.8 标准版（Windows 64-bit）**：<https://godotengine.org/download/windows/>。安装后不需要单独打开编辑器。
3. 双击仓库根目录的 **`启动Godot联机.cmd`**。
   - 首次运行会自动导入美术资源（约 10~60 秒，只需一次）。
   - 默认选择 **3. 打开联机登录界面**，此时会看到 `main` 联机大厅，而不是直接进入牌桌；脚本会自动生成房间码并预填到大厅，同时在终端打印一段可直接发给朋友的房间码、地址和操作说明。
   - 若自动找不到 Godot，脚本会要求粘贴 `Godot_v4.x-stable_win64.exe` 的完整路径。
4. 也可以手动用 Godot 编辑器打开 `godot/project.godot`，点击右上角运行。启动场景是 `res://scenes/boot.tscn`：通过编辑器运行源码时，若图片、字体、音频等资源的导入缓存缺失或损坏，会先自动重新导入，再进入 `res://scenes/main.tscn`；导出的游戏直接启动，不会尝试调用编辑器。

### 方式二：联机步骤

- **房主**：双击 `启动Godot联机.cmd`，选 `1`（本机开服并直接进入牌桌），或选默认的 `3`（先打开联机登录界面并在终端打印邀请信息），把窗口显示的房间码和地址发给朋友。
- **朋友**：双击同一个脚本，选 `2`（加入朋友已开的房间），填写房主发来的地址和房间码。
- 同一 Wi-Fi / 同一局域网通常可以直接使用房主打印的 `192.168.*` 或 `10.*` 地址；跨公网需要放行 UDP 端口并在路由器做端口转发，也可以用 Radmin VPN / ZeroTier / Tailscale 等虚拟局域网工具。
- 如果只是想先进大厅自己建房/加入，选 `3`。进入大厅后再使用界面上的“创建 / 加入”。

### 朋友打不开时逐项检查

- 确认朋友下载的是 **Code → Download ZIP** 的完整源码，而不是只保存了 GitHub 网页；解压后要保留 `godot/` 和随附的启动脚本。
- 确认安装的是 **Godot 4.8**；Godot 3.x 无法打开此工程。
- 解压后先检查根目录是否存在 `启动Godot联机.cmd` 和 `godot/project.godot`，不要在 ZIP 预览窗口里直接运行。
- Windows 首次运行若提示“Windows 已保护你的电脑”，点“更多信息 → 仍要运行”；如果杀毒软件拦截了 `.cmd`，请允许运行。
- 如果脚本找不到 Godot，双击后在提示处粘贴 Godot 可执行文件的完整路径，或设置环境变量 `GODOT_EXE`。
- 如果打开后是黑屏/报缺少资源，删除解压目录中的 `godot/.godot` 后重新双击脚本，让脚本重新导入资源。
- 如果只是 GitHub 网页打不开，请先确认网络能访问 `github.com`；连不上时应使用可访问的网络，或让房主把 ZIP 和 Godot 安装包通过网盘/聊天工具发给朋友。

## 目录结构

| 路径 | 内容 |
|---|---|
| `启动Godot联机.cmd` | Windows 一键启动入口（Godot 版） |
| `scripts/start-godot.ps1` | Godot 启动、导入、联机地址提示和防火墙脚本 |
| `godot/` | Godot 4.8 主工程（场景、脚本、美术、音频、测试） |
| `godot/project.godot` | Godot 工程入口，主场景 `res://scenes/boot.tscn`；源码启动时检查并按需恢复导入缓存，然后加载 `res://scenes/main.tscn` |
| `docs/` | 规则、概率与 AI 研究资料及引擎许可；开发入口以本说明和工程大纲为准 |

## 开发与测试（Godot）

```powershell
cd godot
godot --headless --path . --import
godot --headless --path . --script res://tests/run_tests.gd
godot --headless --path . --script res://tests/run_ui_tests.gd
godot --headless --path . --script res://tests/run_net_tests.gd
```

没有本地 Godot 时，可以直接查看最近的 GitHub Actions 结果：<https://github.com/Cosecant-xyg/ddz/actions>。

## 文档

| 文档 | 说明 |
|---|---|
| `AGENTS.md` | 项目总览、文件地图、协议、维护规则（先读这个） |
| `NOTICE.md` | 语音来源与 Godot 引擎许可 |
| `docs/README.md` | 文档索引，区分当前说明和历史实验 |
| `docs/当前功能说明.md` | 当前玩法、房间、AI、牌谱、观战和牌室功能 |
| `docs/牌谱与观战.md` | 牌谱缓存、回放和观战申请流程 |
| `docs/牌室与专用服务器.md` | 固定牌室、账号流程和服务器管理 |
| `docs/GIT-协作指南.md` | Git 日常协作与提交前检查 |

## 牌室与专用服务器

牌室基础层已经加入 Godot 主工程，并接入大厅中的“牌室”面板。专用服务器对应一个固定牌室，客户端先连接服务器并显示服务端返回的牌室名称，再登录或注册账号。注册需要二次确认密码和服务端发行的邀请码。后续启动会向原服务器验证保存的会话，「登出」会清除本机登录状态和服务端会话。相关功能需要服务端同步更新。牌室支持动态成员、一次性邀请、账号与设备身份、独立/匿名/牌室房间作用域，以及多人对局的待确认记录。

专用服务器支持 `--server=27960 --compute=server`。`--compute=assisted` 开启可选志愿计算节点，服务器仍保留本地 AI 兜底。`--data=/var/lib/mfl-ddz/house-server.json` 可指定服务器持久化文件。服务器管理协议提供账号挑战登录、牌室邀请、对局事件审计、计算任务租约、健康检查和备份基础接口。欢乐豆与魅力在本机持久化，当前房间中的兑换和消费由服务端校验。牌室服务保留账本和审计扩展字段。

固定牌室的管理员可以运行 `mfl-house-admin` 进入交互式终端菜单，管理本服务器唯一牌室的账号与成员、发行邀请码，以及创建数据备份。选择账号或邀请码的序号后，可撤销或删除该条记录。删除账号会同步移除会话和成员关系。脚本也保留命令行形式，例如 `mfl-house-admin create-invites --count 3 --uses 1`。命令行可用 `mfl-house-admin delete-invite <邀请码或ID> --yes` 删除单条邀请码。邀请码由服务器管理员发行，客户端不能发行。管理员工具以原子方式写入 JSON 快照，并在生产环境自动恢复 `deploy` 服务用户的 0600 权限。服务端会在下一次牌室请求时重载变化，因此不需要为了新邀请码重启服务。若牌室数据读取失败，服务会拒绝注册而不会覆盖数据或创建意外的默认牌室。
