extends RefCounted
## 房间作用域。作用域决定对局是否可以进入牌室数据。

const STANDALONE := "standalone"
const ANONYMOUS := "anonymous"
const HOUSE := "house"


static func is_valid(scope: String) -> bool:
	return scope in [STANDALONE, ANONYMOUS, HOUSE]


static func records_to_house(scope: String, player_ids: Array) -> bool:
	return scope == HOUSE and player_ids.size() >= 2


static func label(scope: String) -> String:
	match scope:
		STANDALONE:
			return "独立模式"
		ANONYMOUS:
			return "匿名房间"
		HOUSE:
			return "牌室房间"
	return "未知模式"
