extends RefCounted
## 魔女牌型特效纯逻辑：皮肤识别、动作去重签名、帧表与动画轨迹计算。
## 不持有节点，供牌桌特效控制器、头像与无头测试共用。

const SIGN_TEXTURE_PATH := "res://art/asset/Sign/dizhu.png"
const FLY_TEXTURE_PATH := "res://art/hero/Demon Princess/fly.png"
const ROCKET_TEXTURE_PATH := "res://art/hero/Demon Princess/rocket.png"

const EFFECT_FLY := "fly"
const EFFECT_ROCKET := "rocket"

const EFFECT_CONFIG: Dictionary = {
	"fly": {
		"path": FLY_TEXTURE_PATH,
		"columns": 5,
		"rows": 5,
		"frames": 25,
		"frameSize": Vector2(256.0, 256.0),
		"fps": 22.0,
	},
	"rocket": {
		"path": ROCKET_TEXTURE_PATH,
		"columns": 8,
		"rows": 8,
		"frames": 64,
		"frameSize": Vector2(256.0, 256.0),
		"fps": 28.0,
	},
}


static func is_demon_princess(player) -> bool:
	if typeof(player) != TYPE_DICTIONARY:
		return false
	var data: Dictionary = player
	if data.has("isDemonPrincess"):
		return bool(data.get("isDemonPrincess", false))
	for key in ["skin", "skinId", "skin_id", "avatarSkin", "selectedSkin"]:
		if not data.has(key):
			continue
		var raw = data.get(key)
		if raw == null:
			continue
		var skin := str(raw).strip_edges()
		if skin.is_empty():
			continue
		return _is_witch_skin_name(skin)
	# 当前版本还没有正式皮肤字段，房主默认使用魔女皮肤。
	return bool(data.get("isHost", false))


static func _is_witch_skin_name(raw: String) -> bool:
	var normalized := raw.to_lower().strip_edges()
	for token in [" ", "_", "-", "/", "\\"]:
		normalized = normalized.replace(token, "")
	return normalized.contains("demonprincess") \
		or normalized == "witch" \
		or normalized == "魔女" \
		or normalized.contains("魔女")


static func action_token(state: Dictionary) -> String:
	var action = state.get("lastAction")
	if typeof(action) != TYPE_DICTIONARY:
		return ""
	var data: Dictionary = action
	var seq := int(data.get("seq", state.get("lastActionSeq", 0)))
	var action_type := str(data.get("type", ""))
	if seq <= 0 and action_type.is_empty():
		return ""
	var combo = state.get("currentCombo")
	var combo_key := ""
	var combo_type := ""
	if typeof(combo) == TYPE_DICTIONARY:
		var combo_data: Dictionary = combo
		combo_key = str(combo_data.get("key", ""))
		combo_type = str(combo_data.get("type", ""))
	return "room:%s|round:%s|seq:%s|type:%s|seat:%s|combo:%s:%s" % [
		str(state.get("roomCode", "")),
		str(state.get("round", "")),
		str(seq),
		action_type,
		str(data.get("seat", "")),
		combo_type,
		combo_key,
	]


static func effect_for_state(state: Dictionary) -> Dictionary:
	var action = state.get("lastAction")
	if typeof(action) != TYPE_DICTIONARY:
		return {}
	var action_data: Dictionary = action
	if str(action_data.get("type", "")) != "play":
		return {}
	var combo = state.get("currentCombo")
	if typeof(combo) != TYPE_DICTIONARY:
		return {}
	var combo_data: Dictionary = combo
	var effect := ""
	var combo_type := str(combo_data.get("type", ""))
	if combo_type == "plane":
		effect = EFFECT_FLY
	elif combo_type == "bomb" and str(combo_data.get("bombKind", "")) == "king":
		effect = EFFECT_ROCKET
	if effect.is_empty():
		return {}
	var actor_seat := int(action_data.get("seat", -1))
	var actor: Dictionary = {}
	var players = state.get("players", [])
	if typeof(players) == TYPE_ARRAY:
		for item in players:
			if typeof(item) == TYPE_DICTIONARY and int(item.get("seat", -1)) == actor_seat:
				actor = item
				break
	if actor.is_empty() or not is_demon_princess(actor):
		return {}
	var config: Dictionary = EFFECT_CONFIG.get(effect, {})
	return {
		"effect": effect,
		"token": action_token(state),
		"seat": actor_seat,
		"comboType": combo_type,
		"comboKey": str(combo_data.get("key", "")),
		"texturePath": str(config.get("path", "")),
		"frames": int(config.get("frames", 0)),
		"fps": float(config.get("fps", 0.0)),
	}


