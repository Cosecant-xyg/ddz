extends RefCounted
## 动作入口纯路由测试：只验证动作分类，不触碰 Room 或服务器状态。

const ActionEntry = preload("res://scripts/server/action_entry.gd")


static func title() -> String:
	return "服务器动作入口路由"


static func run(t) -> bool:
	_special_routes(t)
	_room_actions(t)
	_normalization(t)
	return true


static func _special_routes(t) -> void:
	t.eq(ActionEntry.route("escapeClose"), ActionEntry.ROUTE_ROOM_EVENT, "关闭浮层路由到房间事件")
	t.eq(ActionEntry.route("toggleAutoPlay"), ActionEntry.ROUTE_AUTO_PLAY, "托管开关路由到托管入口")
	t.eq(ActionEntry.route("toggleKeepAutoPlay"), ActionEntry.ROUTE_KEEP_AUTO_PLAY, "保留托管开关路由到保留托管入口")
	t.eq(ActionEntry.route("recommend"), ActionEntry.ROUTE_HINT, "兼容动作 recommend 路由到提示入口")
	t.eq(ActionEntry.route("archives"), ActionEntry.ROUTE_ARCHIVES, "归档查询路由到只读归档入口")


static func _room_actions(t) -> void:
	for action in ["play", "pass", "chat", "bid", "start", "unknown"]:
		t.eq(ActionEntry.route(action), ActionEntry.ROUTE_ROOM_ACTION, "%s 交给 Room 动作处理器" % action)


static func _normalization(t) -> void:
	t.eq(ActionEntry.normalize("  play  "), "play", "动作名去除前后空格")
	t.eq(ActionEntry.normalize(null), "", "空动作归一化为空字符串")
	t.eq(ActionEntry.route("  toggleAutoPlay  "), ActionEntry.ROUTE_AUTO_PLAY, "分类前统一去除空格")