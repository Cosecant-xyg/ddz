extends RefCounted
## 服务器自动化纯决策测试：可托管座位、超时判定与动作归一化。

const AutomationPlanner = preload("res://scripts/server/automation_planner.gd")


static func title() -> String:
	return "服务器自动化规划器"


static func run(t) -> bool:
	_auto_play_seat(t)
	_should_handle_timeout(t)
	_timeout_action(t)
	_preview_action_plan(t)
	return true


static func _auto_play_seat(t) -> void:
	var auto_playing := {1: true}
	t.eq(
		AutomationPlanner.auto_play_seat("playing", 1, null, [0], {}, auto_playing),
		1,
		"出牌阶段只托管当前行动真人"
	)
	t.eq(
		AutomationPlanner.auto_play_seat("playing", 2, null, [0], {}, auto_playing),
		null,
		"出牌阶段不托管其他座位"
	)
	t.eq(
		AutomationPlanner.auto_play_seat("landlordAssignment", null, 2, [0, 2], {}, {2: true}),
		2,
		"地主指定阶段托管当前待指定座位"
	)
	t.eq(
		AutomationPlanner.auto_play_seat("landlordCardSelection", null, null, [0, 2], {0: 0, 2: 1}, {0: true, 2: true}),
		2,
		"选地主牌阶段跳过多名额已完成的地主"
	)
	t.eq(
		AutomationPlanner.auto_play_seat("firstPlayerSelection", null, null, [0, 2], {}, {2: true}),
		2,
		"首家选择阶段只从托管中的地主里选择"
	)
	t.eq(
		AutomationPlanner.auto_play_seat("bidding", 0, null, [], {}, {0: true}),
		null,
		"叫分阶段不进入出牌托管调度"
	)


static func _should_handle_timeout(t) -> void:
	t.eq(AutomationPlanner.should_handle_timeout("playing", 1, 1, 100, 100), true, "到达截止时间应处理超时")
	t.eq(AutomationPlanner.should_handle_timeout("bidding", 1, 1, 100, 100), false, "非出牌阶段不处理出牌超时")
	t.eq(AutomationPlanner.should_handle_timeout("playing", null, -1, 100, 100), false, "无行动座位时不处理超时")
	t.eq(AutomationPlanner.should_handle_timeout("playing", 1, 0, 100, 100), false, "旧座位计时器不得处理新回合")
	t.eq(AutomationPlanner.should_handle_timeout("playing", 1, 1, 0, 100), false, "未建立截止时间时不处理超时")
	t.eq(AutomationPlanner.should_handle_timeout("playing", 1, 1, 101, 100), false, "截止时间未到时不得提前处理")
	t.eq(AutomationPlanner.should_handle_timeout("playing", 1, 1, 99, 100), true, "已过截止时间仍应补处理超时")


static func _timeout_action(t) -> void:
	var follow := AutomationPlanner.timeout_action({"label": "单张"}, true)
	t.eq(follow["action"], "pass", "跟牌超时即使有牌也自动不要")
	t.eq(follow["reason"], "出牌超时，自动不要", "跟牌超时历史文案保持稳定")
	var lead := AutomationPlanner.timeout_action(null, true)
	t.eq(lead["action"], "play", "领出超时且有合法牌时自动出牌")
	t.eq(lead["reason"], "出牌超时，系统自动出牌", "领出超时历史文案保持稳定")
	t.eq(AutomationPlanner.timeout_action({}, true)["action"], "play", "空桌面牌视为领出")
	var none := AutomationPlanner.timeout_action(null, false)
	t.eq(none["action"], "none", "领出但无合法牌时返回兜底动作")
	t.eq(none["reason"], "", "兜底动作不生成历史文案")


static func _preview_action_plan(t) -> void:
	t.eq(AutomationPlanner.preview_action_plan(null), {"action": "none", "seat": -1}, "空预览归一化为无动作")
	t.eq(AutomationPlanner.preview_action_plan({"action": "unknown", "seat": 2}), {"action": "none", "seat": 2}, "未知预览动作不执行")
	t.eq(
		AutomationPlanner.preview_action_plan({"action": "keepLandlordAssignment", "seat": 1}),
		{"action": "keepLandlordAssignment", "seat": 1},
		"保留地主名额预览保留动作语义"
	)
	t.eq(
		AutomationPlanner.preview_action_plan({"action": "claimGroup", "seat": 2, "groupId": "group-3"}),
		{"action": "claimGroup", "seat": 2, "groupId": "group-3"},
		"选地主牌预览只保留执行必需字段"
	)
	t.eq(
		AutomationPlanner.preview_action_plan({"action": "firstPlayer", "seat": 1, "firstSeat": 1}),
		{"action": "firstPlayer", "seat": 1, "firstSeat": 1},
		"先手预览保留先手座位"
	)
	t.eq(
		AutomationPlanner.preview_action_plan({"action": "play", "seat": 1, "cards": [1]}),
		{"action": "play", "seat": 1},
		"出牌预览只归一化动作和行动座位"
	)
	t.eq(
		AutomationPlanner.preview_action_plan({"action": "pass", "seat": 2}),
		{"action": "pass", "seat": 2},
		"不要预览保留动作和行动座位"
	)
