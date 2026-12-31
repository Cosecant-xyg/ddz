extends RefCounted
## 房间社交用例测试：聊天文本与礼物结算边界。

const Room = preload("res://scripts/room/room.gd")
const RoomChatStore = preload("res://scripts/room/room_chat_store.gd")
const RoomSocial = preload("res://scripts/server/room_social.gd")
const State = preload("res://scripts/room/state.gd")


static func title() -> String:
	return "房间社交用例"


static func _room(count: int = 2) -> Room:
	var room := Room.new("SOCIAL", "classic3")
	for seat in count:
		var id := "p%d" % seat
		room.seats[seat] = id
		room.players[id] = {
			"id": id,
			"name": "P%d" % seat,
			"seat": seat,
			"connected": true,
			"isBot": false,
			"score": 100,
			"charm": 100,
			"beans": 10000,
			"joinedAt": 0,
		}
	return room


static func run(t) -> bool:
	_chat(t)
	_gift(t)
	_exchange(t)
	return true


static func _chat(t) -> void:
	var room := _room()
	var player: Dictionary = room.players["p0"]
	t.eq(RoomSocial.normalize_chat_text("  你好  "), "你好", "聊天文本去除首尾空格")
	t.eq(RoomSocial.normalize_chat_text("中".repeat(90)).length(), RoomSocial.MAX_CHAT_LENGTH, "聊天文本按最大长度截断")
	var sent := RoomSocial.chat(room, player, { "text": "  你好  " })
	t.eq(sent["ok"], true, "合法聊天成功")
	t.eq(room.chatMessages.size(), 1, "写入一条聊天")
	t.eq(room.chatMessages[0]["text"], "你好", "聊天内容已归一化")
	var empty := RoomSocial.chat(room, player, { "text": "   " })
	t.eq(empty["statusCode"], 400, "空聊天被拒绝")
	t.eq(room.chatMessages.size(), 1, "空聊天不写入")
	# 聊天保留至退出房间：时间推进、快照构建、回到等待阶段都不应清掉记录。
	t.eq(RoomChatStore.prune(room.chatMessages, 999999999999).size(), 1, "聊天存储不按时间过期")
	room.prune_chat_messages()
	t.eq(room.chatMessages.size(), 1, "prune_chat_messages 保留已有聊天")
	State.build_state(room, "p0")
	t.eq(room.chatMessages.size(), 1, "构建状态快照不清空聊天")
	room.reset_to_waiting()
	t.eq(room.chatMessages.size(), 1, "回到等待阶段仍保留聊天")
	room.reset_to_waiting()
	for index in 520:
		room.push_chat_message(player, "msg-%d" % index)
	t.eq(room.chatMessages.size(), Room.MAX_CHAT_MESSAGES, "聊天超过容量时按上限截断")
	t.eq(str(room.chatMessages[room.chatMessages.size() - 1]["text"]), "msg-519", "截断后保留最新聊天")


static func _exchange(t) -> void:
	var room := _room()
	var player: Dictionary = room.players["p0"]
	var to_beans := RoomSocial.exchange_resources(room, player, {"direction": "scoreToBeans", "amount": 25})
	t.eq(to_beans["ok"], true, "积分可兑换欢乐豆")
	t.eq(player["score"], 75.0, "兑换欢乐豆扣除等量积分")
	t.eq(player["beans"], 10025, "兑换欢乐豆等量增加")
	var to_score := RoomSocial.exchange_resources(room, player, {"direction": "beansToScore", "amount": 30})
	t.eq(to_score["ok"], true, "欢乐豆可兑换积分")
	t.eq(player["score"], 105.0, "兑换积分增加等量积分")
	t.eq(player["beans"], 9995, "兑换积分扣除等量欢乐豆")
	t.eq(RoomSocial.exchange_resources(room, player, {"direction": "scoreToBeans", "amount": 999999})["statusCode"], 409, "积分不足兑换失败")
	t.eq(player["score"], 105.0, "失败兑换不扣积分")
	t.eq(RoomSocial.exchange_resources(room, player, {"direction": "beansToScore", "amount": 999999})["statusCode"], 409, "欢乐豆不足兑换失败")
	t.eq(RoomSocial.exchange_resources(room, player, {"direction": "scoreToBeans", "amount": 0})["statusCode"], 400, "兑换数量不能为 0")
	t.eq(RoomSocial.exchange_resources(room, player, {"direction": "scoreToBeans", "amount": 1.5})["statusCode"], 400, "兑换数量必须为整数")
	t.eq(RoomSocial.exchange_resources(room, player, {"direction": "beansToBeans", "amount": 1})["statusCode"], 400, "未知兑换方向被拒绝")




