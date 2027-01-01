extends RefCounted
## 自己在牌桌上的头像偏好。自动模式保留房主的默认魔女造型。

const AUTO := "auto"
const PROFILE := "profile"
const WITCH := "witch"
const MODES := [AUTO, PROFILE, WITCH]


static func uses_witch(mode: String, is_host: bool, has_profile: bool) -> bool:
	return mode == WITCH or (mode == AUTO and is_host and not has_profile)
