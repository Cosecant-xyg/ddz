extends RefCounted
## AI 托管生命周期测试：开关状态、跨局保持、预览选择和自动重开资格。

const Room = preload("res://scripts/room/room.gd")
const AutoPlayController = preload("res://scripts/server/auto_play_controller.gd")


static func title() -> String:
	return "AI 托管控制器"


static func run(t) -> bool:
	_toggle_auto_play(t)
	_toggle_keep_auto_play(t)
	_clear_and_disable(t)
	_restart_eligibility(t)
	_preview_plan(t)
	return true


static func _room() -> Room:
	var room := Room.new("AUTOCTRL", "classic3")
	room.seats = ["p0", "p1", "p2"]
	room.players = {
		"p0": { "id": "p0", "name": "玩家0", "seat": 0, "connected": true, "isBot": false, "score": 100 },
		"p1": { "id": "p1", "name": "玩家1", "seat": 1, "connected": true, "isBot": false, "score": 100 },
		"p2": { "id": "p2", "name": "玩家2", "seat": 2, "connected": true, "isBot": false, "score": 100 },
	}
	room.hostId = "p0"
	room.hands = [[], [], []]
	room.landlordEntitlements = [1, 0, 0]
	room.landlordSeats = [0]
	room.bids = [null, null, null]
	room.cardsPlayed = [0, 0, 0]
	room.bombsPlayed = [0, 0, 0]
	room.lowCardCounts = [null, null, null]
	room.phase = "playing"
	room.turnSeat = 0
	return room


static func _toggle_auto_play(t) -> void:
	var room := _room()
	var result := AutoPlayController.toggle_auto_play(room, room.players["p0"], { "enabled": true })
	t.eq(result["ok"], true, "出牌阶段可开启托管")
	t.eq(result["scheduleAutoPlay"], true, "开启托管要求重新排程")
	t.ok(room.autoPlaySeats.has(0), "开启托管加入当前座位")
	t.eq(room.keepAutoPlaySeats.has(0), false, "普通开启不默认跨局保持")

	result = AutoPlayController.toggle_auto_play(room, room.players["p0"], {
		"enabled": true, "keep": true,
	})
	t.ok(room.keepAutoPlaySeats.has(0), "带 keep 的开启写入跨局集合")

	result = AutoPlayController.toggle_auto_play(room, room.players["p0"], { "enabled": false })
	t.eq(result["scheduleAutoPlay"], false, "关闭托管不重新排程")
	t.eq(result["clearAutoRestart"], true, "主机取消托管时清理自动重开")
	t.ok(not room.autoPlaySeats.has(0), "关闭托管移出托管集合")
	t.ok(not room.keepAutoPlaySeats.has(0), "关闭托管同时移出保持托管集合")

	room.phase = "waiting"
	result = AutoPlayController.toggle_auto_play(room, room.players["p0"], { "enabled": true })
	t.eq(result["ok"], false, "不允许阶段拒绝开启托管")
	t.eq(result["statusCode"], 409, "非法阶段返回冲突状态")


static func _toggle_keep_auto_play(t) -> void:
	var room := _room()
	room.phase = "ended"
	var result := AutoPlayController.toggle_keep_auto_play(room, room.players["p0"], { "enabled": true })
	t.eq(result["ok"], true, "结束后可设置保持托管")
	t.eq(result["scheduleAutoRestart"], true, "结束后开启保持托管要求排程重开")
	t.eq(result["scheduleAutoPlay"], false, "结束后不生成局内托管预览")
	t.ok(room.keepAutoPlaySeats.has(0), "保持托管写入主机座位")

	result = AutoPlayController.toggle_keep_auto_play(room, room.players["p0"], { "enabled": false })
	t.eq(result["clearAutoRestart"], true, "取消主机保持托管清理自动重开")
	t.ok(not room.autoPlaySeats.has(0), "结束后取消保持托管同时关闭托管")
	t.ok(not room.keepAutoPlaySeats.has(0), "结束后取消保持托管移出集合")

	room.phase = "playing"
	result = AutoPlayController.toggle_keep_auto_play(room, room.players["p0"], { "enabled": true })
	t.eq(result["scheduleAutoPlay"], true, "局内开启保持托管立即进入托管")
	t.ok(room.autoPlaySeats.has(0), "局内保持托管同时开启当前托管")


