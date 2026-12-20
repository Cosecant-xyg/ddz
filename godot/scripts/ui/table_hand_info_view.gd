extends RefCounted
## 手牌底部信息：汇总玩家身份、手牌数量、托管和选牌状态。

const UiTheme = preload("res://scripts/ui/ui_theme.gd")


static func render(
	label: Label,
	state: Dictionary,
	selected_count: int,
	_format_score: Callable
) -> void:
	var viewer_seat := int(state.get("viewerSeat", -1))
	var role := "观战中"
	for player in state.get("players", []):
		if int(player.get("seat", -1)) == viewer_seat:
			role = "地主" if bool(player.get("isLandlord", false)) else "农民"
			break
	var parts: PackedStringArray = [role]
	parts.append("手牌 %d 张" % state.get("yourHand", []).size())
	if bool(state.get("yourAutoPlay", false)):
		parts.append("AI 托管中")
	if selected_count > 0:
		parts.append("已选 %d 张" % selected_count)
	label.text = " · ".join(parts)
