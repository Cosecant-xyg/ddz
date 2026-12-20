extends RefCounted
## 背景花絮纯模型：只生成随机形状与计算某个时刻的姿态，不依赖场景节点。
## 想调整花絮的尺寸、颜色、飘落速度和淡出窗口，优先改这里。

## 淡粉、柔粉、粉白、暖白；每次随机抽取一种。
const COLOR_PALETTE := [
	Color(1.0, 0.78, 0.86, 1.0),
	Color(1.0, 0.86, 0.91, 1.0),
	Color(1.0, 0.92, 0.95, 1.0),
	Color(0.99, 0.97, 0.94, 1.0),
]


static func make_petal(rng: RandomNumberGenerator, field_size: Vector2, index: int) -> Dictionary:
	var safe_size := Vector2(maxf(field_size.x, 160.0), maxf(field_size.y, 120.0))
	var size_scale := clampf(minf(safe_size.x / 1280.0, safe_size.y / 800.0), 0.7, 1.55)
	var length := maxf(12.0, rng.randf_range(15.0, 38.0) * size_scale)
	# 宽度始终远小于长度，保证每一条都是长条花絮而不是圆瓣。
	var width := length / rng.randf_range(5.2, 9.4)
	var duration := clampf(safe_size.y / 62.0, 8.0, 17.0) * rng.randf_range(0.86, 1.18)
	var fade_start := rng.randf_range(0.54, 0.63)
	var fade_end := rng.randf_range(0.78, 0.84)
	var start_x := rng.randf_range(-0.02, 1.02) * safe_size.x
	var start_y := rng.randf_range(-0.09, 0.02) * safe_size.y
	return {
		"index": index,
		"length": length,
		"width": width,
		"curvature": rng.randf_range(-0.62, 0.62),
		"shapePower": rng.randf_range(1.15, 2.75),
		"color": COLOR_PALETTE[rng.randi_range(0, COLOR_PALETTE.size() - 1)],
		"alpha": rng.randf_range(0.56, 0.82),
		"duration": duration,
		"startX": start_x,
		"startY": start_y,
		"dropDistance": rng.randf_range(0.36, 0.58) * safe_size.y,
		"driftX": rng.randf_range(-0.10, 0.10) * safe_size.x,
		"swayAmplitude": rng.randf_range(10.0, 30.0) * size_scale,
		"swayFrequency": rng.randf_range(0.34, 0.58),
		"phase": rng.randf_range(0.0, TAU),
		"rotation": rng.randf_range(-0.78, 0.78),
		"rotationSpeed": rng.randf_range(-0.24, 0.24),
		"rotationWobble": rng.randf_range(0.08, 0.22),
		"fadeStart": fade_start,
		"fadeEnd": maxf(fade_end, fade_start + 0.15),
	}


static func pose_at(petal: Dictionary, field_size: Vector2, elapsed: float) -> Dictionary:
	var duration := maxf(float(petal.get("duration", 1.0)), 0.001)
	var progress := clampf(elapsed / duration, 0.0, 1.0)
	var phase := float(petal.get("phase", 0.0))
	var sway_frequency := float(petal.get("swayFrequency", 0.45))
	var sway_amplitude := float(petal.get("swayAmplitude", 0.0))
	# 下落采用轻微加速的缓动，横向叠加缓慢摆幅和少量风漂移。
	var fall_progress := progress * (0.94 + 0.06 * progress)
	var settle := 0.58 + 0.42 * sin(PI * progress)
	var sway := sin(TAU * sway_frequency * elapsed + phase) * sway_amplitude * settle
	var x := float(petal.get("startX", field_size.x * 0.5)) \
		+ float(petal.get("driftX", 0.0)) * progress + sway
	var y := float(petal.get("startY", -20.0)) \
		+ float(petal.get("dropDistance", field_size.y * 0.42)) * fall_progress
	var start_alpha := float(petal.get("alpha", 0.72))
	var fade_start := float(petal.get("fadeStart", 0.58))
	var fade_end := maxf(float(petal.get("fadeEnd", 0.82)), fade_start + 0.01)
	var alpha := start_alpha
	if progress > fade_start:
		var fade_progress := clampf((progress - fade_start) / (fade_end - fade_start), 0.0, 1.0)
		alpha = start_alpha * pow(1.0 - fade_progress, 1.35)
	var rotation := float(petal.get("rotation", 0.0)) \
		+ float(petal.get("rotationSpeed", 0.0)) * elapsed \
		+ sin(TAU * sway_frequency * elapsed + phase + PI * 0.5) \
			* float(petal.get("rotationWobble", 0.12))
	return {
		"position": Vector2(x, y),
		"rotation": rotation,
		"alpha": clampf(alpha, 0.0, 1.0),
		"color": petal.get("color", Color.WHITE),
	}
