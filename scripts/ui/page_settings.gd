extends Control

const InstructionsPanel := preload("res://scripts/ui/instructions_panel.gd")
const SkillTestPanel := preload("res://scripts/ui/skill_test_panel.gd")

@onready var master_volume_label: Label = $Scroll/VBoxContainer/MasterVolumeLabel
@onready var volume_slider: HSlider = $Scroll/VBoxContainer/MasterVolumeSlider
@onready var music_label: Label = $Scroll/VBoxContainer/MusicLabel
@onready var music_slider: HSlider = $Scroll/VBoxContainer/MusicSlider
@onready var sfx_label: Label = $Scroll/VBoxContainer/SFXLabel
@onready var sfx_slider: HSlider = $Scroll/VBoxContainer/SFXSlider
@onready var ui_scale_label: Label = $Scroll/VBoxContainer/UIScaleLabel
@onready var ui_scale_row: HBoxContainer = $Scroll/VBoxContainer/UIScaleRow
@onready var accessibility_label: Label = $Scroll/VBoxContainer/AccessibilityLabel
@onready var color_blind_label: Label = $Scroll/VBoxContainer/ColorBlindLabel
@onready var color_blind_hint: Label = $Scroll/VBoxContainer/ColorBlindHint
@onready var color_blind_toggle: CheckButton = $Scroll/VBoxContainer/ColorBlindToggle
## The "Help" button (built in code, first row): opens the instructions.
var instructions_btn: Button
## "Akeanon test & results" (v1.2, G2): the pre/post test scores and Send results.
var study_btn: Button
@onready var dev_mode_label: Label = $Scroll/VBoxContainer/DevModeLabel
@onready var dev_mode_toggle: CheckButton = $Scroll/VBoxContainer/DevModeToggle
@onready var quit_btn: Button = $Scroll/VBoxContainer/QuitBtn

func _ready() -> void:
	for lbl in [master_volume_label, music_label, sfx_label, ui_scale_label, color_blind_label, dev_mode_label]:
		lbl.add_theme_color_override("font_color", UIThemeApplier.TEXT_DEFAULT)
		lbl.add_theme_font_size_override("font_size", UIThemeApplier.FONT_SIZE_M)
	# Section heading: display face, so it doesn't read as one more setting.
	accessibility_label.add_theme_color_override("font_color", UIThemeApplier.TEXT_EMPHASIS)
	accessibility_label.add_theme_font_size_override("font_size", UIThemeApplier.FONT_SIZE_XL)
	UIThemeApplier.apply_display_font(accessibility_label)
	# Each switch on its label's row (it sat alone on the next row, far right).
	_pair_with_label(color_blind_label, color_blind_toggle)
	_pair_with_label(dev_mode_label, dev_mode_toggle)
	dev_mode_label.get_parent().visible = GameState.dev_tools_allowed()
	color_blind_hint.add_theme_color_override("font_color", UIThemeApplier.TEXT_DISABLED)
	color_blind_hint.add_theme_font_size_override("font_size", UIThemeApplier.FONT_SIZE_XS)
	color_blind_toggle.toggled.connect(Accessibility.set_color_blind)
	# Subtitle under "UI Scale" (was a tutorial pop-up that covered this page).
	var scale_hint := Label.new()
	scale_hint.text = "Makes text and buttons bigger or smaller. Full-screen menus stop at 2x."
	scale_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	scale_hint.add_theme_color_override("font_color", UIThemeApplier.TEXT_DISABLED)
	scale_hint.add_theme_font_size_override("font_size", UIThemeApplier.FONT_SIZE_XS)
	ui_scale_label.add_sibling(scale_hint)

	# Start from the saved volumes (AudioManager loads them at boot).
	volume_slider.set_value_no_signal(_bus_percent("Master"))
	music_slider.set_value_no_signal(_bus_percent(AudioManager.MUSIC_BUS))
	sfx_slider.set_value_no_signal(_bus_percent(AudioManager.SFX_BUS))
	volume_slider.value_changed.connect(_on_volume_changed)
	music_slider.value_changed.connect(func(v: float): AudioManager.set_music_volume(v / 100.0))
	sfx_slider.value_changed.connect(func(v: float): AudioManager.set_sfx_volume(v / 100.0))
	_build_voice_row()
	dev_mode_toggle.toggled.connect(_on_dev_mode_toggled)
	_build_ui_scale_row()
	UIThemeApplier.apply_button_theme(quit_btn, "danger")
	quit_btn.pressed.connect(func(): BookUI.confirm_exit_to_menu())
	_build_instructions_button()
	_build_study_button()


