# puzzle_panel.gd — shared MCQ presentation panel, two independent callers.
#
# MODE_SINGLE: examinable_object.gd's world-object fill-blank puzzle
# (word_id vs distractor word_ids, local on_solve callback). Pre-existing,
# unchanged behavior — do not alter open_single()/_on_choice()'s contract,
# examinable_object.gd depends on it exactly as before.
#
# MODE_CHALLENGE: Comp_Dialogue.gd's challenge_gate line type (TDD §5) via
# DialogueUI.challenge_gate_entered(challenge_id) (TDD §6.5). New — this is
# the "puzzle_panel wiring" Roadmap Phase A item. Pulls question/choices
# straight from ChallengeManager.challenges (mcq only; fill_blank challenge
# data exists in the schema but has no renderer here yet — TDD §6.5 backlog).
# Resolution goes through ChallengeManager.attempt(), which already owns
# first_try tracking, reward granting, and the fail-twice Dictionary-open
# rule — this panel never touches GameState directly, only reads/renders.
# Comp_Dialogue.gd resumes the suspended dialogue itself by listening to
# ChallengeManager.challenge_passed — this panel doesn't call back into it.
extends CanvasLayer

@onready var panel:              PanelContainer = $Panel
@onready var vbox:               VBoxContainer  = $Panel/VBox
@onready var sentence_box:       PanelContainer = $Panel/VBox/SentenceBox
@onready var sentence_label:     Label          = $Panel/VBox/SentenceBox/SentenceLabel
@onready var choices_box:        HBoxContainer  = $Panel/VBox/ChoicesBox
@onready var feedback_label:     Label          = $Panel/VBox/FeedbackLabel
@onready var hint_label:         Label          = $Panel/VBox/HintLabel
@onready var hint_feedback_label: Label         = $Panel/VBox/HintFeedbackLabel
@onready var hint_button:        Button         = $Panel/VBox/HintButton

var close_button: Button   # built at runtime in _apply_style, no scene node for it (see there)

enum Mode { SINGLE, CHALLENGE }

var _choice_btns: Array   = []
var _mode: int            = Mode.SINGLE
var _correct_id: String   = ""   # MODE_SINGLE: word_id
var _correct_index: int   = -1   # MODE_CHALLENGE: choice index
var _active_challenge_id: String = ""
var _on_solve_callback    = null
var _showing_feedback: bool = false
var _single_ids: Array    = []   # MODE_SINGLE: word_ids in current DISPLAY order (reshuffled per wrong try)
var _order: Array         = []   # MODE_CHALLENGE: display slot -> original choice index (reshuffled per wrong try)
var _removed: Array       = []   # MODE_CHALLENGE: ORIGINAL indices eliminated by Rose Hint Tokens

const CORRECT_TEXT := "Insakto"

func _ready() -> void:
	add_to_group("puzzle_panel")
	visible = false
	for btn in choices_box.get_children():
		_choice_btns.append(btn)
	_apply_style()
	hint_button.pressed.connect(_on_hint_button_pressed)
	HelpButton.pin(panel, "puzzle")
	# Register-on-ready, call-through-autoload (TDD §2 pattern) — this panel
	# is the "whatever owns puzzle_panel" the challenge_gate doc comment in
	# Comp_Dialogue.gd points at.
	DialogueUI.challenge_gate_entered.connect(_on_challenge_gate_entered)

# --- MODE_SINGLE: examinable_object.gd's fill-blank flow (unchanged) ---

func open_single(
	template: String,
	answer_id: String,
	distractor_ids: Array,
	on_solve: Callable
) -> void:
	_mode              = Mode.SINGLE
	_correct_id        = answer_id
	_on_solve_callback = on_solve
	_showing_feedback  = false
	hint_feedback_label.visible = false
	hint_button.visible = false
	hint_label.visible = true
	close_button.visible = false

	sentence_box.visible = true
	sentence_label.text = template.replace("___", "[ _______ ]")

	_single_ids = [answer_id] + distractor_ids
	_single_ids.shuffle()
	_layout_single_choices()

	visible = true

