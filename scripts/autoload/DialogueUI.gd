# DialogueUI.gd
extends Node

signal dialogue_finished
signal challenge_gate_entered(challenge_id: String)

var _current_component = null
var _dialogue_box      = null
var _choice_box        = null
var _root              = null
var _phrase_box        = null   # lazily instantiated phrase_builder panel
var _quiz_box          = null   # lazily instantiated quiz_panel
var _minigame_box      = null   # lazily instantiated minigame panel (one at a time)
var _minigame_type: String = ""   # minigame_type of the live _minigame_box
var _npc_menu: Control = null
var _npc_menu_callback: Callable

const MenuStyle := preload("res://scripts/ui/menus/menu_style.gd")
const PHRASE_BUILDER_SCENE := preload("res://scenes/ui/phrase_builder.tscn")
const QUIZ_PANEL_SCENE := preload("res://scenes/ui/quiz_panel.tscn")
## minigame_type -> panel script. Hardcoded (no dir scan: DirAccess is unreliable
## in exported Android builds, TDD 9.1). New minigame = add one entry here.
const MINIGAME_SCRIPTS := {
	"memory_match": preload("res://scripts/ui/memory_match_panel.gd"),
	"hangman": preload("res://scripts/ui/hangman_panel.gd"),
	"crossword": preload("res://scripts/ui/crossword_panel.gd"),
	"word_search": preload("res://scripts/ui/word_search_panel.gd"),
	"habi_habi": preload("res://scripts/ui/habi_habi_panel.gd"),
	"fishing": preload("res://scripts/ui/fishing_panel.gd"),
	"stall": preload("res://scripts/ui/stall_panel.gd"),
	"plaza_directions": preload("res://scripts/ui/plaza_directions_panel.gd"),
}
const FULLSCREEN_MINIGAMES: Array[String] = ["crossword", "word_search", "habi_habi", "fishing", "plaza_directions"]
const NEWSPAPER_SCRIPT := preload("res://scripts/ui/newspaper_panel.gd")

## Relative chance of each activity when the player asks an NPC to review.
const REVIEW_WEIGHTS := {"quiz": 50, "hangman": 25, "memory_match": 25, "fishing": 25}
## Fewest known words review memory match needs. Pairs scale with the difficulty
## tier (GameState.get_minigame_word_count), limited by the words known.
const REVIEW_MEMORY_MIN_WORDS: int = 4
## Word lengths hangman can show comfortably.
const HANGMAN_MIN_LENGTH: int = 3
const HANGMAN_MAX_LENGTH: int = 12

var _newspaper_box = null   # lazily instantiated newspaper_panel

## Lines shown since the save was loaded, oldest first, for the Conversation
## log (pause menu). [{speaker, text, interaction, when, place}]: text as
## authored so tokens and Akeanon markers resolve when shown; interaction
## numbers each conversation, and when/place are the in-game day, time and
## place it started. Not saved; GameState clears it on load/new game.
const LOG_MAX: int = 200
var conversation_log: Array = []
var _log_interaction: int = 0
## The next line starts a new interaction (set when a conversation ends).
var _log_new: bool = true
var _log_in_cutscene: bool = false

## Adds a line to the log, skipping an exact repeat of the last one (a choice
## line can be shown again as its own prompt). A cutscene is one interaction,
## though each of its dialogue steps ends with hide().
func log_line(speaker: String, text: String) -> void:
	if text.strip_edges().is_empty():
		return
	var in_cutscene: bool = CutsceneManager.is_playing()
	if (_log_new and not in_cutscene) or in_cutscene != _log_in_cutscene or conversation_log.is_empty():
		_log_new = false
		_log_in_cutscene = in_cutscene
		_log_interaction += 1
	elif conversation_log[-1]["speaker"] == speaker and conversation_log[-1]["text"] == text:
		return
	var date: Dictionary = DayNightManager.get_date()
	conversation_log.append({
		"speaker": speaker,
		"text": text,
		"interaction": _log_interaction,
		# "Mon 14 March · 8:10 AM"
		"when": "%s %d %s · %s" % [DayNightManager.WEEKDAY_SHORT[date["weekday"]], date["day"],
				DayNightManager.MONTH_NAMES[date["month"] - 1], DayNightManager.format_clock().split(" ", true, 1)[1]],
		"place": ChapterCard.place_name(GameState.current_level_path),
	})
	if conversation_log.size() > LOG_MAX:
		conversation_log.pop_front()

func register_box(box: Control) -> void:
	_dialogue_box = box

func register_choice_box(box: Control) -> void:
	_choice_box = box