static func effect_config(effect: String) -> Dictionary:
	if not EFFECT_CONFIG.has(effect):
		return {}
	return EFFECT_CONFIG[effect]


static func frame_region_for(effect: String, frame: int) -> Rect2:
	var config := effect_config(effect)
	if config.is_empty():
		return Rect2()
	var columns := maxi(1, int(config.get("columns", 1)))
	var frames := maxi(1, int(config.get("frames", 1)))
	var frame_size: Vector2 = config.get("frameSize", Vector2.ZERO)
	var safe_frame := clampi(frame, 0, frames - 1)
	return Rect2(
		Vector2(float(safe_frame % columns) * frame_size.x, float(int(safe_frame / columns)) * frame_size.y),
		frame_size
	)


static func duration_for(effect: String) -> float:
	var config := effect_config(effect)
	var fps := float(config.get("fps", 0.0))
	if fps <= 0.0:
		return 0.0
	return float(config.get("frames", 0)) / fps


static func fly_geometry(felt_rect: Rect2, area_size: Vector2) -> Dictionary:
	if area_size.x <= 1.0 or area_size.y <= 1.0:
		return { "size": Vector2.ZERO, "start": Vector2.ZERO, "end": Vector2.ZERO, "arc": 0.0 }
	var sprite_size := clampf(minf(area_size.x * 0.11, area_size.y * 0.20), 96.0, 136.0)
	var half := sprite_size * 0.5
	var min_x := half + 6.0
	var max_x := maxf(min_x, area_size.x - half - 6.0)
	var y := clampf(felt_rect.position.y - sprite_size * 0.62, half + 6.0, maxf(half + 6.0, area_size.y - half - 6.0))
	var start_x := clampf(felt_rect.position.x - sprite_size * 0.25, min_x, max_x)
	var end_x := clampf(felt_rect.end.x + sprite_size * 0.25, start_x, max_x)
	# 空间不足时保证仍然是从左向右飞过出牌区上方。
	if end_x - start_x < sprite_size * 0.8:
		start_x = maxf(min_x, felt_rect.position.x)
		end_x = minf(max_x, felt_rect.end.x)
	var arc := clampf(minf(sprite_size * 0.20, y - 12.0), 0.0, 26.0)
	return {
		"size": Vector2(sprite_size, sprite_size),
		"start": Vector2(start_x, y) - Vector2(sprite_size, sprite_size) * 0.5,
		"end": Vector2(end_x, y) - Vector2(sprite_size, sprite_size) * 0.5,
		"arc": arc,
	}


static func rocket_geometry(felt_rect: Rect2, area_size: Vector2) -> Dictionary:
	if area_size.x <= 1.0 or area_size.y <= 1.0:
		return { "rect": Rect2(), "size": Vector2.ZERO }
	var sprite_size := clampf(minf(area_size.x * 0.16, area_size.y * 0.34), 136.0, 190.0)
	var gap := 14.0
	var max_x := maxf(6.0, area_size.x - sprite_size - 6.0)
	var x := clampf(felt_rect.position.x - sprite_size - gap, 6.0, max_x)
	var max_y := maxf(6.0, area_size.y - sprite_size - 6.0)
	var center_y := felt_rect.position.y + felt_rect.size.y * 0.5
	var y := clampf(center_y - sprite_size * 0.5, 6.0, max_y)
	return {
		"rect": Rect2(x, y, sprite_size, sprite_size),
		"size": Vector2(sprite_size, sprite_size),
	}
