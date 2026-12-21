extends RefCounted
## 房主头像动作状态机测试：动作单次播放、帧区域、悬停优先级与回到 idle。

const AvatarAnimation = preload("res://scripts/ui/avatar_animation.gd")


static func title() -> String:
	return "房主动作动画状态机"


static func run(t) -> bool:
	_clip_catalog(t)
	_frame_regions(t)
	_play_once(t)
	_hover_priority(t)
	_timeout(t)
	return true


static func _clip_catalog(t) -> void:
	t.eq(AvatarAnimation.has_clip("idle"), true, "支持 idle")
	t.eq(AvatarAnimation.has_clip("act1"), true, "支持 act1")
	t.eq(AvatarAnimation.has_clip("act2"), true, "支持 act2")
	t.eq(AvatarAnimation.has_clip("over"), true, "支持 over")
	t.eq(AvatarAnimation.has_clip("come"), true, "支持 come")
	t.eq(AvatarAnimation.has_clip("no"), true, "支持 no")
	t.eq(AvatarAnimation.has_clip("dance"), false, "未知动作被拒绝")
	t.eq(AvatarAnimation.frame_count_for("act1"), 64, "8x8 动作共 64 帧")
	t.eq(AvatarAnimation.frame_count_for("over"), 64, "over 共 64 帧")
	t.eq(AvatarAnimation.frame_count_for("come"), 25, "come 共 25 帧")
	t.eq(AvatarAnimation.frame_count_for("no"), 25, "no 共 25 帧")
	t.eq(AvatarAnimation.texture_path_for("act1"), "res://art/hero/Demon Princess/act1.png", "动作贴图路径正确")
	t.eq(AvatarAnimation.texture_path_for("unknown"), "", "未知动作无贴图路径")
	var animation := AvatarAnimation.new()
	t.eq(animation.is_idle(), true, "初始为空闲")
	t.eq(animation.play("unknown", true), false, "拒绝播放未知动作")
	t.eq(animation.is_idle(), true, "拒绝未知动作后仍空闲")


static func _frame_regions(t) -> void:
	t.eq(AvatarAnimation.frame_region_for("act1", 0), Rect2(0, 0, 256, 256), "8x8 首帧区域")
	t.eq(AvatarAnimation.frame_region_for("act1", 63), Rect2(1792, 1792, 256, 256), "8x8 末帧区域")
	t.eq(AvatarAnimation.frame_region_for("come", 0), Rect2(0, 0, 256, 256), "5x5 首帧区域")
	t.eq(AvatarAnimation.frame_region_for("come", 24), Rect2(1024, 1024, 256, 256), "5x5 末帧区域")
	t.eq(AvatarAnimation.frame_region_for("idle", 0), Rect2(0, 0, 1024, 1024), "静态 idle 区域")
	t.eq(AvatarAnimation.frame_region_for("unknown", 0), Rect2(), "未知动作区域为空")


static func _play_once(t) -> void:
	var animation := AvatarAnimation.new()
	t.eq(animation.play("come", true), true, "可播放 come")
	t.eq(animation.get_clip(), "come", "当前动作记录为 come")
	t.eq(animation.is_playing(), true, "播放时标记为播放中")
	t.eq(animation.play("come", false), false, "同一动作默认不重播")
	for _index in 3:
		animation.tick(1.0 / AvatarAnimation.FPS)
	t.eq(animation.get_frame(), 3, "25 FPS 按帧推进")
	var play_again := animation.play("come", true)
	t.eq(play_again, true, "强制播放返回已重新开始")
	t.eq(animation.get_frame(), 0, "强制播放可重新计时")
	animation.tick(25.0 / AvatarAnimation.FPS + 0.01)
	t.eq(animation.get_clip(), "idle", "come 播放一次后回到 idle")
	t.eq(animation.is_playing(), false, "动作结束停止播放")
	t.eq(animation.get_frame(), 0, "回到 idle 后帧归零")


static func _hover_priority(t) -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 12345
	var animation := AvatarAnimation.new()
	t.eq(animation.play_hover(random), true, "空闲时可触发随机悬停动作")
	var first_clip := animation.get_clip()
	t.eq(first_clip == "act1" or first_clip == "act2", true, "悬停随机动作属于 act1/act2")
	t.eq(animation.play_hover(random), false, "播放中不被新的悬停覆盖")
	animation.reset()
	t.eq(animation.play_hover(null), false, "无随机源时不触发悬停")
	t.eq(animation.play("over", true), true, "可播放 over")
	t.eq(animation.play_hover(random), false, "出牌动作播放中不被悬停覆盖")
	var finished := AvatarAnimation.new()
	finished.play("no", true)
	finished.tick(25.0 / AvatarAnimation.FPS + 0.01)
	t.eq(finished.is_idle(), true, "no 结束后恢复空闲")


static func _timeout(t) -> void:
	var animation := AvatarAnimation.new()
	animation.play("over", true)
	animation.tick(3.0)
	t.eq(animation.is_idle(), true, "约 3 秒后强制动作回到 idle")
	t.eq(animation.get_clip(), "idle", "强制动作超时后 clip 为 idle")
	var idle_tick := animation.tick(1.0)
	t.eq(idle_tick, false, "idle 不产生帧推进")