## Renders _single_ids onto the choice buttons in order. Handlers bind the
## word_id (not the slot), so reshuffling never changes what a tap means.
func _layout_single_choices() -> void:
	for i in range(_choice_btns.size()):
		var btn: Button = _choice_btns[i]
		_disconnect_choice_handlers(btn)
		if i >= _single_ids.size():
			btn.visible = false
			continue
		btn.text     = WordBank.get_word(_single_ids[i]).get("akeanon", "???")
		btn.visible  = true
		btn.disabled = false
		btn.set_meta("removed", false)
		_reset_btn(btn)
		btn.pressed.connect(_on_choice.bind(_single_ids[i], btn))

func _on_choice(word_id: String, btn: Button) -> void:
	if _showing_feedback: return
	GameState.adjust_mastery(_correct_id, 1 if word_id == _correct_id else -1)

	if word_id == _correct_id:
		_show_correct_feedback(btn)
	else:
		_show_wrong_feedback(btn, "")
		await get_tree().create_timer(0.4).timeout
		_single_ids.shuffle()   # new positions every try -- no memorizing slots
		_layout_single_choices()

# --- MODE_CHALLENGE: ChallengeManager-driven mcq gate ---

func _on_challenge_gate_entered(challenge_id: String) -> void:
	open_challenge(challenge_id)

func open_challenge(challenge_id: String) -> void:
	var data: Dictionary = ChallengeManager.challenges.get(challenge_id, {})
	if data.is_empty():
		push_error("puzzle_panel: unknown challenge_id '%s'" % challenge_id)
		return

	_mode = Mode.CHALLENGE
	_active_challenge_id = challenge_id
	_correct_index = data.get("correct_index", -1)
	_on_solve_callback = null
	_showing_feedback = false
	hint_feedback_label.visible = false
	hint_feedback_label.text = ""
	hint_label.visible = false   # static "Pilia ro kueang!" prompt is SINGLE-mode only
	close_button.visible = false

	sentence_box.visible = true
	sentence_label.text = data.get("question", "")

	var choices: Array = data.get("choices", [])
	_order = range(choices.size())
	_order.shuffle()
	_removed.clear()
	_layout_challenge_choices()

	_refresh_hint_button()
	visible = true

## Renders _order onto the choice buttons. Handlers bind the ORIGINAL choice
## index, so ChallengeManager.attempt()/correct_index stay valid after any
## reshuffle. Hint-removed choices stay removed (tracked by original index).
func _layout_challenge_choices() -> void:
	var choices: Array = ChallengeManager.challenges.get(_active_challenge_id, {}).get("choices", [])
	for i in range(_choice_btns.size()):
		var btn: Button = _choice_btns[i]
		_disconnect_choice_handlers(btn)
		if i >= _order.size():
			btn.visible = false
			continue
		var orig: int = _order[i]
		var is_removed: bool = _removed.has(orig)
		btn.text    = choices[orig]
		btn.visible = true
		btn.set_meta("removed", is_removed)
		_reset_btn(btn)
		btn.disabled = is_removed
		if is_removed:
			_apply_removed_style(btn)
		btn.pressed.connect(_on_challenge_choice.bind(orig, btn))

func _on_challenge_choice(idx: int, btn: Button) -> void:
	if _showing_feedback: return
	var result: Dictionary = ChallengeManager.attempt(_active_challenge_id, idx)

	if result.get("correct", false):
		hint_feedback_label.visible = false
		hint_button.visible = false
		_show_correct_feedback(btn)
		return

	_show_wrong_feedback(btn, result.get("hint", ""))
	await get_tree().create_timer(0.4).timeout
	_order.shuffle()   # new positions every try -- no memorizing slots
	_layout_challenge_choices()
	_refresh_hint_button()   # a fail-twice gate opens Dictionary over this panel; button state
							  # still needs to be correct underneath for when the player returns

