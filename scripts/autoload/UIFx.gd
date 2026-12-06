# UIFx.gd -- small feedback animations for the whole UI (G1 UI pass, v1.2).
#
#   * Every Button squashes when pressed and springs back (hover lift too, on
#     devices with a mouse). Wired automatically as buttons enter the tree;
#     opt a button out with btn.set_meta(UIFx.NO_FX, true).
#   * pop_in(panel)       -- panel fades and grows in when it opens.
#   * correct(control)    -- green pop + chime for a right answer.
#   * wrong(control)      -- shake + red flash + low tone for a wrong answer.
#   * bump(control)       -- quick pop when a HUD value changes.
#   * count_up(label,...) -- number rolls from the old value to the new one.
#   * confetti(pos)       -- a burst in the colors of Aklan (flag gold, flag
#                            red, mangrove green, pina ivory).
#
# Everything only touches scale, modulate and (for the shake) position, and
# puts them back, so layouts and existing scripts are not disturbed. Tweens
# keep running while the tree is paused (the menus pause it).
extends Node

const NO_FX := "ui_fx_off"

const PRESS_SCALE := 0.93
const HOVER_SCALE := 1.04
const PRESS_TIME := 0.06
const RELEASE_TIME := 0.18

const POP_FROM := 0.94
const POP_TIME := 0.18

## Colors of Aklan, for the confetti.
const AKLAN_GOLD := Color("ffbb34")
const AKLAN_RED := Color("c8102e")
const MANGROVE_GREEN := Color("2e7d4f")
const PINA_IVORY := Color("f4ecd8")

var _hover_enabled: bool = false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Touch screens fire mouse_entered on tap and may never fire exited.
	_hover_enabled = not DisplayServer.is_touchscreen_available()
	get_tree().node_added.connect(_on_node_added)

func _on_node_added(node: Node) -> void:
	if node is BaseButton:
		_wire_button.call_deferred(node)

func _wire_button(btn: BaseButton) -> void:
	if not is_instance_valid(btn) or btn.has_meta("_ui_fx_wired"):
		return
	btn.set_meta("_ui_fx_wired", true)
	btn.button_down.connect(_on_button_scale.bind(btn, PRESS_SCALE, PRESS_TIME))
	btn.button_up.connect(_on_button_scale.bind(btn, 1.0, RELEASE_TIME))
	if _hover_enabled:
		btn.mouse_entered.connect(func():
			if not btn.disabled:
				_on_button_scale(btn, HOVER_SCALE, RELEASE_TIME))
		btn.mouse_exited.connect(_on_button_scale.bind(btn, 1.0, RELEASE_TIME))

func _on_button_scale(btn: BaseButton, target: float, time: float) -> void:
	if not is_instance_valid(btn) or btn.has_meta(NO_FX) or not btn.is_inside_tree():
		return
	if target != 1.0 and btn.disabled:
		return
	# The tutorial's pulse owns the scale of the button it highlights.
	if TutorialManager.get("_highlighted") == btn:
		return
	btn.pivot_offset = btn.size / 2.0
	var tw := _tween(btn, "_ui_fx_scale")
	tw.tween_property(btn, "scale", Vector2.ONE * target, time) \
			.set_trans(Tween.TRANS_BACK if target >= 1.0 else Tween.TRANS_QUAD) \
			.set_ease(Tween.EASE_OUT)

## Fades and grows `panel` in. `pivot` is a fraction of its size: (0.5, 0.5)
## grows from the middle, (0.5, 1) up from the bottom edge (dialogue box).
func pop_in(panel: Control, pivot: Vector2 = Vector2(0.5, 0.5)) -> void:
	if not is_instance_valid(panel):
		return
	panel.modulate.a = 0.0
	panel.scale = Vector2.ONE * POP_FROM
	# Size is only right after the panel's first layout pass.
	await get_tree().process_frame
	if not is_instance_valid(panel):
		return
	panel.pivot_offset = panel.size * pivot
	var tw := _tween(panel, "_ui_fx_pop")
	tw.set_parallel(true)
	tw.tween_property(panel, "modulate:a", 1.0, POP_TIME * 0.7)
	tw.tween_property(panel, "scale", Vector2.ONE, POP_TIME) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

