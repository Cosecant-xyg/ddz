# 项目交接说明

接手开发时，先阅读仓库根目录的 `AGENTS.md`、`README.md` 和本目录的 [`当前功能说明.md`](当前功能说明.md)。需要理解牌谱或牌室时，再阅读 [`牌谱与观战.md`](牌谱与观战.md) 和 [`牌室与专用服务器.md`](牌室与专用服务器.md)。

## 当前边界

- 唯一主工程是 `godot/`，使用 Godot 4.8。
- 源码启动先进入 `scenes/boot.tscn`，导入缓存确认后加载 `scenes/main.tscn`。
- 公开模式为 3–12 人。规则、模式和网络状态以当前 `godot/` 代码与 `AGENTS.md` 为准。
- `docs/` 中带有“历史记录”标记的文件只用于研究追溯，不代表当前实现或命令。
- 服务器凭据、部署地址和本地环境设置不应写入公开仓库。

## 接手前检查

```bash
git status --short --branch
git log -5 --oneline
```

保留已有未提交修改。不要使用 `git reset --hard`、`git clean -fd` 或批量恢复命令覆盖工作区。

## 开发流程

1. 先定位相关的核心规则、房间状态、服务端控制器和 UI 组件。
2. 规则、协议、启动参数、模式或文件结构变化时同步更新 `AGENTS.md` 和相关专题文档。
3. 修改后运行对应的最小测试，再根据改动范围运行核心、UI、ENet 测试。
4. 牌谱、观战或网络改动需要在允许本机端口和本地文件访问的环境中验证。
5. 最终报告列出修改文件、测试命令、测试结果和未解决问题。

## 常用验证命令

```bash
godot --headless --path godot --import
godot --headless --path godot --script res://tests/run_tests.gd
godot --headless --path godot --script res://tests/run_ui_tests.gd
godot --headless --path godot --script res://tests/run_net_tests.gd
```

已有测试失败时，先区分基线失败与新改动造成的失败，不要删除或绕过测试。
