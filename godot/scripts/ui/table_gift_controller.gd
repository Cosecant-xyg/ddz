extends RefCounted
## 席位右键送礼控制器：校验目标席位/玩家身份并驱动紧凑送礼浮层。
## 网络动作通过注入的 send_action 发出，不直接操作场景树。

var _gift_popup = null
var _target_seat := -1
var _target_player_id := ""
var _viewer_id := ""


func setup(gift_popup) -> void:
	_gift_popup = gift_popup


## 右键其他玩家席位：打开紧凑送礼浮层，不占用底部操作区。
## 返回 true 表示已打开或已切换目标。
func open_for_seat(
	room_state: Dictionary,
	target_seat: int,
	anchor: Vector2,
	report_status: Callable
) -> bool:
	if _gift_popup == null:
		return false
	var items: Array = room_state.get("socialGiftItems", [])
	if items.is_empty():
		report_status.call("暂无可用礼物", false)
		return false
	var viewer_seat := int(room_state.get("viewerSeat", -1))
	if target_seat < 0 or target_seat == viewer_seat:
		return false
	var target_player: Dictionary = {}
	for player in room_state.get("players", []):
		if typeof(player) != TYPE_DICTIONARY:
			continue
		if int(player.get("seat", -1)) == target_seat:
			target_player = player
			break
	if target_player.is_empty() or bool(target_player.get("empty", false)):
		return false
	var viewer_id := str(room_state.get("viewerId", ""))
	var target_player_id := str(target_player.get("id", ""))
	if target_player_id == "" or target_player_id == viewer_id:
		return false
	_target_seat = target_seat
	_target_player_id = target_player_id
	_viewer_id = viewer_id
	_gift_popup.show_for(
		target_seat,
		str(target_player.get("name", "座位 %d" % (target_seat + 1))),
		items,
		anchor
	)
	return true


func close_if_invalid(room_state: Dictionary) -> void:
	if _gift_popup == null or not _gift_popup.is_open():
		return
	var viewer_id := str(room_state.get("viewerId", ""))
	if room_state.is_empty() or viewer_id != _viewer_id \
			or _gift_popup.get_target_seat() != _target_seat:
		_gift_popup.hide_popup()
		return
	for player in room_state.get("players", []):
		if typeof(player) != TYPE_DICTIONARY:
			continue
		if int(player.get("seat", -1)) != _target_seat:
			continue
		var player_id := str(player.get("id", ""))
		if bool(player.get("empty", false)) or player_id == "" \
				or player_id != _target_player_id or player_id == viewer_id:
			_gift_popup.hide_popup()
		return
	_gift_popup.hide_popup()


func handle_gift_selected(target_seat: int, item_id: String, send_action: Callable) -> void:
	send_action.call({ "action": "gift", "targetSeat": target_seat, "itemId": item_id })
