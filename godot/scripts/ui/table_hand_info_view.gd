extends RefCounted
## 底部手牌信息：汇总玩家身份、手牌数量、积分、托管和选牌状态。

const UiTheme = preload("res://scripts/ui/ui_theme.gd")


static func render(
	label: Label,
	state: Dictionary,
	selected_count: int,
	format_score: Callable
) -> void:
	var viewer_seat := int(state.get("viewerSeat", -1))
	var role := "观战中"
	var name_text := ""
	var score_text := ""
	for player in state.get("players", []):
		if int(player.get("seat", -1)) == viewer_seat:
			role = "地主" if bool(player.get("isLandlord", false)) else "农民"
			name_text = str(player.get("name", ""))
			score_text = str(format_score.call(player.get("score", 0)))
	var parts: PackedStringArray = []
	if name_text != "":
		parts.append("我：%s（%s）" % [name_text, role])
	parts.append("手牌 %d 张" % state.get("yourHand", []).size())
	if score_text != "":
		parts.append("积分 %s" % score_text)
	if bool(state.get("yourAutoPlay", false)):
		parts.append("AI 托管中")
	if selected_count > 0:
		parts.append("已选 %d 张" % selected_count)
	label.text = " ｜ ".join(parts)