func register_root(root: Control) -> void:
	_root = root

## Display dialogue text.
func show_line(
	speaker: String,
	text: String,
	component,
	portrait_tex
) -> void:
	_current_component = component
	log_line(speaker, text)
	# No music while a conversation is open; hide() brings it back.
	AudioManager.set_music_ducked(true)

	# Restore controls hidden by the NPC menu before rendering the next line.
	if _npc_menu and is_instance_valid(_npc_menu):
		_npc_menu.hide()
	if _dialogue_box:
		_dialogue_box.show()
		_dialogue_box.display(speaker, text)
	# ChoiceBox expands to fill available panel height. Keep it hidden for
	# ordinary lines; show_choices() reveals it only when choices exist.
	if _choice_box:
		_choice_box.hide_choices()
	if _root:
		_root.show_box()
		# Portrait is optional per-NPC art. Missing art hides cleanly.
		_root.set_portrait(portrait_tex, speaker)

func show_choices(choices: Array, component) -> void:
	if _choice_box:
		if choices.is_empty():
			_choice_box.hide_choices()
		else:
			_choice_box.show_choices(choices, component)
	if _root:
		_root.refresh_layout()


## Show the NPC action menu after the NPC script has ruled out a cutscene trigger.
## The callback receives "talk", "review", or "goodbye".
## extras: more actions above Talk, [{"id": choice passed to callback, "label": text}]
## (Pedring's "Buy" at the market).
func show_npc_interaction_menu(npc_display_name: String, callback: Callable, extras: Array = []) -> void:
	TutorialManager.start("npc_menu")
	# Reuse DialogueRoot's existing dialogue panel and theme instead of a separate overlay.
	if _root == null:
		push_error("DialogueUI: no root registered, cannot show NPC interaction menu")
		return
	if _npc_menu == null or not is_instance_valid(_npc_menu):
		_npc_menu = VBoxContainer.new()
		_npc_menu.name = "NPCInteractionMenu"
		_npc_menu.add_theme_constant_override("separation", 6)
		# get_node_or_null() returns Node; declare type explicitly for Godot's static analyzer.
		var text_column: Node = _root.get_node_or_null("Layout/DialoguePanel/Margin/TextColumn")
		if text_column == null:
			push_error("DialogueUI: DialogueRoot text column not found")
			_npc_menu.queue_free()
			_npc_menu = null
			return
		text_column.add_child(_npc_menu)
		_build_npc_interaction_menu()
	_npc_menu_callback = callback
	_set_npc_menu_extras(extras)
	var title := _npc_menu.get_node_or_null("NpcName") as Label
	if title:
		title.text = npc_display_name if not npc_display_name.is_empty() else "NPC"
	_root.show_box()
	# DialogueRoot keeps the last speaker's portrait, so the menu must set its own.
	_root.set_portrait(CharacterRegistry.get_portrait(npc_display_name), npc_display_name)
	if _dialogue_box:
		_dialogue_box.hide()
	if _choice_box:
		_choice_box.hide()
	_npc_menu.show()
	# The menu changes the visible content height after show_box() ran.
	_root.refresh_layout()


## Build actions inside existing DialogueRoot. Styled like the dialogue choice
## list (same button theme, height, spacing) so the menu reads as a normal prompt.
## Talk routes back to the NPC script's story/idle dialogue path.
func _build_npc_interaction_menu() -> void:
	_npc_menu.add_theme_constant_override("separation", 3)

	# Same look as DialogueBox's speaker label.
	var title := Label.new()
	title.name = "NpcName"
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UIThemeApplier.style_speaker_label(title)
	_npc_menu.add_child(title)

	# Extras (Pedring's "Buy") get their own row above the usual three.
	var extras := HBoxContainer.new()
	extras.name = "Extras"
	extras.add_theme_constant_override("separation", 6)
	_npc_menu.add_child(extras)

	# G1 UI pass: one row of three centered buttons instead of three
	# full-width rows with the text on the far left.
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 6)
	_npc_menu.add_child(actions)

	var talk_button := _make_npc_menu_button("Talk", "secondary")
	talk_button.pressed.connect(_on_npc_interaction_choice.bind("talk"))
	actions.add_child(talk_button)

	var review_button := _make_npc_menu_button("Review", "secondary")
	review_button.pressed.connect(_on_npc_interaction_choice.bind("review"))
	actions.add_child(review_button)

	var goodbye_button := _make_npc_menu_button("Goodbye", "secondary")
	goodbye_button.pressed.connect(_on_npc_interaction_choice.bind("goodbye"))
	actions.add_child(goodbye_button)
	# Up beside the name, so it clears the Talk button below.
	HelpButton.pin(_npc_menu, "npc_menu", Vector2(0, -9))


