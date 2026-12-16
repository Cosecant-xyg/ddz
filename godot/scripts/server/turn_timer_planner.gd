extends RefCounted
## 服务端计时规划：纯读取当前状态，判断回合计时、到期任务及执行顺序。
##
## 本模块不修改 Room、不写 runtime 计时器、不广播。ServerTickScheduler 负责应用
## 规划结果并维护真实时间。这样计时策略可以独立测试，同时保持原有执行顺序。

const Room = preload("res://scripts/room/room.gd")
const AutomationPlanner = preload("res://scripts/server/automation_planner.gd")

const BOT_PHASES: Array = [
	"bidding",
	"playing",
	"openHand",
	"landlordAssignment",
	"landlordCardSelection",
	"firstPlayerSelection",
]
const MAX_BOT_STEPS_PER_TICK := 500


## 明牌阶段持续时间（毫秒）。
const OPEN_HAND_DURATION_MS := 10000


## 判断机器人当前是否应安排下一次行动；不写截止时间。
static func should_schedule_bot(room: Room, runtime: Dictionary, has_bot_player: bool) -> bool:
	if int(runtime.get("botAt", 0)) > 0:
		return false
	if not BOT_PHASES.has(room.phase):
		return false
	return has_bot_player


## 计算机器人下一次行动截止时间。
static func bot_deadline(now: int, delay_ms: int) -> int:
	return now + maxi(0, delay_ms)


## 计算并同步真人回合计时快照。
## 返回 turnAt / turnSeat / turnDeadline 三项，由 ServerTickScheduler 原样应用。
## 当阶段不是出牌、没有行动者或行动者为机器人时，三个值全部清零。
static func sync_turn_timer(room: Room, runtime: Dictionary, player_is_bot: bool,
		now: int, timeout_ms: int) -> Dictionary:
	if room.phase == "openHand":
		# 明牌阶段固定 10 秒倒计时
		var turn_at := int(runtime.get("turnAt", 0))
		if turn_at <= 0:
			turn_at = now + OPEN_HAND_DURATION_MS
		return { "turnAt": turn_at, "turnSeat": -1, "turnDeadline": turn_at }
	if room.phase != "playing" or room.turnSeat == null:
		return { "turnAt": 0, "turnSeat": -1, "turnDeadline": 0 }
	var seat := int(room.turnSeat)
	if player_is_bot:
		return { "turnAt": 0, "turnSeat": -1, "turnDeadline": 0 }
	var turn_at := int(runtime.get("turnAt", 0))
	if int(runtime.get("turnSeat", -1)) != seat or turn_at <= 0:
		turn_at = now + maxi(0, timeout_ms)
	return { "turnAt": turn_at, "turnSeat": seat, "turnDeadline": turn_at }


## 判断当前是否应处理真人出牌超时（或明牌阶段结束）。
static func should_handle_turn_timeout(room: Room, runtime: Dictionary, now: int) -> bool:
	if room.phase == "openHand":
		return int(runtime.get("turnAt", 0)) > 0 and int(runtime.get("turnAt", 0)) <= now
	return AutomationPlanner.should_handle_timeout(
		room.phase,
		room.turnSeat,
		int(runtime.get("turnSeat", -1)),
		int(runtime.get("turnAt", 0)),
		now,
	)


## 单次 tick 的到期任务快照，严格对应原先的执行顺序：
## turn timeout -> bot loop -> auto play -> auto restart。
static func due_tasks(runtime: Dictionary, now: int) -> Dictionary:
	return {
		"turnTimeout": int(runtime.get("turnAt", 0)) > 0 and int(runtime.get("turnAt", 0)) <= now,
		"bot": int(runtime.get("botAt", 0)) > 0 and int(runtime.get("botAt", 0)) <= now,
		"autoPlay": int(runtime.get("autoPlayAt", 0)) > 0 and int(runtime.get("autoPlayAt", 0)) <= now,
		"autoRestart": int(runtime.get("autoRestartAt", 0)) > 0
			and int(runtime.get("autoRestartAt", 0)) <= now,
		"maxBotSteps": MAX_BOT_STEPS_PER_TICK,
	}
