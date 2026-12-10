# DialogueRoot.gd — full-width bottom dialogue UI with portrait above the panel.
# Keep a minimum panel height for the speaker, prompt, and three choice rows.
extends Control

const MIN_CHOICE_HEIGHT: float = 24.0
const CHOICE_SEPARATION: float = 3.0
const PANEL_VERTICAL_MARGINS: float = 6.0
const COLUMN_SEPARATION: float = 2.0
const LAYOUT_SEPARATION: float = 6.0

@onready var layout: VBoxContainer = $Layout
@onready var portrait_row: HBoxContainer = $Layout/PortraitRow
@onready var portrait: TextureRect = $Layout/PortraitRow/Portrait
@onready var left_spacer: Control = $Layout/PortraitRow/LeftSpacer
@onready var right_spacer: Control = $Layout/PortraitRow/RightSpacer
@onready var dialogue_panel: PanelContainer = $Layout/DialoguePanel
@onready var dialogue_box: PanelContainer = $Layout/DialoguePanel/Margin/TextColumn/DialogueBox
@onready var choice_box: PanelContainer = $Layout/DialoguePanel/Margin/TextColumn/ChoiceBox

func _ready() -> void:
	dialogue_panel.add_theme_stylebox_override("panel", UIThemeApplier.make_dialogue_style())
	DialogueUI.register_root(self)
	visible = false
	portrait.visible = false
	portrait_row.visible = false
	_fit_to_content()
	_let_taps_through(layout)

## Only the text and the choices take taps. Everything else around them lets a
## tap reach DialogueBox._unhandled_input, like a tap on the rest of the screen.
func _let_taps_through(node: Control) -> void:
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in node.get_children():
		if child is Control and child != dialogue_box and child != choice_box:
			_let_taps_through(child)

func show_box() -> void:
	if not visible:
		UIFx.pop_in(dialogue_panel, Vector2(0.5, 1.0))  # grows up from the bottom edge
	visible = true
	refresh_layout()

## Recalculate panel height after dialogue text or choice visibility changes.
func refresh_layout() -> void:
	_settle_layout()

## Autowrap Labels/Buttons report min height for their CURRENT width, and that
## width (and the re-measured min height) only updates after container sorts
## run on later frames. One pass reads stale ~1px widths and inflates height
## (2000px+ with 3 choices). Re-fit across a few frames until stable.
## Token cancels an older settle loop when a newer refresh starts.
var _settle_token: int = 0
const SETTLE_FRAMES: int = 3

func _settle_layout() -> void:
	_settle_token += 1
	var token := _settle_token
	# Hide the transient stale-width frames; restored once measurements settle.
	modulate.a = 0.0
	_fit_to_content()
	for i in SETTLE_FRAMES:
		await get_tree().process_frame
		if not is_inside_tree():
			return
		if token != _settle_token:
			return # newer settle owns modulate restore
		_fit_to_content()
	modulate.a = 1.0

func hide_box() -> void:
	visible = false

## Keep full viewport width; calculate bottom-anchored height from content and a three-choice minimum.
func _fit_to_content() -> void:
	if not is_node_ready():
		return

	# Measure the visible children actually rendered in TextColumn. NPC action
	# menus are inserted dynamically, so measuring only DialogueBox/ChoiceBox
	# misses their minimum height and can leave the panel/root at stale sizes.
	var column_height := 0.0
	for child in $Layout/DialoguePanel/Margin/TextColumn.get_children():
		if child is Control and child.visible:
			column_height += child.get_combined_minimum_size().y

	var visible_controls := 0
	for child in $Layout/DialoguePanel/Margin/TextColumn.get_children():
		if child is Control and child.visible:
			visible_controls += 1
	if visible_controls > 1:
		column_height += COLUMN_SEPARATION * float(visible_controls - 1)

	# Include the PanelContainer/MarginContainer theme margins in measured height.
	var panel_style := dialogue_panel.get_theme_stylebox("panel")
	var panel_vertical_margins := panel_style.get_minimum_size().y if panel_style else 0.0
	var margin_container := $Layout/DialoguePanel/Margin as MarginContainer
	var margin_vertical := float(margin_container.get_theme_constant("margin_top")) + float(margin_container.get_theme_constant("margin_bottom"))
	var panel_height := column_height + panel_vertical_margins + margin_vertical

	# Portrait occupies its own row only when actual portrait art exists.
	var portrait_height := portrait_row.get_combined_minimum_size().y if portrait_row.visible else 0.0
	var required_height := portrait_height + panel_height
	if portrait_row.visible:
		required_height += LAYOUT_SEPARATION

	# Safety clamp: never let stale-width measurements push the panel past the
	# viewport (it was reaching 2000px+ for one frame before widths settled).
	var max_height := get_viewport_rect().size.y
	if required_height > max_height:
		required_height = max_height
		panel_height = max(0.0, required_height - (portrait_height + (LAYOUT_SEPARATION if portrait_row.visible else 0.0)))

	# Explicitly size the bottom-anchored root and its panel. Never let the
	# full-rect VBoxContainer or a hidden/expand child dictate viewport height.
	dialogue_panel.custom_minimum_size.y = panel_height
	custom_minimum_size.y = required_height
	offset_top = -required_height
	# Setting offsets that are already 0 doesn't shrink Layout after a stale
	# frame stretched it (it kept ~3500 px and drew the choices off-screen), so
	# give it this root's size outright, deferred so the engine doesn't warn
	# about sizing an anchored node; that also puts its offsets back to 0.
	layout.offset_top = 0.0
	layout.offset_bottom = 0.0
	layout.set_deferred("position", Vector2.ZERO)
	layout.set_deferred("size", size)

## Hide portrait when speaker has no portrait; otherwise align by speaker role.
func set_portrait(tex: Texture2D, speaker: String) -> void:
	portrait.texture = tex
	portrait.visible = tex != null
	# Hide entire row when portrait art is absent; hidden TextureRect alone can
	# still leave container sizing artifacts on some viewport/layout states.
	portrait_row.visible = tex != null
	if tex != null:
		var is_player := speaker.strip_edges().to_lower() in ["player", "[player]"]
		left_spacer.visible = not is_player
		right_spacer.visible = is_player
	refresh_layout()