## Equal-width button for a row of the NPC menu: centered text, 24px min height.
func _make_npc_menu_button(label: String, variant: String) -> Button:
	var btn := Button.new()
	btn.text = label
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2(0, 24.0)
	UIThemeApplier.apply_button_theme(btn, variant)
	btn.add_theme_font_size_override("font_size", UIThemeApplier.FONT_SIZE_M)
	return btn


func _on_npc_interaction_choice(choice: String) -> void:
	if _npc_menu and is_instance_valid(_npc_menu):
		_npc_menu.hide()
	if _dialogue_box:
		_dialogue_box.show()
	if _choice_box:
		_choice_box.hide_choices()
	if _root:
		_root.hide_box()
	var callback := _npc_menu_callback
	_npc_menu_callback = Callable()
	if callback.is_valid():
		callback.call(choice)


## NPC menu "Review": rolls between the quiz and the review minigames, falling
## back to the quiz when the player knows too few words for a minigame.
func show_review() -> void:
	var hangman_pool: Array = WordBank.get_known_puzzle_words(HANGMAN_MIN_LENGTH, HANGMAN_MAX_LENGTH)
	var memory_pool: Array = WordBank.top_up_pool([], GameState.word_exposures.size(), true)
	var weights: Dictionary = {"quiz": REVIEW_WEIGHTS["quiz"]}
	if not hangman_pool.is_empty():
		weights["hangman"] = REVIEW_WEIGHTS["hangman"]
	if memory_pool.size() >= REVIEW_MEMORY_MIN_WORDS:
		weights["memory_match"] = REVIEW_WEIGHTS["memory_match"]
		# Fishing for words (fishing_panel.gd) once Chapter 4 has taught it.
		if GameState.get_flag("went_fishing"):
			weights["fishing"] = REVIEW_WEIGHTS["fishing"]

	_current_component = null
	match WordBank._weighted_pick(weights):
		"hangman":
			show_standalone_minigame({"minigame_type": "hangman", "word_pool": hangman_pool}, _on_review_quiz_resolved)
		"memory_match":
			show_standalone_minigame({"minigame_type": "memory_match", "word_pool": memory_pool,
					"pair_count": GameState.get_minigame_word_count()}, _on_review_quiz_resolved)
		"fishing":
			show_standalone_minigame({"minigame_type": "fishing", "word_pool": memory_pool}, _on_review_quiz_resolved)
		_:
			show_review_quiz()


## Shows the daily paper. Lazy-instantiated as a sibling of DialogueRoot.
func show_newspaper() -> void:
	if _root == null:
		push_error("DialogueUI: no root registered, cannot show newspaper")
		return
	if _newspaper_box == null or not is_instance_valid(_newspaper_box):
		_newspaper_box = NEWSPAPER_SCRIPT.new()
		_root.get_parent().add_child(_newspaper_box)
	UIScale.panel_opening()
	_newspaper_box.open()
	UIFx.pop_in(_newspaper_box)
	MenuStyle.style_scrollbars(_newspaper_box)


## Opens the existing dynamic vocabulary quiz as a standalone review session.
## Prefer exposed words; use full word bank only for a brand-new learner.
func show_review_quiz() -> void:
	if _root == null:
		push_error("DialogueUI: no root registered, cannot show review quiz")
		return
	var word_pool: Array = WordBank.practice_words(GameState.word_exposures.keys())
	if word_pool.is_empty():
		word_pool = WordBank.practice_words(WordBank.words.keys())
	var choices: Array = WordBank.practice_words(WordBank.words.keys())
	if word_pool.is_empty() or choices.is_empty():
		push_warning("DialogueUI: cannot start review quiz because word bank is empty")
		return

	var review_line := {
		"type": "quiz",
		"quiz_type": "dynamic",
		"questions": [],
		"word_pool": word_pool,
		"choices": choices,
		"question_count": 5,
		"question_templates": [
			"What does \"[word]\" mean?",
			"What Akeanon word means \"[gloss]\"?"
		],
		"question_template_choice_displays": ["gloss", "word"],
		"choice_display": "gloss",
		"pass_ratio": 0.7
	}
	# v1.1.9 ("Chapter 3 review must have a timer"): from Chapter 3 on, Review is
	# timed like the story quizzes (ChapterLoader.QUIZ_SECONDS_PER_QUESTION).
	if GameState.get_flag("chapter3_started"):
		review_line["seconds_per_question"] = ChapterLoader.QUIZ_SECONDS_PER_QUESTION
	show_standalone_quiz(review_line, _on_review_quiz_resolved)

