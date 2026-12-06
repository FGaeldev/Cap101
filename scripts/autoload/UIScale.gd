# UIScale.gd -- the player's UI size setting, saved in user://settings.cfg (a
# setting of the device, not of a save file).
#
# NATIVE_VALUE is the option that shows the UI at its authored size (the 640x360
# layout). Full-screen panels (the menus, the newspaper, full-screen mini-games)
# need all of that height, so they never go above it: while one is open, `factor`
# is capped at PANEL_MAX_FACTOR. The largest option still enlarges the HUD,
# dialogue and the panels docked at the bottom.
#
# Scales every Control through Window.content_scale_factor, so anchors, popups
# and input mapping keep working. That factor scales the 2D world too, so Game.gd
# divides the camera zoom by the same amount: the world stays the same size on
# screen. Code that sets the camera zoom has to divide by `factor` as well.
extends Node

## Emits factors, not option values.
signal changed(previous: float, current: float)

## 1x was dropped in v1.2 (G1 UI pass): half-size text can't be read on a phone.
## A saved 1.0 falls back to NATIVE_VALUE.
const OPTIONS: Array[float] = [1.5, 2.0, 2.5]
const NATIVE_VALUE: float = 2.0
## Full-screen panels are laid out for the native 360 px of height; any larger
## and their bottom rows go off a phone screen.
const PANEL_MAX_FACTOR: float = 1.0
const SETTINGS_PATH := "user://settings.cfg"
const SECTION := "ui"
const KEY := "scale"

## The chosen option.
var value: float = NATIVE_VALUE
## True while a full-screen panel is open (see _panel_is_open).
var _panel_open: bool = false
## What the authored layout is multiplied by right now.
var factor: float:
	get:
		var f: float = value / NATIVE_VALUE
		return minf(f, PANEL_MAX_FACTOR) if _panel_open else f

func _ready() -> void:
	# Menus pause the tree; the cap must still lift when they close.
	process_mode = Node.PROCESS_MODE_ALWAYS
	var config := ConfigFile.new()
	if config.load(SETTINGS_PATH) == OK:
		var saved: float = config.get_value(SECTION, KEY, NATIVE_VALUE)
		if OPTIONS.has(saved):
			value = saved
	get_window().content_scale_factor = factor

func _process(_delta: float) -> void:
	_set_panel_open(_panel_is_open())

func _panel_is_open() -> bool:
	return BookUI.visible or DialogueUI.is_fullscreen_active()

## Call just before opening a full-screen panel, so it lays out at the capped
## size on its first frame (_process would only catch it a frame later).
func panel_opening() -> void:
	_set_panel_open(true)

func _set_panel_open(open: bool) -> void:
	if open == _panel_open:
		return
	var previous: float = factor
	_panel_open = open
	if factor != previous:
		get_window().content_scale_factor = factor
		changed.emit(previous, factor)

func set_value(new_value: float) -> void:
	if new_value == value or not OPTIONS.has(new_value):
		return
	var previous: float = factor
	value = new_value
	get_window().content_scale_factor = factor
	var config := ConfigFile.new()
	config.load(SETTINGS_PATH)  # keeps other keys; a missing file is fine
	config.set_value(SECTION, KEY, value)
	config.save(SETTINGS_PATH)
	changed.emit(previous, factor)