## Rose Hint Token spend. ChallengeManager owns eligibility (token balance,
## choice-count floor) and picks which index to eliminate — this only
## renders the result. Button visibility is re-checked after every wrong
## answer (_refresh_hint_button) since GameState.rose_hint_tokens can hit 0
## mid-challenge.
func _on_hint_button_pressed() -> void:
	var removed_idx: int = ChallengeManager.remove_wrong_option(_active_challenge_id, _removed)
	if removed_idx == -1:
		return
	if not _removed.has(removed_idx):
		_removed.append(removed_idx)
	var slot: int = _order.find(removed_idx)   # removed_idx is an ORIGINAL index
	if slot != -1 and slot < _choice_btns.size():
		var btn: Button = _choice_btns[slot]
		btn.set_meta("removed", true)
		btn.disabled = true
		_apply_removed_style(btn)
	_refresh_hint_button()

func _refresh_hint_button() -> void:
	# Hidden once nothing is left to eliminate, so a press never wastes a token.
	hint_button.visible = _mode == Mode.CHALLENGE \
			and ChallengeManager.can_remove_wrong_option(_active_challenge_id, _removed)
	hint_button.text = "Use Rose Hint Token (%d)" % GameState.rose_hint_tokens

# --- Shared feedback rendering ---

func _show_correct_feedback(btn: Button) -> void:
	_flash_btn(btn, UIThemeApplier.COLOR_SUCCESS)
	UIFx.correct(btn)
	_show_congrats_popup(CORRECT_TEXT)
	for b in _choice_btns:
		# Ignore taps rather than disable: a disabled button is drawn faded,
		# which would hide the green flash.
		b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_showing_feedback = true
	close_button.visible = true   # player closes manually now, no auto-hide timer

## hint_text: "" in MODE_SINGLE (no per-attempt hint data there), populated
## from ChallengeManager.attempt()'s hint_on_wrong in MODE_CHALLENGE.
func _show_wrong_feedback(btn: Button, hint_text: String) -> void:
	_flash_btn(btn, UIThemeApplier.COLOR_ERROR)
	UIFx.wrong(btn)
	if not hint_text.is_empty():
		hint_feedback_label.text = hint_text
		hint_feedback_label.visible = true

## small celebratory popup, built at runtime 
func _show_congrats_popup(text: String) -> void:
	var center := CenterContainer.new()
	center.position = panel.position
	center.size = panel.size
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE   # don't eat clicks meant for choice buttons underneath
	add_child(center)

	var popup := PanelContainer.new()
	popup.add_theme_stylebox_override("panel", UIThemeApplier.make_panel_style(16))
	popup.modulate.a = 0.0
	center.add_child(popup)

	var lbl := Label.new()
	lbl.text = "★ %s ★" % text
	lbl.add_theme_color_override("font_color", UIThemeApplier.COLOR_SUCCESS)
	lbl.add_theme_font_size_override("font_size", UIThemeApplier.FONT_SIZE_XXL)
	UIThemeApplier.apply_display_font(lbl)
	popup.add_child(lbl)

	var tw := create_tween()
	tw.tween_property(popup, "modulate:a", 1.0, 0.15)
	tw.tween_interval(1.6)
	tw.tween_property(popup, "modulate:a", 0.0, 0.3)
	tw.tween_callback(center.queue_free)   # frees wrapper + popup + label together

func _disconnect_choice_handlers(btn: Button) -> void:
	if btn.pressed.is_connected(_on_choice):
		btn.pressed.disconnect(_on_choice)
	if btn.pressed.is_connected(_on_challenge_choice):
		btn.pressed.disconnect(_on_challenge_choice)

## Replaces the old _process() timer auto-hide. Player closes manually now.
## Only does anything once _showing_feedback is true (i.e. after a correct
## answer put the button up) -- ignore stray presses otherwise.
func _on_close_button_pressed() -> void:
	if not _showing_feedback: return
	_showing_feedback = false
	close_button.visible = false
	visible = false
	if _mode == Mode.SINGLE and _on_solve_callback:
		_on_solve_callback.call()
	# MODE_CHALLENGE: no local callback needed -- ChallengeManager's
	# challenge_passed signal already resumed the suspended
	# DialogueComponent (Comp_Dialogue.gd::_on_challenge_passed).