static func _clear_and_disable(t) -> void:
	var room := _room()
	room.autoPlaySeats = {0: true, 1: true}
	room.keepAutoPlaySeats = {0: true, 1: true}
	room.autoPlayPreview = { "seat": 0, "deadline": 1234 }
	room.autoRestartAt = 9999
	AutoPlayController.clear_auto_restart_state(room)
	t.eq(room.autoRestartAt, 0, "清理自动重开截止时间")
	var disabled := AutoPlayController.disable_auto_play(room, 0)
	t.eq(disabled["clearAutoRestart"], true, "关闭主机托管要求清理自动重开")
	t.ok(not room.autoPlaySeats.has(0), "关闭座位移出托管")
	t.ok(room.autoPlayPreview == null, "关闭座位清理自己的预览")
	t.eq(disabled["clearAutoPlayPreview"], true, "关闭座位要求清理预览计时器")
	AutoPlayController.clear_all_auto_play(room)
	t.eq(room.autoPlaySeats.size(), 0, "清理全部托管座位")
	t.ok(room.autoPlayPreview == null, "清理全部托管预览")


static func _restart_eligibility(t) -> void:
	var room := _room()
	room.phase = "ended"
	room.keepAutoPlaySeats = {0: true}
	t.eq(AutoPlayController.can_auto_restart(room), true, "结束且满员在线可自动重开")
	t.eq(AutoPlayController.auto_restart_deadline(room, 1000, 5000), 6000, "自动重开截止时间")
	# 纯 AI 观战模式没有房主保持托管集合，也应在 5 秒后自动开始下一局。
	room.aiOnlyMode = true
	for player in room.players.values():
		player["isBot"] = true
	room.keepAutoPlaySeats.clear()
	t.eq(AutoPlayController.can_auto_restart(room), true, "纯 AI 观战结束后可自动重开")
	room.players["p1"]["connected"] = false
	t.eq(AutoPlayController.can_auto_restart(room), false, "有玩家离线不得自动重开")
	t.eq(AutoPlayController.auto_restart_deadline(room, 1000, 5000), 0, "无资格时截止时间为零")
	room.players["p1"]["connected"] = true
	room.aiOnlyMode = false
	for player in room.players.values():
		player["isBot"] = false
	room.keepAutoPlaySeats.clear()
	t.eq(AutoPlayController.can_auto_restart(room), false, "主机未保持托管不得自动重开")
	room.phase = "playing"
	room.keepAutoPlaySeats = {0: true}
	t.eq(AutoPlayController.can_auto_restart(room), false, "未结束不得自动重开")


static func _preview_plan(t) -> void:
	var room := _room()
	room.hands[0] = [t.card(3, "S"), t.card(4, "H")]
	room.autoPlaySeats = {0: true}
	t.eq(AutoPlayController.auto_play_seat_for_phase(room), 0, "当前行动托管座位可生成预览")
	var preview = AutoPlayController.plan_preview(room, 1000, 3000)
	t.ok(preview != null, "当前合法托管动作生成预览")
	if preview != null:
		t.eq(preview["seat"], 0, "预览属于当前托管座位")
		t.eq(preview["deadline"], 4000, "预览使用显式延迟")
	room.autoPlaySeats.clear()
	t.eq(AutoPlayController.plan_preview(room, 1000, 3000), null, "未托管时不生成预览")

static func _ready_restart_gate(t) -> void:
	var room := _room()
	room.phase = "ended"
	room.keepAutoPlaySeats = {0: true}
	room.players["p1"]["ready"] = false
	t.eq(AutoPlayController.can_auto_restart(room), false, "有非房主未准备时不得自动重开")
	room.players["p1"]["ready"] = true
	t.eq(AutoPlayController.can_auto_restart(room), true, "非房主重新准备后恢复自动重开资格")
