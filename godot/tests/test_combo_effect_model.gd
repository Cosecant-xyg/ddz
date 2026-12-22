extends RefCounted
## 魔女牌型特效纯逻辑测试：皮肤判定、牌型映射、帧表和飞行/火箭几何。

const ComboEffectModel = preload("res://scripts/ui/combo_effect_model.gd")


static func title() -> String:
	return "魔女牌型特效模型"


static func run(t) -> bool:
	_skin_detection(t)
	_effect_mapping(t)
	_frames_and_duration(t)
	_geometry(t)
	return true


static func _skin_detection(t) -> void:
	t.eq(ComboEffectModel.is_demon_princess({ "isDemonPrincess": true }), true,
		"显式魔女标记优先识别")
	t.eq(ComboEffectModel.is_demon_princess({ "isDemonPrincess": false, "isHost": true }), false,
		"显式非魔女标记优先于房主回退")
	t.eq(ComboEffectModel.is_demon_princess({ "skin": "Demon Princess" }), true,
		"皮肤名称 Demon Princess 识别为魔女")
	t.eq(ComboEffectModel.is_demon_princess({ "skinId": "witch" }), true,
		"skinId witch 识别为魔女")
	t.eq(ComboEffectModel.is_demon_princess({ "avatarSkin": "魔女" }), true,
		"中文皮肤名魔女可识别")
	t.eq(ComboEffectModel.is_demon_princess({ "skin": "farmer", "isHost": true }), false,
		"明确非魔女皮肤时不回退房主身份")
	t.eq(ComboEffectModel.is_demon_princess({ "isHost": true }), false,
		"未携带头像字段的旧状态不会仅凭房主身份变成魔女")
	t.eq(ComboEffectModel.is_demon_princess({}), false, "普通玩家不是魔女")
	t.eq(ComboEffectModel.is_demon_princess(null), false, "空玩家不会误判为魔女")


static func _base_state(combo: Dictionary, actor_seat: int = 1, actor_host: bool = true, seq: int = 4) -> Dictionary:
	return {
		"roomCode": "FX123",
		"round": 2,
		"lastActionSeq": seq,
		"lastAction": { "seq": seq, "type": "play", "seat": actor_seat, "round": 2 },
		"currentCombo": combo,
		"players": [
			{ "seat": 0, "isHost": false, "isDemonPrincess": false },
			{ "seat": 1, "isHost": actor_host, "isDemonPrincess": actor_host },
			{ "seat": 2, "isHost": false, "isDemonPrincess": false },
		],
	}


static func _effect_mapping(t) -> void:
	var plane := _base_state({ "type": "plane", "key": "plane:2:single:4", "a": 2 })
	t.eq(ComboEffectModel.effect_for_state(plane).get("effect", ""), "fly",
		"魔女打出飞机触发飞行动画")
	var rocket := _base_state({ "type": "bomb", "bombKind": "king", "key": "king:3:2" })
	t.eq(ComboEffectModel.effect_for_state(rocket).get("effect", ""), "rocket",
		"魔女打出王炸触发火箭动画")
	var default_avatar_plane := _base_state({ "type": "plane", "key": "plane:2:none:4" })
	default_avatar_plane["players"][1]["isDemonPrincess"] = false
	t.eq(ComboEffectModel.effect_for_state(default_avatar_plane).is_empty(), true,
		"房主切换默认头像后飞机不触发飞行动画")
	var default_avatar_rocket := _base_state({ "type": "bomb", "bombKind": "king", "key": "king:3:2" })
	default_avatar_rocket["players"][1]["isDemonPrincess"] = false
	t.eq(ComboEffectModel.effect_for_state(default_avatar_rocket).is_empty(), true,
		"房主切换默认头像后王炸不触发火箭动画")
	var star := _base_state({ "type": "bomb", "bombKind": "star", "key": "star:4:3" })
	t.eq(ComboEffectModel.effect_for_state(star).is_empty(), true,
		"星炸不触发火箭动画")
	var pair := _base_state({ "type": "pair", "key": "pair:3" })
	t.eq(ComboEffectModel.effect_for_state(pair).is_empty(), true,
		"普通牌型不触发牌型动画")
	var non_witch := _base_state({ "type": "plane", "key": "plane:2:none:4" }, 2, false)
	t.eq(ComboEffectModel.effect_for_state(non_witch).is_empty(), true,
		"非魔女打出飞机不触发飞行动画")
	var wrong_actor := _base_state({ "type": "plane", "key": "plane:2:none:4" }, 0, false)
	t.eq(ComboEffectModel.effect_for_state(wrong_actor).is_empty(), true,
		"飞行动画跟实际出牌者而不是固定房主")
	var pass_state := plane.duplicate(true)
	pass_state["lastAction"] = { "seq": 5, "type": "pass", "seat": 1, "round": 2 }
	t.eq(ComboEffectModel.effect_for_state(pass_state).is_empty(), true,
		"不要动作不触发动画")
	t.eq(ComboEffectModel.effect_for_state({}).is_empty(), true, "空状态不触发动画")


