extends RefCounted

const TableCenterView = preload("res://scripts/ui/table_center_view.gd")
## 中央牌桌交互状态控制器：拥有结算面板关闭记忆和自动关闭倒计时，
## 避免同一结算重复弹出或重复刷新重置倒计时。
## 面板节点渲染仍委托 TableCenterView，本模块只管理显示状态。

const SETTLEMENT_AUTO_CLOSE_SECONDS := 10.0

var dismissed_key := ""
var active_key := ""
var auto_close_remaining := 0.0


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
		active_key = ""
		auto_close_remaining = 0.0
		overlay.visible = false
		TableCenterView.render_settlement(
			settlement_box,
			room_state,
			player_name_by_id,
			format_score
		)
		return
	if settlement_key == dismissed_key:
		if active_key == settlement_key:
			active_key = ""
			auto_close_remaining = 0.0
		overlay.visible = false
		return
	if active_key != settlement_key:
		active_key = settlement_key
		auto_close_remaining = SETTLEMENT_AUTO_CLOSE_SECONDS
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
		active_key = ""
		auto_close_remaining = 0.0
		return
	dismissed_key = settlement_key
	active_key = ""
	auto_close_remaining = 0.0
	overlay.visible = false


func tick(room_state: Dictionary, overlay: Control, delta: float) -> void:
	if overlay == null or not overlay.visible or active_key == "":
		return
	if active_key != current_settlement_key(room_state):
		return
	auto_close_remaining = maxf(0.0, auto_close_remaining - maxf(delta, 0.0))
	if auto_close_remaining <= 0.0:
		dismiss(room_state, overlay)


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
