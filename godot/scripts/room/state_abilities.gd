extends RefCounted
## 单玩家视角下的房间能力判定：只读取 Room，不修改牌局状态。
## 集中定义开始、重开、准备、管理、换座、测试配置与托管权限，避免快照与动作模块各写一套规则。

const Room = preload("res://scripts/room/room.gd")


static func auto_play_phase_allowed(room: Room, player) -> bool:
	return player != null \
		and not bool(player.get("isBot", false)) \
		and Room.AUTO_PLAY_PHASES.has(room.phase)


## 房主和机器人视为始终就绪；缺少 ready 字段的旧房间/测试夹具默认已准备。
static func player_is_ready(room: Room, player_id) -> bool:
	if player_id == null or player_id == "":
		return false
	if room.hostId != null and room.hostId == player_id:
		return true
	var player = room.players.get(player_id)
	if player == null:
		return false
	if bool(player.get("isBot", false)):
		return true
	return bool(player.get("ready", true))


static func all_non_host_ready(room: Room) -> bool:
	for player_id in room.seats:
		if player_id == null or player_id == "":
			continue
		if room.hostId != null and room.hostId == player_id:
			continue
		if not player_is_ready(room, player_id):
			return false
	return true


static func can_start(room: Room, viewer_id) -> bool:
	var required_players := _required_players(room)
	return _waiting_or_ended(room) \
		and viewer_id != null \
		and room.hostId == viewer_id \
		and room.player_count() == required_players \
		and room.connected_count() == required_players \
		and all_non_host_ready(room)


static func can_restart(room: Room, viewer_id) -> bool:
	return room.phase == "ended" and can_start(room, viewer_id)


static func can_toggle_ready(room: Room, player) -> bool:
	if player == null or bool(player.get("isBot", false)):
		return false
	if not _waiting_or_ended(room):
		return false
	var player_id = player.get("id")
	if player_id == null or player_id == "" or room.hostId == player_id:
		return false
	var seat := int(player.get("seat", -1))
	return seat >= 0 and seat < room.seats.size() and room.seats[seat] == player_id


static func can_manage_room(room: Room, viewer_id) -> bool:
	return viewer_id != null \
		and room.hostId == viewer_id \
		and _waiting_or_ended(room)


static func can_switch_seat(room: Room, viewer_player) -> bool:
	if viewer_player == null \
			or bool(viewer_player.get("isBot", false)) \
			or not _waiting_or_ended(room):
		return false
	var viewer_seat := int(viewer_player.get("seat", -1))
	if viewer_seat < 0 or viewer_seat >= room.seats.size():
		return false
	for seat in room.seats.size():
		if seat == viewer_seat:
			continue
		var player_id = room.seats[seat]
		if player_id == null or player_id == "" or room.players.has(player_id):
			return true
	return false


static func can_edit_test_config(room: Room, viewer_id) -> bool:
	return room.testMode \
		and viewer_id != null \
		and room.hostId == viewer_id \
		and _waiting_or_ended(room)


static func can_declare_open_hand(room: Room, player) -> bool:
	if player == null or bool(player.get("isBot", false)):
		return false
	if room.phase != "postLandlordDecision":
		return false
	var seat := int(player.get("seat", -1))
	if seat < 0 or seat >= room.seats.size() or room.seats[seat] != player.get("id"):
		return false
	return not room.hands[seat].is_empty() and not room.openHandSeats.has(seat)


static func can_use_double_card(room: Room, player) -> bool:
	if player == null or bool(player.get("isBot", false)):
		return false
	if room.phase != "postLandlordDecision":
		return false
	var seat := int(player.get("seat", -1))
	if seat < 0 or seat >= room.seats.size() or room.seats[seat] != player.get("id"):
		return false
	return not room.doubleCardSeats.has(seat)


static func can_keep_auto_play(room: Room, player) -> bool:
	return player != null \
		and not bool(player.get("isBot", false)) \
		and (auto_play_phase_allowed(room, player) or room.phase == "ended")


static func _required_players(room: Room) -> int:
	return int(room.mode_of().get("playerCount", 0))


static func _waiting_or_ended(room: Room) -> bool:
	return room.phase == "waiting" or room.phase == "ended"