## Opens a quiz line outside dialogue (NPC review, dev menu). on_resolved gets
## the pass/fail result; nothing else happens afterwards.
func show_standalone_quiz(line: Dictionary, on_resolved: Callable) -> void:
	if _root == null:
		push_error("DialogueUI: no root registered, cannot show quiz")
		return
	if _quiz_box == null or not is_instance_valid(_quiz_box):
		_quiz_box = QUIZ_PANEL_SCENE.instantiate()
		_root.get_parent().add_child(_quiz_box)
	for conn in _quiz_box.resolved.get_connections():
		_quiz_box.resolved.disconnect(conn["callable"])
	_current_component = null
	_quiz_box.resolved.connect(on_resolved, CONNECT_ONE_SHOT)
	_quiz_box.open(line)
	UIFx.pop_in(_quiz_box, Vector2(0.5, 1.0))


func _on_review_quiz_resolved(passed: bool) -> void:
	RewardManager.award_review(passed)
	# Review has no story branch; close overlays and return control to exploration.
	hide()

func hide() -> void:
	if _npc_menu and is_instance_valid(_npc_menu):
		_npc_menu.hide()
	if _dialogue_box:
		_dialogue_box.show()
	if _choice_box:
		_choice_box.hide_choices()
	_npc_menu_callback = Callable()
	if _phrase_box and is_instance_valid(_phrase_box):
		_phrase_box.close()
	if _quiz_box and is_instance_valid(_quiz_box):
		_quiz_box.close()
	if _minigame_box and is_instance_valid(_minigame_box):
		_minigame_box.close()
	if _newspaper_box and is_instance_valid(_newspaper_box):
		_newspaper_box.close()
	_current_component = null
	_log_new = true
	# Closing the conversation cuts off a voice line still playing.
	AudioManager.stop_voice()
	AudioManager.set_music_ducked(false)
	if _choice_box:
		_choice_box.hide_choices()
	if _root:
		_root.hide_box()
	dialogue_finished.emit()

## Hide visuals without ending the dialogue session; challenge gates use this pause.
func hide_box_only() -> void:
	if _phrase_box and is_instance_valid(_phrase_box):
		_phrase_box.close()
	if _quiz_box and is_instance_valid(_quiz_box):
		_quiz_box.close()
	if _minigame_box and is_instance_valid(_minigame_box):
		_minigame_box.close()
	if _choice_box:
		_choice_box.hide_choices()
	if _root:
		_root.hide_box()

## Shows the phrase_builder panel for one dialogue line. Instantiated lazily as
## a sibling of DialogueRoot (UILayer), so Game.tscn needs no edit. Result is
## forwarded to the owning DialogueComponent, which picks success/failure line.
func show_phrase_builder(line: Dictionary, component) -> void:
	_current_component = component
	if _phrase_box == null or not is_instance_valid(_phrase_box):
		if _root == null:
			push_error("DialogueUI: no root registered, cannot show phrase builder")
			return
		_phrase_box = PHRASE_BUILDER_SCENE.instantiate()
		_root.get_parent().add_child(_phrase_box)
	_phrase_box.resolved.connect(func(passed: bool):
		_phrase_box.close()
		component.resolve_phrase_builder(passed)
	, CONNECT_ONE_SHOT)
	_phrase_box.open(line)
	UIFx.pop_in(_phrase_box, Vector2(0.5, 1.0))

## Shows the quiz panel for one "quiz" dialogue line. Lazy-instantiated as a
## sibling of DialogueRoot, same as phrase_builder. Result goes to the owning
## DialogueComponent, which picks the success/failure line index.
func show_quiz(line: Dictionary, component) -> void:
	_current_component = component
	if _quiz_box == null or not is_instance_valid(_quiz_box):
		if _root == null:
			push_error("DialogueUI: no root registered, cannot show quiz")
			return
		_quiz_box = QUIZ_PANEL_SCENE.instantiate()
		_root.get_parent().add_child(_quiz_box)
	# Drop stale one-shots left by a quiz closed without resolving, else the
	# next resolve would also fire the old component's handler.
	for conn in _quiz_box.resolved.get_connections():
		_quiz_box.resolved.disconnect(conn["callable"])
	_quiz_box.resolved.connect(func(passed: bool):
		_quiz_box.close()
		RewardManager.award_story_activity(passed)
		component.resolve_quiz(passed)
	, CONNECT_ONE_SHOT)
	_quiz_box.open(line)
	UIFx.pop_in(_quiz_box, Vector2(0.5, 1.0))

