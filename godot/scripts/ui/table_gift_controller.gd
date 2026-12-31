extends RefCounted
## 头像右键信息/送礼/兑换控制器：校验目标席位与玩家身份并驱动紧凑浮层。
## 网络动作通过注入的 send_action 发出，不直接操作场景树。

const OutOfMatchResourceStore = preload("res://scripts/ui/out_of_match_resource_store.gd")

var _gift_popup = null
var _target_seat := -1
var _target_player_id := ""
var _viewer_id := ""
var _resource_account := ""
var _resource_account_configured := false


func setup(gift_popup) -> void:
	_gift_popup = gift_popup


func set_resource_account(account: String) -> void:
	_resource_account = account.strip_edges()
	_resource_account_configured = true


## 右键玩家头像：打开紧凑信息、送礼与兑换浮层，不占用底部操作区。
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
	var target_player := _player_at_seat(room_state, target_seat)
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
	var can_exchange := is_self and not is_spectator \
		and not bool(room_state.get("isReplay", false))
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
	var resources: Dictionary = {}
	if is_self:
		resources = OutOfMatchResourceStore.default_resources()
		if _resource_account_configured:
			resources = OutOfMatchResourceStore.load_resources(
				OutOfMatchResourceStore.resource_path(_resource_account)
			)
	_gift_popup.show_for(
		target_seat,
		str(target_player.get("name", "座位 %d" % (target_seat + 1))),
		items,
		anchor,
		target_player,
		can_gift,
		can_change_avatar,
		disable_reason,
		resources,
		can_exchange
	)
	if is_spectator:
		report_status.call("观战模式下仅可查看资料，不能送礼", false)
	elif is_self:
		report_status.call("这是你的头像，不能给自己送礼", false)
	return true


func refresh_open(room_state: Dictionary) -> void:
	if _gift_popup == null or not _gift_popup.is_open():
		return
	if _gift_popup.get_target_seat() != _target_seat:
		return
	var target_player := _player_at_seat(room_state, _target_seat)
	if target_player.is_empty() or str(target_player.get("id", "")) != _target_player_id:
		return
	var resources: Dictionary = {}
	if _target_player_id == str(room_state.get("viewerId", "")):
		resources = OutOfMatchResourceStore.default_resources()
		if _resource_account_configured:
			resources = OutOfMatchResourceStore.load_resources(
				OutOfMatchResourceStore.resource_path(_resource_account)
			)
	_gift_popup.update_profile(target_player, resources)


func close_if_invalid(room_state: Dictionary) -> void:
	if _gift_popup == null or not _gift_popup.is_open():
		return
	var viewer_id := str(room_state.get("viewerId", ""))
	if room_state.is_empty() or viewer_id != _viewer_id \
			or _gift_popup.get_target_seat() != _target_seat:
		_gift_popup.hide_popup()
		return
	var player := _player_at_seat(room_state, _target_seat)
	if player.is_empty() or bool(player.get("empty", false)) \
			or str(player.get("id", "")) != _target_player_id:
		_gift_popup.hide_popup()


## 收到纯礼物或资源兑换增量时只原位刷新，避免打断选牌、悬停和正在播放的特效。
static func scores_only(previous: Dictionary, current: Dictionary) -> bool:
	if previous.is_empty() or previous.size() != current.size() \
			or bool(current.get("historyReset", false)):
		return false
	var old_history: Array = previous.get("history", []) \
		if typeof(previous.get("history", [])) == TYPE_ARRAY else []
	var new_history: Array = current.get("history", []) \
		if typeof(current.get("history", [])) == TYPE_ARRAY else []
	var history_changed := int(previous.get("historySeq", 0)) != int(current.get("historySeq", 0)) \
		or old_history != new_history
	var history_is_gift := history_changed and not new_history.is_empty() \
		and _history_is_gift_only(new_history)
	for key in current:
		if key in [
			"history",
			"historySeq",
			"historyReset",
			"players",
			"turnRemainingMs",
			"phaseRemainingMs",
		]:
			continue
		if previous.get(key) != current[key]:
			return false
	var old_players: Array = previous.get("players", []) \
		if typeof(previous.get("players", [])) == TYPE_ARRAY else []
	var players: Array = current.get("players", []) \
		if typeof(current.get("players", [])) == TYPE_ARRAY else []
	if old_players.size() != players.size():
		return false
	var resources_changed := false
	for index in players.size():
		var old: Dictionary = old_players[index]
		var player: Dictionary = players[index]
		if player == old:
			continue
		var updated := old.duplicate()
		for key in ["score", "roundStartScore", "charm", "beans"]:
			if updated.has(key) or player.has(key):
				updated[key] = player.get(key)
		if updated != player:
			return false
		resources_changed = true
	# 空 history、无资源变化的普通补丁必须走完整刷新，不能误当成礼物增量。
	return history_is_gift or resources_changed


static func _history_is_gift_only(history) -> bool:
	if typeof(history) != TYPE_ARRAY:
		return false
	for entry in history:
		if typeof(entry) != TYPE_DICTIONARY:
			return false
		var event = entry.get("event", {})
		if typeof(event) != TYPE_DICTIONARY or str(event.get("type", "")) != "gift":
			return false
	return true


static func _player_at_seat(room_state: Dictionary, seat: int) -> Dictionary:
	for player in room_state.get("players", []):
		if typeof(player) == TYPE_DICTIONARY and int(player.get("seat", -1)) == seat:
			return player
	return {}


func handle_gift_selected(target_seat: int, item_id: String, send_action: Callable) -> void:
	send_action.call({ "action": "gift", "targetSeat": target_seat, "itemId": item_id })
