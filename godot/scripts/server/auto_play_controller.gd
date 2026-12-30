extends RefCounted
## AI 托管生命周期：修改托管集合、生成预览快照、判断自动重开资格。
##
## 本模块不持有服务器 _timers、不广播、不启动下一局。ServerActionController / ServerTickController 根据返回值
## 应用 runtime、刷新状态并执行 Room.make_round()。

const Room = preload("res://scripts/room/room.gd")
const State = preload("res://scripts/room/state.gd")
const AutomationPlanner = preload("res://scripts/server/automation_planner.gd")
const AutoPlayPlanner = preload("res://scripts/server/auto_play_planner.gd")
const StateAbilities = preload("res://scripts/room/state_abilities.gd")


static func auto_play_seat_for_phase(room: Room) -> Variant:
	var pending_picks: Dictionary = {}
	for candidate in room.landlordSeats:
		pending_picks[int(candidate)] = room.pending_group_picks(int(candidate))
	return AutomationPlanner.auto_play_seat(
		room.phase,
		room.turnSeat,
		room.pendingAssignmentSeat,
		room.landlordSeats,
		pending_picks,
		room.autoPlaySeats,
	)


## 生成一次托管预览，但不写入计时器；返回 null 表示当前无需或不能排程。
static func plan_preview(room: Room, now_ms: int, delay_ms: int) -> Variant:
	if not Room.AUTO_PLAY_PHASES.has(room.phase):
		return null
	var seat = auto_play_seat_for_phase(room)
	if seat == null or not room.autoPlaySeats.has(int(seat)):
		return null
	var player: Variant = _seat_player(room, int(seat))
	if player == null or not State.auto_play_phase_allowed(room, player) \
			or not bool(player.get("connected", false)):
		return null
	var preview: Variant = AutoPlayPlanner.plan(room, int(seat))
	if preview == null:
		return null
	preview["deadline"] = now_ms + maxi(0, delay_ms)
	return preview


## 自动重开资格：仅房间已结束、主机保持托管且满员在线时成立。
static func can_auto_restart(room: Room) -> bool:
	if room.phase != "ended":
		return false
	# 纯 AI 观战模式没有可操作的房主托管开关，结束后应继续保持全 AI 对局。
	if not room.is_pure_ai_match():
		var host_seat := room.seat_of(room.hostId) if room.hostId != null else -1
		if host_seat < 0 or not room.keepAutoPlaySeats.has(host_seat):
			return false
	var required := int(room.mode_of()["playerCount"])
	return room.player_count() == required \
		and room.connected_count() == required \
		and StateAbilities.all_non_host_ready(room)


static func auto_restart_deadline(room: Room, now_ms: int, delay_ms: int) -> int:
	if not can_auto_restart(room):
		return 0
	return now_ms + maxi(0, delay_ms)


## 返回 { ok, statusCode?, error?, scheduleAutoPlay, clearAutoRestart }。
static func toggle_auto_play(room: Room, player: Dictionary, body: Dictionary) -> Dictionary:
	if not State.auto_play_phase_allowed(room, player):
		return { "ok": false, "statusCode": 409, "error": "当前阶段不能开启 AI 托管" }
	var seat := int(player["seat"])
	var enabled: bool = body.get("enabled", not room.autoPlaySeats.has(seat)) == true
	var keep: bool = body.get("keep", false) == true
	var clear_restart := false
	var schedule_play := false
	if enabled:
		room.autoPlaySeats[seat] = true
		schedule_play = true
		if keep:
			room.keepAutoPlaySeats[seat] = true
		else:
			room.keepAutoPlaySeats.erase(seat)
			clear_restart = _is_host_seat(room, seat)
	else:
		clear_restart = bool(disable_auto_play(room, seat)["clearAutoRestart"])
	return {
		"ok": true,
		"scheduleAutoPlay": schedule_play,
		"clearAutoRestart": clear_restart,
	}


## 返回 { ok, statusCode?, error?, scheduleAutoPlay, scheduleAutoRestart, clearAutoRestart }。
static func toggle_keep_auto_play(room: Room, player: Dictionary, body: Dictionary) -> Dictionary:
	if not State.auto_play_phase_allowed(room, player) and room.phase != "ended":
		return { "ok": false, "statusCode": 409, "error": "当前阶段不能设置保持托管" }
	var seat := int(player["seat"])
	var enabled: bool = body.get("enabled", not room.keepAutoPlaySeats.has(seat)) == true
	var clear_restart := false
	var schedule_play := false
	var schedule_restart := false
	if enabled:
		room.keepAutoPlaySeats[seat] = true
		if State.auto_play_phase_allowed(room, player):
			room.autoPlaySeats[seat] = true
			schedule_play = true
		elif room.phase == "ended":
			schedule_restart = true
	else:
		room.keepAutoPlaySeats.erase(seat)
		clear_restart = _is_host_seat(room, seat)
		if room.phase == "ended":
			clear_restart = bool(disable_auto_play(room, seat)["clearAutoRestart"]) or clear_restart
	return {
		"ok": true,
		"scheduleAutoPlay": schedule_play,
		"scheduleAutoRestart": schedule_restart,
		"clearAutoRestart": clear_restart,
	}


static func clear_auto_restart_state(room: Room) -> void:
	room.autoRestartAt = 0


static func clear_all_auto_play(room: Room) -> void:
	room.autoPlayPreview = null
	room.autoPlaySeats.clear()


## 关闭座位托管，并清理属于该座位的待执行预览。
static func disable_auto_play(room: Room, seat: int) -> Dictionary:
	room.autoPlaySeats.erase(seat)
	room.keepAutoPlaySeats.erase(seat)
	var clear_preview := room.autoPlayPreview != null and int(room.autoPlayPreview["seat"]) == seat
	if clear_preview:
		room.autoPlayPreview = null
	return {
		"clearAutoRestart": _is_host_seat(room, seat),
		"clearAutoPlayPreview": clear_preview,
	}


static func _is_host_seat(room: Room, seat: int) -> bool:
	return room.hostId != null and room.seat_of(room.hostId) == seat


static func _seat_player(room: Room, seat: int) -> Variant:
	if seat < 0 or seat >= room.seats.size() or room.seats[seat] == null:
		return null
	return room.players.get(room.seats[seat])