## Shows the minigame named by line["minigame_type"]. Lazy-instantiated as a
## sibling of DialogueRoot. Unknown type resolves as a pass so the story never
## softlocks on bad data (no-punishment rule). Result goes to the owning
## DialogueComponent, which picks the success/failure line index.
func show_minigame(line: Dictionary, component) -> void:
	_current_component = component
	var mg_type: String = str(line.get("minigame_type", ""))
	if not MINIGAME_SCRIPTS.has(mg_type):
		push_error("DialogueUI: unknown minigame_type '%s', auto-passing." % mg_type)
		component.call_deferred("resolve_minigame", true)
		return
	_open_minigame(line, func(passed: bool):
		RewardManager.award_story_activity(passed)
		component.resolve_minigame(passed))

## Same panels without a DialogueComponent (Review, the newspaper): the result
## goes to `on_resolved(passed)` instead of a dialogue branch.
func show_standalone_minigame(line: Dictionary, on_resolved: Callable) -> void:
	_open_minigame(line, on_resolved)

func _open_minigame(line: Dictionary, on_resolved: Callable) -> void:
	var mg_type: String = str(line.get("minigame_type", ""))
	if _root == null:
		push_error("DialogueUI: no root registered, cannot show minigame")
		return

	# Reuse the live panel only if it is the same type; otherwise rebuild.
	if _minigame_box == null or not is_instance_valid(_minigame_box) or _minigame_type != mg_type:
		if _minigame_box and is_instance_valid(_minigame_box):
			_minigame_box.queue_free()
		_minigame_box = MINIGAME_SCRIPTS[mg_type].new()
		_minigame_type = mg_type
		_root.get_parent().add_child(_minigame_box)

	# Drop stale one-shots left by a minigame closed without resolving.
	for conn in _minigame_box.resolved.get_connections():
		_minigame_box.resolved.disconnect(conn["callable"])
	_minigame_box.resolved.connect(func(passed: bool):
		_minigame_box.close()
		on_resolved.call(passed)
	, CONNECT_ONE_SHOT)
	if FULLSCREEN_MINIGAMES.has(mg_type):
		UIScale.panel_opening()
	_minigame_box.open(line)
	UIFx.pop_in(_minigame_box, Vector2(0.5, 0.5) if FULLSCREEN_MINIGAMES.has(mg_type) else Vector2(0.5, 1.0))
	# G1 UI pass: lists inside mini-games (crossword clues) had Godot's grey bars.
	MenuStyle.style_scrollbars(_minigame_box)

func player_pressed_advance() -> void:
	if _current_component:
		_current_component.advance()

## True while a panel that covers the whole screen is up; HUD hides itself so
## its clock and buttons don't draw over the panel.
## Full-screen minigames the HUD's toasts must not cover (fishing: every
## answer shows a word, and the toasts would sit over the score and the fish).
const TOASTLESS_MINIGAMES: Array[String] = ["fishing", "plaza_directions"]

func hides_toasts() -> bool:
	# The newspaper's own "New Word" toast sat on its masthead (G1 UI pass).
	if _newspaper_box != null and is_instance_valid(_newspaper_box) and _newspaper_box.visible:
		return true
	return is_fullscreen_active() and TOASTLESS_MINIGAMES.has(_minigame_type)

func is_fullscreen_active() -> bool:
	if _newspaper_box != null and is_instance_valid(_newspaper_box) and _newspaper_box.visible:
		return true
	return _minigame_box != null and is_instance_valid(_minigame_box) and _minigame_box.visible \
			and FULLSCREEN_MINIGAMES.has(_minigame_type)

## True while dialogue box is visible; HUD uses this to hide gameplay controls.
func is_active() -> bool:
	if Economy.is_open():
		return true
	# Include modal panels because quiz/phrase-builder intentionally hide DialogueRoot.
	if _root != null and _root.visible:
		return true
	for overlay in [_npc_menu, _phrase_box, _quiz_box, _minigame_box, _newspaper_box]:
		if overlay != null and is_instance_valid(overlay) and overlay.visible:
			return true
	return false

## Rebuilds the NPC menu's extra action buttons (see show_npc_interaction_menu).
func _set_npc_menu_extras(extras: Array) -> void:
	var box := _npc_menu.get_node_or_null("Extras") as BoxContainer
	if box == null:
		return
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()
	box.visible = not extras.is_empty()
	for extra: Dictionary in extras:
		var btn := _make_npc_menu_button(str(extra.get("label", "")), "secondary")
		btn.pressed.connect(_on_npc_interaction_choice.bind(str(extra.get("id", ""))))
		box.add_child(btn)