# tint only, texture never touches. modulate w/ half alpha = color shows thru
# without swapping button's normal look. (prior version swapped stylebox to
# a panel texture here -- that was the bug, button skin changed on answer.)
func _flash_btn(btn: Button, color: Color) -> void:
	btn.modulate = Color(color.r, color.g, color.b, 0.5)
	btn.add_theme_color_override("font_color_disabled", UIThemeApplier.TEXT_DEFAULT)

## Distinct from _flash_btn — a removed (hint-token-eliminated) choice needs
## to stay visually "gone", not flash red/green like an answered choice.
## same tint-only approach, dimmed via TEXT_DISABLED at half alpha.
func _apply_removed_style(btn: Button) -> void:
	var c: Color = UIThemeApplier.TEXT_DISABLED
	btn.modulate = Color(c.r, c.g, c.b, 0.5)
	btn.add_theme_color_override("font_color_disabled", UIThemeApplier.TEXT_DEFAULT)

func _reset_btn(btn: Button) -> void:
	btn.modulate = Color.WHITE  # clear flash/removed tint from _flash_btn / _apply_removed_style
	btn.mouse_filter = Control.MOUSE_FILTER_STOP  # undo the feedback lock
	UIThemeApplier.apply_button_theme(btn, "primary")

func _apply_style() -> void:
	panel.custom_minimum_size = Vector2(340, 0)
	panel.set_anchors_preset(Control.PRESET_CENTER)

	# Was: panel.tres (never existed in repo) -> flat StyleBoxFlat fallback,
	# so this always rendered as a flat rounded-rect, not book chrome.
	# Now uses puzzel.png, the dedicated main-panel art (not the generic
	# placeholder make_panel_style() still uses for SentenceBox below).
	panel.add_theme_stylebox_override("panel", UIThemeApplier.make_puzzle_panel_style())

	hint_label.add_theme_color_override("font_color", UIThemeApplier.TEXT_DEFAULT)
	hint_label.add_theme_font_size_override("font_size", UIThemeApplier.FONT_SIZE_L)
	hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	# Nested sub-panel — smaller content_margin (8) so the inset doesn't
	# double up against the outer panel's own 14px margin.
	sentence_box.add_theme_stylebox_override("panel", UIThemeApplier.make_panel_style(8))
	sentence_label.add_theme_color_override("font_color", UIThemeApplier.TEXT_DEFAULT)
	sentence_label.add_theme_font_size_override("font_size", UIThemeApplier.FONT_SIZE_L)
	sentence_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sentence_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	choices_box.alignment = BoxContainer.ALIGNMENT_CENTER
	for btn in _choice_btns:
		btn.custom_minimum_size = Vector2(96, 34)
		btn.add_theme_font_size_override("font_size", UIThemeApplier.FONT_SIZE_M)

	feedback_label.visible = false   # feedback moved to congrats popup + button tint, label unused now

	hint_feedback_label.add_theme_color_override("font_color", UIThemeApplier.TEXT_EMPHASIS)
	hint_feedback_label.add_theme_font_size_override("font_size", UIThemeApplier.FONT_SIZE_S)
	hint_feedback_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint_feedback_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	UIThemeApplier.apply_button_theme(hint_button, "secondary")
	hint_button.add_theme_font_size_override("font_size", UIThemeApplier.FONT_SIZE_S)

	# close_button: no scene node for this (added after original .tscn was
	# built), so it's created here at runtime and appended to the same VBox
	# -- same "no new .tscn" approach as _show_congrats_popup. Hidden by
	# default, only shown after a correct answer (_show_correct_feedback).
	close_button = Button.new()
	close_button.text = "Close"
	close_button.visible = false
	UIThemeApplier.apply_button_theme(close_button, "confirm")
	close_button.add_theme_font_size_override("font_size", UIThemeApplier.FONT_SIZE_M)
	close_button.pressed.connect(_on_close_button_pressed)
	vbox.add_child(close_button)
