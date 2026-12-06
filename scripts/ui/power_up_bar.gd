# power_up_bar.gd -- the hint power-ups row inside a mini-game (G3 hint store).
#
# Power-ups are inventory items (data/items.json, kind "powerup") bought on the
# menu's Store page. A mini-game panel makes one bar with the ids it supports
# and a callback that applies one:
#   _power_ups = PowerUpBar.new([PowerUpBar.FIFTY, PowerUpBar.FRIEND], _use_power_up)
#   func _use_power_up(id: String) -> bool   # true = it did something
# The item is only spent when the callback returns true, so a tap that can't
# help never costs anything. Each power-up can be used once per game: call
# reset() when a new game opens. Buttons only show for power-ups the player
# owns (or already used this game), so the bar is empty until they buy some.
extends HBoxContainer

const FIFTY := "pu_fifty"
const FRIEND := "pu_friend"
const LETTER := "pu_letter"
const HEART := "pu_heart"
## Short button labels; the Store page shows the full names.
const SHORT_LABELS := {FIFTY: "50:50", FRIEND: "Friend", LETTER: "Letter", HEART: "+Heart"}

var _apply: Callable
var _used: Dictionary = {}     # id -> true, used this game
var _buttons: Dictionary = {}  # id -> Button

func _init(ids: Array, apply: Callable) -> void:
	_apply = apply
	add_theme_constant_override("separation", 3)
	alignment = BoxContainer.ALIGNMENT_END
	for id: String in ids:
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(0, 22)
		b.tooltip_text = Economy.item_name(id)
		UIThemeApplier.apply_button_theme(b, "secondary")
		b.add_theme_font_size_override("font_size", UIThemeApplier.FONT_SIZE_XS)
		b.pressed.connect(_on_pressed.bind(id))
		add_child(b)
		_buttons[id] = b

func _ready() -> void:
	GameState.inventory_changed.connect(refresh)
	refresh()

## New game: every power-up can be used again.
func reset() -> void:
	_used.clear()
	refresh()

func refresh() -> void:
	var any: bool = false
	for id: String in _buttons:
		var b: Button = _buttons[id]
		var have: int = GameState.get_item_count(id)
		b.visible = have > 0 or _used.has(id)
		b.disabled = _used.has(id) or have <= 0
		b.text = "%s ✓" % SHORT_LABELS[id] if _used.has(id) else "%s x%d" % [SHORT_LABELS[id], have]
		any = any or b.visible
	visible = any

func _on_pressed(id: String) -> void:
	if _used.has(id) or GameState.get_item_count(id) <= 0:
		return
	if not bool(_apply.call(id)):
		UIFx.shake(_buttons[id], 3.0)  # nothing to do right now; nothing spent
		return
	_used[id] = true
	GameState.remove_item(id)
	GameState.save_game()
	AudioManager.play_sfx("menu_click")
	refresh()
