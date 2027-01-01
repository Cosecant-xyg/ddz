extends RefCounted
## Reveal UI without moving hit targets or delaying visibility changes.

const REVEAL_SECONDS := 0.16


static func reveal(control: Control, previous: Tween = null) -> Tween:
	if previous != null and previous.is_running():
		previous.kill()
	if DisplayServer.get_name() == "headless" or not control.is_visible_in_tree():
		control.modulate.a = 1.0
		return null
	control.modulate.a = 0.48
	var tween := control.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(control, "modulate:a", 1.0, REVEAL_SECONDS)
	return tween
