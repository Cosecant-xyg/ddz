extends Button
## 牌谱控制图标。用统一几何绘制替代不同字体的 Unicode 字形。

const UiTheme = preload("res://scripts/ui/ui_theme.gd")

var icon_kind := "next"
var icon_color := Color.BLACK

func configure(kind: String, hint: String) -> void:
	icon_kind = kind
	tooltip_text = hint
	accessibility_description = hint
	text = ""
	icon_color = UiTheme.table_accent_color()
	queue_redraw()

func _draw() -> void:
	var center := size * 0.5
	var half := minf(size.x, size.y) * 0.22
	var stroke := maxf(2.0, minf(size.x, size.y) * 0.055)
	match icon_kind:
		"previous_step":
			_triangle(Vector2(center.x + half * 0.8, center.y - half), Vector2(center.x - half * 0.9, center.y), Vector2(center.x + half * 0.8, center.y + half))
		"next_step":
			_triangle(Vector2(center.x - half * 0.8, center.y - half), Vector2(center.x + half * 0.9, center.y), Vector2(center.x - half * 0.8, center.y + half))
		"previous_round":
			_triangle(Vector2(center.x + half * 0.45, center.y - half), Vector2(center.x - half * 0.95, center.y), Vector2(center.x + half * 0.45, center.y + half))
			draw_line(Vector2(center.x + half * 0.9, center.y - half), Vector2(center.x + half * 0.9, center.y + half), icon_color, stroke, true)
		"next_round":
			_triangle(Vector2(center.x - half * 0.45, center.y - half), Vector2(center.x + half * 0.95, center.y), Vector2(center.x - half * 0.45, center.y + half))
			draw_line(Vector2(center.x - half * 0.9, center.y - half), Vector2(center.x - half * 0.9, center.y + half), icon_color, stroke, true)
		"play":
			_triangle(Vector2(center.x - half * 0.7, center.y - half), Vector2(center.x + half * 0.95, center.y), Vector2(center.x - half * 0.7, center.y + half))
		"pause":
			draw_rect(Rect2(center.x - half * 0.8, center.y - half, stroke * 1.8, half * 2.0), icon_color)
			draw_rect(Rect2(center.x + half * 0.1, center.y - half, stroke * 1.8, half * 2.0), icon_color)
		"close":
			draw_line(center - Vector2(half, half), center + Vector2(half, half), icon_color, stroke, true)
			draw_line(center + Vector2(half, -half), center + Vector2(-half, half), icon_color, stroke, true)

func _triangle(a: Vector2, b: Vector2, c: Vector2) -> void:
	draw_colored_polygon(PackedVector2Array([a, b, c]), icon_color)
