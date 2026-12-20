extends RefCounted
## 牌桌出牌交互控制器：拥有选牌、待确认出牌、提示游标与自动提示去重状态。
## 纯交互状态与网络动作解耦；table.gd 通过显式参数注入节点和动作回调。

const TableHintController = preload("res://scripts/ui/table_hint_controller.gd")

var selected_ids: Array = []
var pending_play_ids: Array = []
var auto_hint_sent_key := ""
var _hint_controller := TableHintController.new()


func replace_selection(ids: Array) -> void:
	selected_ids = ids.duplicate()


func clear_selection() -> void:
	selected_ids.clear()


func send_hint(room_state: Dictionary, send_action: Callable) -> void:
	_hint_controller.reset_if_context_changed(room_state)
	send_action.call({ "action": "recommend", "hintIndex": _hint_controller.next_index })


## 返回已应用的提示序号；非出牌提示返回 -1。
func apply_hint(hint, room_state: Dictionary) -> Dictionary:
	_hint_controller.reset_if_context_changed(room_state)
	return _hint_controller.apply(hint)


func reset_hint_cursor_if_needed(room_state: Dictionary) -> void:
	_hint_controller.reset_if_context_changed(room_state)


func hint_key(room_state: Dictionary) -> String:
	return "%s|%s|%s|%s" % [
		str(room_state.get("phase", "")),
		str(room_state.get("turnSeat", "")),
		str(room_state.get("yourHand", []).size()),
		str(room_state.get("currentCombo", {}).get("key", "") if room_state.get("currentCombo") != null else ""),
	]


func send_play(room_state: Dictionary, send_action: Callable) -> Array:
	var play_ids := selected_ids.duplicate()
	pending_play_ids = play_ids.duplicate()
	send_action.call({ "action": "play", "cardIds": play_ids })
	return play_ids


func send_play_with_key(key: String, send_action: Callable) -> bool:
	if pending_play_ids.is_empty():
		return false
	var play_ids := pending_play_ids.duplicate()
	send_action.call({ "action": "play", "cardIds": play_ids, "declaredKey": key })
	return true


## 服务端返回组合歧义时恢复待确认选牌，返回需要展示的组合列表。
func recover_combo_choices(details: Dictionary, hand_panel) -> Array:
	if not details.has("combos"):
		return []
	if selected_ids.is_empty() and not pending_play_ids.is_empty():
		hand_panel.set_selection(pending_play_ids)
		selected_ids = pending_play_ids.duplicate()
	if not selected_ids.is_empty():
		pending_play_ids = selected_ids.duplicate()
	return details["combos"]


## 自动提示开关归设置弹窗管理；同一回合只主动请求一次推荐。
func maybe_auto_hint(room_state: Dictionary, auto_hint_enabled: bool, send_action: Callable) -> bool:
	if not auto_hint_enabled:
		return false
	if str(room_state.get("phase", "")) != "playing":
		return false
	if bool(room_state.get("yourAutoPlay", false)):
		return false
	if room_state.get("turnSeat") == null \
			or int(room_state.get("turnSeat", -2)) != int(room_state.get("viewerSeat", -3)):
		return false
	var key := hint_key(room_state)
	if key == auto_hint_sent_key:
		return false
	auto_hint_sent_key = key
	send_hint(room_state, send_action)
	return true