static func _frames_and_duration(t) -> void:
	t.eq(ComboEffectModel.frame_region_for("fly", 0), Rect2(0, 0, 256, 256),
		"飞行动画首帧区域正确")
	t.eq(ComboEffectModel.frame_region_for("fly", 24), Rect2(1024, 1024, 256, 256),
		"飞行动画末帧区域正确")
	t.eq(ComboEffectModel.frame_region_for("rocket", 0), Rect2(0, 0, 256, 256),
		"火箭动画首帧区域正确")
	t.eq(ComboEffectModel.frame_region_for("rocket", 63), Rect2(1792, 1792, 256, 256),
		"火箭动画末帧区域正确")
	t.eq(ComboEffectModel.frame_region_for("unknown", 0), Rect2(),
		"未知动画无帧区域")
	t.eq(ComboEffectModel.duration_for("fly") > 0.8 and ComboEffectModel.duration_for("fly") < 1.4, true,
		"飞行动画时长流畅且不拖沓")
	t.eq(ComboEffectModel.duration_for("rocket") > 1.8 and ComboEffectModel.duration_for("rocket") < 2.7, true,
		"火箭动画时长保留完整升空与烟花")
	t.eq(ResourceLoader.exists(ComboEffectModel.SIGN_TEXTURE_PATH), true, "地主标志贴图存在")
	t.eq(ResourceLoader.exists(ComboEffectModel.FLY_TEXTURE_PATH), true, "飞行动画贴图存在")
	t.eq(ResourceLoader.exists(ComboEffectModel.ROCKET_TEXTURE_PATH), true, "火箭动画贴图存在")


static func _geometry(t) -> void:
	var area := Vector2(1100, 700)
	var felt := Rect2(350, 260, 400, 150)
	var fly := ComboEffectModel.fly_geometry(felt, area)
	var fly_size: Vector2 = fly.get("size", Vector2.ZERO)
	var fly_start: Vector2 = fly.get("start", Vector2.ZERO)
	var fly_end: Vector2 = fly.get("end", Vector2.ZERO)
	t.eq(fly_size.x >= 96.0 and fly_size.x <= 136.0, true, "飞行动画尺寸适合牌桌")
	t.eq(fly_end.x > fly_start.x, true, "飞行动画从左向右移动")
	t.eq(fly_start.y + fly_size.y * 0.5 < felt.position.y + 4.0, true,
		"飞行动画位于出牌区上方")
	t.eq(fly_start.x < felt.position.x and fly_end.x + fly_size.x > felt.end.x, true,
		"飞行动画横跨出牌区上方")
	var rocket := ComboEffectModel.rocket_geometry(felt, area)
	var rocket_rect: Rect2 = rocket.get("rect", Rect2())
	t.eq(rocket_rect.size.x >= 136.0 and rocket_rect.size.x <= 190.0, true,
		"火箭动画尺寸适合出牌区左侧")
	t.eq(rocket_rect.end.x <= felt.position.x, true, "火箭动画位于出牌区左侧且不遮挡出牌区")
	t.eq(rocket_rect.position.x >= 0.0 and rocket_rect.end.x <= area.x, true,
		"火箭动画横向保持在牌桌边界内")
	t.eq(rocket_rect.position.y >= 0.0 and rocket_rect.end.y <= area.y, true,
		"火箭动画纵向保持在牌桌边界内")
	var tiny_fly := ComboEffectModel.fly_geometry(Rect2(80, 75, 100, 70), Vector2(260, 180))
	var tiny_size: Vector2 = tiny_fly.get("size", Vector2.ZERO)
	t.eq(tiny_size.x >= 96.0, true, "窄牌桌仍保留可读的动画尺寸")
	var tiny_rocket := ComboEffectModel.rocket_geometry(Rect2(80, 75, 100, 70), Vector2(260, 180))
	var tiny_rect: Rect2 = tiny_rocket.get("rect", Rect2())
	t.eq(tiny_rect.position.x >= 0.0 and tiny_rect.position.y >= 0.0, true,
		"窄牌桌火箭位置不会越出左上边界")