static func _gift(t) -> void:
	var room := _room()
	var sender: Dictionary = room.players["p0"]
	var receiver: Dictionary = room.players["p1"]
	var sent := RoomSocial.gift(room, sender, { "targetSeat": 1, "itemId": "egg" })
	t.eq(sent["ok"], true, "礼物投掷成功")
	t.eq(sent["gift"]["itemId"], "egg", "返回礼物项")
	t.eq(sender["score"], 100.0, "送礼不改变发送者积分")
	t.eq(receiver["score"], 100.0, "送礼不改变接收者积分")
	t.eq(sender["charm"], 99, "发送者扣除礼物对应魅力")
	t.eq(receiver["charm"], 100, "接收者魅力不变")
	t.eq(room.giftEvents.size(), 1, "记录礼物事件")
	t.ok(room.history.any(func(entry: Dictionary) -> bool: return str(entry["text"]).contains("投掷了")),
		"礼物写入历史")

	var self_gift := RoomSocial.gift(room, sender, { "targetSeat": 0, "itemId": "egg" })
	t.eq(self_gift["statusCode"], 400, "不能送给自己")
	var missing := RoomSocial.gift(room, sender, { "targetSeat": 1, "itemId": "missing" })
	t.eq(missing["statusCode"], 400, "无效礼物被拒绝")
	var no_target := RoomSocial.gift(room, sender, { "itemId": "egg" })
	t.eq(no_target["statusCode"], 400, "缺少接收者被拒绝")
	var empty_target := RoomSocial.gift(room, sender, { "targetSeat": 2, "itemId": "egg" })
	t.eq(empty_target["statusCode"], 409, "空座接收者返回冲突")
	var expensive := RoomSocial.gift(room, sender, { "targetSeat": 1, "itemId": "diamond" })
	t.eq(expensive["statusCode"], 409, "魅力不足返回冲突")
	t.eq(sender["charm"], 99, "失败礼物不扣魅力")

	for index in 25:
		var result := RoomSocial.gift(room, sender, { "targetSeat": 1, "itemId": "egg" })
		if index == 0 or index == 24:
			t.eq(result["ok"], true, "连续礼物成功 %d" % (index + 1))
	t.eq(room.giftEvents.size(), 20, "礼物事件最多保留二十条")

	var public_items := RoomSocial.gift_items_public()
	t.eq(public_items.size(), RoomSocial.GIFT_ITEMS.size(), "礼物目录公开条数正确")
	var snapshot: Dictionary = State.build_state(room, "p0")
	var snapshot_items: Array = snapshot.get("socialGiftItems", [])
	t.eq(snapshot_items.size(), RoomSocial.GIFT_ITEMS.size(), "状态快照包含礼物目录")
	var egg_found := false
	for item in snapshot_items:
		if typeof(item) == TYPE_DICTIONARY and str(item.get("id", "")) == "egg":
			egg_found = str(item.get("name", "")) != "" and int(item.get("price", 0)) == 1
	t.ok(egg_found, "状态礼物目录包含完整臭鸡蛋条目")
	var snapshot_sender: Dictionary = snapshot["players"][0]
	t.ok(snapshot_sender.has("charm") and snapshot_sender.has("beans"), "状态投影包含魅力和欢乐豆")