## BookUI pages are instantiated once and toggled via .visible on every
## subsequent open (TDD §8 page pattern) — _ready() never runs again after
## the first open. dev_mode lives on GameState (saved in settings.cfg), not on this
## page — re-sync the checkbox to it every time Settings opens so it can
## never drift stale from whatever Journal's dev page is actually reading.
##
## Quit button lives here again (moved back from BookUI's tab bar) — hidden
## when opened from MainMenu itself, same guard BookUI.open() used to apply
## to the tab-bar button (no active session there, nothing sane to return to).
func refresh() -> void:
	dev_mode_toggle.set_pressed_no_signal(GameState.dev_mode)
	color_blind_toggle.set_pressed_no_signal(Accessibility.color_blind)
	# Read the buses, not this page's last values: the book and the separated
	# menus each have their own copy of this page.
	volume_slider.set_value_no_signal(_bus_percent("Master"))
	music_slider.set_value_no_signal(_bus_percent(AudioManager.MUSIC_BUS))
	sfx_slider.set_value_no_signal(_bus_percent(AudioManager.SFX_BUS))
	for i in UIScale.OPTIONS.size():
		ui_scale_row.get_child(i).set_pressed_no_signal(UIScale.OPTIONS[i] == UIScale.value)
	if _movement_row:
		for btn: Button in _movement_row.get_children():
			btn.set_pressed_no_signal(btn.get_meta("kind") == Accessibility.movement_controls)
	# separated menus: Exit to menu lives on the pause menu instead.
	quit_btn.visible = not BookUI.is_main_menu_context() and not BookUI.separate_menus
	# separated menus: Help is on the pause menu (and the main menu has its own).
	instructions_btn.visible = not BookUI.separate_menus
	# Needs a loaded game: hidden on the main menu.
	study_btn.visible = not BookUI.is_main_menu_context()

func _on_volume_changed(value: float) -> void:
	AudioManager.set_master_volume(value / 100.0)

## Dev-only: flips GameState.dev_mode, which shows/hides BookUI's Dev tab
## (warp + cutscene menu, page_dev.gd) immediately via refresh_dev_tab().
func _on_dev_mode_toggled(enabled: bool) -> void:
	GameState.set_dev_mode(enabled)
	BookUI.refresh_dev_tab()
	GameState.set_flag("story_done_papa_jobert_scene1")
	GameState.set_flag("seen_chapter1_scene1")
	GameState.set_flag("story_done_lola_jonabel_scene1")

## First row of Settings, so the how-to-play help is easy to find mid-game.
func _build_instructions_button() -> void:
	var btn := Button.new()
	btn.text = "Help"
	instructions_btn = btn
	UIThemeApplier.apply_button_theme(btn, "primary")
	btn.pressed.connect(func():
		AudioManager.play_sfx("menu_click")
		InstructionsPanel.open(get_tree())
	)
	var rows: Node = quit_btn.get_parent()
	rows.add_child(btn)
	rows.move_child(btn, 0)

