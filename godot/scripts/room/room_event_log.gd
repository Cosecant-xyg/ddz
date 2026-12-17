extends RefCounted
## 房间事件与记录写入：统一承载历史、聊天、动作序号、低牌提醒与开局复盘。
## Room 继续持有全部字段，本模块只执行记录类副作用，不改变牌局规则。

const RoomHistory = preload("res://scripts/room/room_history.gd")
const RoomChatStore = preload("res://scripts/room/room_chat_store.gd")
const RoomLowCardLog = preload("res://scripts/room/room_low_card_log.gd")
const RoomSetupLog = preload("res://scripts/room/room_setup_log.gd")


static func push_history(room, text: String, event = null) -> void:
	var result := RoomHistory.append(
		room.history, room.historySeq, room.now_ms(), room.round, text, event, room.HISTORY_LIMIT
	)
	room.history = result["entries"]
	room.historySeq = int(result["seq"])


static func history_delta(room, viewer_id, consume: bool = true) -> Dictionary:
	var result := RoomHistory.delta(room.history, room.historySeq, room.historyCursors, viewer_id, room.round)
	if consume:
		room.historyCursors = result["cursors"]
		room.historyCursors[viewer_id] = room.historySeq
	return { "entries": result["entries"], "reset": result["reset"] }


static func prune_chat_messages(room) -> void:
	# 聊天保留至退出房间，不再按时间清理。
	room.chatMessages = RoomChatStore.prune(room.chatMessages)


static func push_chat_message(room, player: Dictionary, text: String) -> void:
	var result := RoomChatStore.append(
		room.chatMessages, room._chatSeq, player, text, room.now_ms(), 0, room.MAX_CHAT_MESSAGES
	)
	room.chatMessages = result["entries"]
	room._chatSeq = int(result["seq"])


static func record_last_action(room, action_type: String, seat: int, extra: Dictionary = {}) -> void:
	room.lastActionSeq += 1
	room.lastAction = {
		"seq": room.lastActionSeq,
		"type": action_type,
		"seat": seat,
		"round": room.round,
	}
	for key in extra.keys():
		room.lastAction[key] = extra[key]


## 开局结束（进入 playing 前）记录所有玩家身份与地主选组牌面，用于完整复盘。
static func log_round_setup(room) -> void:
	if room.setupLoggedRound == room.round:
		return
	room.setupLoggedRound = room.round
	var result := RoomSetupLog.build({
		"seats": room.seats,
		"players": room.players,
		"landlordSeats": room.landlordSeats,
		"landlordEntitlements": room.landlordEntitlements,
		"landlordGroups": room.landlordGroups,
		"cardsVisible": room.cards_visible(),
		"nameFor": Callable(room, "seat_player_name"),
	})
	room.push_history(result["text"], result["event"])


## 玩家剩余牌首次进入/变化到 1~2 张时记录一次，避免每次过牌重复刷屏。
static func record_low_card_changes(room) -> void:
	var names: Array = []
	var roles: Array = []
	for seat in room.seats.size():
		var player = room.players.get(room.seats[seat]) if room.seats[seat] != null and room.seats[seat] != "" else null
		names.append(str(player["name"]) if player != null else room.seat_player_name(seat))
		roles.append("地主" if room.is_landlord_seat(seat) else "农民")
	var result := RoomLowCardLog.collect_changes(
		room.seats, room.hands, room.lowCardCounts, names, roles
	)
	room.lowCardCounts = result["counts"]
	for event in result["events"]:
		room.push_history("%s（%s）剩余 %d 张牌" % [
			event["name"], event["role"], int(event["count"]),
		], {
			"type": "lowCards",
			"seat": event["seat"],
			"name": event["name"],
			"role": event["role"],
			"count": event["count"],
		})