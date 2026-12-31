extends RefCounted
## 头像右键信息/送礼控制器：校验目标席位/玩家身份并驱动紧凑信息与横向送礼浮层。
## 网络动作通过注入的 send_action 发出，不直接操作场景树。

var _gift_popup = null
var _target_seat := -1
var _target_player_id := ""
var _viewer_id := ""


func setup(gift_popup) -> void:
	_gift_popup = gift_popup


## 右键玩家头像：打开紧凑信息与送礼浮层，不占用底部操作区。
## 返回 true 表示已打开或已切换目标；查看自己的信息时仍打开，但礼物栏禁用。
func open_for_seat(
	room_state: Dictionary,
	target_seat: int,
	anchor: Vector2,
	report_status: Callable
) -> bool:
	if _gift_popup == null:
		return false
	var items: Array = room_state.get("socialGiftItems", [])
	if target_seat < 0:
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
	if target_player_id == "":
		return false
	var is_spectator := bool(room_state.get("isSpectator", false))
	var is_self := target_player_id == viewer_id
	var can_gift := bool(room_state.get("canSendGift", true)) and not is_self
	var can_change_avatar := bool(room_state.get("canChangeAvatar", false)) and is_self
	if items.is_empty() and not is_spectator and not is_self:
		report_status.call("暂无可用礼物", false)
		return false
	_target_seat = target_seat
	_target_player_id = target_player_id
	_viewer_id = viewer_id
	var disable_reason := ""
	if is_spectator:
		disable_reason = "观战模式下不能送礼"
	elif is_self:
		disable_reason = "不能给自己送礼"
	_gift_popup.show_for(
		target_seat,
		str(target_player.get("name", "座位 %d" % (target_seat + 1))),
		items,
		anchor,
		target_player,
		can_gift,
		can_change_avatar,
		disable_reason
	)
	if is_spectator:
		report_status.call("观战模式下仅可查看资料，不能送礼", false)
	elif is_self:
		report_status.call("这是你的头像，不能给自己送礼", false)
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
				or player_id != _target_player_id:
			_gift_popup.hide_popup()
		return
	_gift_popup.hide_popup()


## 收到纯送礼增量时只刷新历史、积分与提示，避免打断选牌、悬停和正在播放的特效。
static func scores_only(previous: Dictionary, current: Dictionary) -> bool:
	if previous.size() != current.size() or current.get("historyReset", false):
		return false
	var history: Array = current.get("history", [])
	if history.is_empty() or history.back().get("event", {}).get("type") != "gift":
		return false
	for key in current:
		if key in ["history", "historySeq", "historyReset", "players", "turnRemainingMs", "phaseRemainingMs"]:
			continue
		if previous.get(key) != current[key]:
			return false
	var old_players: Array = previous.get("players", [])
	var players: Array = current.get("players", [])
	if old_players.size() != players.size():
		return false
	for index in players.size():
		var old: Dictionary = old_players[index]
		var player: Dictionary = players[index]
		if player == old:
			continue
		var updated := old.duplicate()
		updated["score"] = player.get("score")
		updated["roundStartScore"] = player.get("roundStartScore")
		if updated != player:
			return false
	return true


func handle_gift_selected(target_seat: int, item_id: String, send_action: Callable) -> void:
	send_action.call({ "action": "gift", "targetSeat": target_seat, "itemId": item_id })
