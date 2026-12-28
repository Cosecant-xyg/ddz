# 给后续开发对话的项目交接说明

你正在和团队一起维护 MFL 多人斗地主项目。先阅读仓库根目录的 `AGENTS.md`，再阅读 `README.md`、`docs/规则基线-已确认.md` 和 `docs/GIT-协作指南.md`。

## 项目边界

- 当前主工程是 `godot/`，使用 Godot 4.8，主场景为 `res://scenes/main.tscn`。
- 当前功能、运行入口和测试只以 `godot/`、`README.md` 与 `AGENTS.md` 为准；`docs/` 中的研究资料和实验记录不代表现行实现。
- 账号系统和牌室服务正在开发中，相关代码以当前工作区为准。
- 公开仓库只保存通用的代码、测试配置和项目文档。服务器凭据、部署脚本、机器地址和本地环境设置放在团队私有环境中，不提交到仓库。

## 接手前检查

```bash
git status --short --branch
git log -5 --oneline
```

GitHub 上的 `main` 是较早版本。当前工作区包含更新的账号系统开发成果。先查看工作区状态，再把已有改动视为当前开发基线。不要使用 `git reset --hard`、`git clean -fd` 或批量恢复命令覆盖现有工作。

## 开发流程

1. 先说明要改的文件、行为和验证方式。
2. 从最新 `main` 创建功能分支，例如 `feat/account-login`。
3. 每次修改后运行与改动相关的测试。
4. 规则、协议、启动参数或文件结构变化时更新 `AGENTS.md`。
5. 结果中列出修改文件、测试命令、测试结果和未解决问题。
6. 团队允许在验证通过后直接推送 `main`，每次提交只包含当前任务相关文件。

Godot 主要验证命令如下：

```bash
godot --headless --path godot --import
godot --headless --path godot --script res://tests/run_tests.gd
godot --headless --path godot --script res://tests/run_ui_tests.gd
godot --headless --path godot --script res://tests/run_net_tests.gd
```

已有测试失败时，先区分基线失败与新改动造成的失败，再决定是否修复。不要为了让测试变绿而删除或绕过现有测试。

## 协作边界

开发对话可以维护代码、测试和公开文档。涉及服务器的操作由团队成员在私有环境中完成，聊天中只共享经过脱敏的错误信息和日志。
