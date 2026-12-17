extends RefCounted

const TableCenterView = preload("res://scripts/ui/table_center_view.gd")
## 中央牌桌交互状态控制器：拥有结算面板关闭记忆，避免同一结算重复弹出。
## 面板节点渲染仍委托 TableCenterView，本模块只管理显示状态。

var dismissed_key := ""


func refresh_settlement(
	room_state: Dictionary,
	overlay: Control,
	settlement_box: VBoxContainer,
	player_name_by_id: Callable,
	format_score: Callable
) -> void:
	var settlement_key := current_settlement_key(room_state)
	if settlement_key == "":
		dismissed_key = ""
		overlay.visible = false
		TableCenterView.render_settlement(
			settlement_box,
			room_state,
			player_name_by_id,
			format_score
		)
		return
	if settlement_key == dismissed_key:
		overlay.visible = false
		return
	TableCenterView.render_settlement(
		settlement_box,
		room_state,
		player_name_by_id,
		format_score
	)
	overlay.visible = true


func dismiss(room_state: Dictionary, overlay: Control) -> void:
	var settlement_key := current_settlement_key(room_state)
	if settlement_key == "":
		overlay.visible = false
		return
	dismissed_key = settlement_key
	overlay.visible = false


static func current_settlement_key(room_state: Dictionary) -> String:
	if str(room_state.get("phase", "")) != "ended":
		return ""
	var settlement = room_state.get("settlement")
	if typeof(settlement) != TYPE_DICTIONARY:
		return ""
	var data: Dictionary = settlement
	return "%s:%s:%s:%s" % [
		str(room_state.get("round", "")),
		str(data.get("poolScore", "")),
		str(data.get("multiplier", "")),
		str(data.get("winnerSeat", "")),
	]
