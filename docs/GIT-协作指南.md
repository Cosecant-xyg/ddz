# Git 协作指南

本仓库使用 Git 管理 Godot 主工程、项目文档和发布脚本。日常开发先阅读 [项目大纲](../AGENTS.md) 与 [README](../README.md)，以当前 `godot/` 工作区为准。

## 1. 开始修改前

```bash
git status --short --branch
git log -5 --oneline
```

- 先确认当前分支和工作区状态；不要用 `git reset --hard`、`git clean -fd` 或批量恢复命令覆盖他人的未提交改动。
- 从需要合入的分支创建独立功能分支，例如 `git switch -c feat/room-ready`。分支名称使用小写英文、数字和连字符。
- 不要提交 `user://` 中的个人资料、对局记录、导出文件、构建产物、服务器凭据或本机环境路径。

## 2. 提交改动

```bash
git diff --check
git add <本次修改的文件>
git commit -m "简要说明本次改动"
```

- 一次提交只包含一个明确目标；不要把游戏逻辑修改和无关文档、研究资料混在一起。
- 提交前查看 `git diff --stat` 和 `git status --short`，确认没有误加入临时文件或未完成的修改。
- 需要改写提交历史前先与协作者确认，不要修改已经共享的提交。

## 3. 同步与合并

```bash
git fetch origin
git switch main
git pull --ff-only
git switch feat/room-ready
git rebase main
```

- 拉取前先提交或暂存自己的工作；后续推送使用 `git push -u origin feat/room-ready`，再在代码托管平台提交合并请求。
- 出现冲突时先读冲突标记，结合双方意图和当前规则手动解决，并移除标记。拿不准的行为先与另一方确认，不要直接选择整份 ours/theirs。
- 解决冲突后重新运行相关测试，再继续 rebase 或提交合并结果。

常用排查命令：

| 目的 | 命令 |
|---|---|
| 查看未提交修改 | `git diff` |
| 查看已暂存修改 | `git diff --cached` |
| 查看某文件历史 | `git log --oneline -- godot/scripts/ui/table.gd` |
| 暂存当前修改 | `git stash push -m "说明"` |
| 恢复暂存的修改 | `git stash pop` |
| 放弃某个文件的未提交修改 | `git restore -- godot/scripts/ui/table.gd` |

`git restore` 会丢失未提交内容，只对确认不再需要的自己的修改使用。

## 4. 提交前验证

当前工程使用 Godot 4.8。修改脚本、场景或资源后至少运行相关测试；涉及规则、UI、网络或共享模块时按项目大纲运行对应回归：

```bash
godot --headless --path godot --import
godot --headless --path godot --script res://tests/run_tests.gd
godot --headless --path godot --script res://tests/run_ui_tests.gd
godot --headless --path godot --script res://tests/run_net_tests.gd
```

测试结果和未验证范围写进修改说明。已有失败先区分基线问题和新改动引入的问题，不要为了变绿而删除或跳过测试。修改规则、协议、启动参数、场景结构或脚本清单后同步更新 `AGENTS.md`。

## 5. 协作边界

- 开发对话维护代码、测试和公开文档；服务器部署、账号、凭据等只在团队私有环境中处理。
- 日志和 Issue 中避免粘贴令牌、密码、个人路径或未脱敏的对局数据。
- 发布产物不提交到仓库；构建方式见项目大纲中的打包说明。