## Right answer: pops `control`, flashes it green, plays the chime.
func correct(control: CanvasItem, sound: bool = true) -> void:
	if sound:
		AudioManager.play_sfx("correct")
	if not is_instance_valid(control):
		return
	_flash(control, Accessibility.success_color())
	if control is Control:
		var c := control as Control
		c.pivot_offset = c.size / 2.0
		var tw := _tween(c, "_ui_fx_scale")
		tw.tween_property(c, "scale", Vector2.ONE * 1.12, 0.08).set_ease(Tween.EASE_OUT)
		tw.tween_property(c, "scale", Vector2.ONE, 0.22) \
				.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

## Wrong answer: shakes `control` sideways, flashes it red, plays a low tone.
func wrong(control: CanvasItem, sound: bool = true) -> void:
	if sound:
		AudioManager.play_sfx("wrong")
	if not is_instance_valid(control):
		return
	_flash(control, Accessibility.error_color())
	if control is Control:
		shake(control as Control)

## Sideways shake that ends exactly where it started.
func shake(c: Control, strength: float = 5.0) -> void:
	if not is_instance_valid(c):
		return
	var base: Vector2 = c.get_meta("_ui_fx_base") if c.has_meta("_ui_fx_base") else c.position
	c.set_meta("_ui_fx_base", base)
	var tw := _tween(c, "_ui_fx_shake")
	for dx in [strength, -strength, strength * 0.6, -strength * 0.6, 0.0]:
		tw.tween_property(c, "position", base + Vector2(dx, 0), 0.045)
	tw.finished.connect(func():
		if is_instance_valid(c):
			c.remove_meta("_ui_fx_base"))

## Quick pop (HUD wallet, a toast arriving).
func bump(c: Control, amount: float = 1.15) -> void:
	if not is_instance_valid(c):
		return
	c.pivot_offset = c.size / 2.0
	var tw := _tween(c, "_ui_fx_scale")
	tw.tween_property(c, "scale", Vector2.ONE * amount, 0.08).set_ease(Tween.EASE_OUT)
	tw.tween_property(c, "scale", Vector2.ONE, 0.25) \
			.set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)

## Rolls `label` from `from` to `to`, showing each step with `fmt` ("₱%d").
func count_up(label: Label, from: int, to: int, fmt: String = "%d", time: float = 0.5) -> void:
	if not is_instance_valid(label):
		return
	var tw := _tween(label, "_ui_fx_count")
	tw.tween_method(func(v: float):
		if is_instance_valid(label):
			label.text = fmt % roundi(v), float(from), float(to), time) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

## Confetti burst at `global_pos` (screen coordinates), above every UI layer.
func confetti(global_pos: Vector2, amount: int = 40) -> void:
	var layer := CanvasLayer.new()
	layer.layer = 120
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)
	for color: Color in [AKLAN_GOLD, AKLAN_RED, MANGROVE_GREEN, PINA_IVORY]:
		var p := CPUParticles2D.new()
		p.position = global_pos
		p.one_shot = true
		p.explosiveness = 0.95
		p.amount = maxi(amount / 4, 4)
		p.lifetime = 1.1
		p.direction = Vector2.UP
		p.spread = 70.0
		p.initial_velocity_min = 90.0
		p.initial_velocity_max = 190.0
		p.gravity = Vector2(0, 320)
		p.angular_velocity_min = -360.0
		p.angular_velocity_max = 360.0
		p.scale_amount_min = 2.0
		p.scale_amount_max = 3.5
		p.color = color
		layer.add_child(p)
		p.emitting = true
	get_tree().create_timer(1.4, true, false, true).timeout.connect(layer.queue_free)

## Tints `control` toward `color` and back.
func _flash(control: CanvasItem, color: Color) -> void:
	# Back to the tint it had before (icons are tinted through self_modulate).
	var base: Color = control.get_meta("_ui_fx_tint") if control.has_meta("_ui_fx_tint") else control.self_modulate
	control.set_meta("_ui_fx_tint", base)
	var tw := _tween(control, "_ui_fx_flash")
	tw.tween_property(control, "self_modulate", base * Color(1, 1, 1).lerp(color, 0.55), 0.06)
	tw.tween_property(control, "self_modulate", base, 0.35)
	tw.finished.connect(func():
		if is_instance_valid(control):
			control.remove_meta("_ui_fx_tint"))

## One running tween per (node, slot): a new one replaces the old.
func _tween(node: Node, slot: String) -> Tween:
	var old: Variant = node.get_meta(slot) if node.has_meta(slot) else null
	if old is Tween and (old as Tween).is_valid():
		(old as Tween).kill()
	var tw := node.create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	node.set_meta(slot, tw)
	return tw