## Right under Help (or first, when Help is on the pause menu).
func _build_study_button() -> void:
	study_btn = Button.new()
	study_btn.text = "Akeanon test & results"
	UIThemeApplier.apply_button_theme(study_btn, "primary")
	study_btn.pressed.connect(func():
		AudioManager.play_sfx("menu_click")
		SkillTestPanel.open(get_tree(), "results")
	)
	var rows: Node = quit_btn.get_parent()
	rows.add_child(study_btn)
	rows.move_child(study_btn, instructions_btn.get_index() + 1)

## One radio button per UIScale option. Applies on press.
func _build_ui_scale_row() -> void:
	var group := ButtonGroup.new()
	for option: float in UIScale.OPTIONS:
		var btn := Button.new()
		btn.text = "%sx" % String.num(option).trim_suffix(".0")
		btn.toggle_mode = true
		btn.button_group = group
		btn.custom_minimum_size = Vector2(36, 24)
		UIThemeApplier.apply_button_theme(btn, "primary")
		btn.add_theme_font_size_override("font_size", UIThemeApplier.FONT_SIZE_S)
		btn.pressed.connect(UIScale.set_value.bind(option))
		ui_scale_row.add_child(btn)

var _movement_row: HBoxContainer = null

## "Movement controls": joystick or D-pad (Accessibility, shown by the HUD).
## Placed right under the UI scale row.
func _build_movement_row() -> void:
	var rows: Node = ui_scale_row.get_parent()
	var label := Label.new()
	label.text = "Movement controls"
	label.add_theme_color_override("font_color", UIThemeApplier.TEXT_DEFAULT)
	label.add_theme_font_size_override("font_size", UIThemeApplier.FONT_SIZE_M)
	_movement_row = HBoxContainer.new()
	_movement_row.add_theme_constant_override("separation", ui_scale_row.get_theme_constant("separation"))
	var group := ButtonGroup.new()
	for kind: String in Accessibility.MOVEMENT_OPTIONS:
		var btn := Button.new()
		btn.text = Accessibility.MOVEMENT_OPTIONS[kind]
		btn.toggle_mode = true
		btn.button_group = group
		btn.set_meta("kind", kind)
		btn.custom_minimum_size = Vector2(72, 24)
		UIThemeApplier.apply_button_theme(btn, "primary")
		btn.add_theme_font_size_override("font_size", UIThemeApplier.FONT_SIZE_S)
		btn.button_pressed = kind == Accessibility.movement_controls
		btn.pressed.connect(func():
			AudioManager.play_sfx("menu_click")
			Accessibility.set_movement_controls(kind))
		_movement_row.add_child(btn)
	var at := ui_scale_row.get_index() + 1
	rows.add_child(label)
	rows.move_child(label, at)
	rows.add_child(_movement_row)
	rows.move_child(_movement_row, at + 1)

## Moves `label` and `toggle` into one row: label on the left, switch on the right.
func _pair_with_label(label: Label, toggle: CheckButton) -> void:
	var rows: Node = label.get_parent()
	var row := HBoxContainer.new()
	rows.add_child(row)
	rows.move_child(row, label.get_index())
	label.reparent(row)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	toggle.reparent(row)

## "Voice" label + slider under Sound Effects, copied from the SFX row so it
## matches without touching page_settings.tscn.
func _build_voice_row() -> void:
	var voice_label := sfx_label.duplicate() as Label
	voice_label.name = "VoiceLabel"
	voice_label.text = "Voice"
	var voice_slider := sfx_slider.duplicate() as HSlider
	voice_slider.name = "VoiceSlider"
	sfx_slider.add_sibling(voice_label)
	voice_label.add_sibling(voice_slider)
	voice_slider.set_value_no_signal(_bus_percent(AudioManager.VOICE_BUS))
	voice_slider.value_changed.connect(func(v: float): AudioManager.set_voice_volume(v / 100.0))

## A bus's volume as the sliders' 0-100.
func _bus_percent(bus_name: String) -> float:
	return AudioManager.get_volume(bus_name) * 100.0
