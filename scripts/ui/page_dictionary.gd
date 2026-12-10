# page_dictionary.gd — Dictionary word LIST, lives on PageRight.
# Companion to page_dictionary_filter.gd (PageLeft), which drives
# apply_filter() via BookUI's wiring. Cards replaced with line.png
# separators per panel feedback — boxed cards wasted width at half-page.
#
# Paginated, not scrolled — implements next_page()/prev_page()/
# has_next_page()/has_prev_page(), picked up generically by BookUI's bottom
# bar (BookUI.gd::_update_bottom_bar()).
#
# PAGE_HEIGHT_BUDGET is measured, not guessed: Spread anchors in book_ui.tscn
# give ~210px tall page halves at 512x288 viewport, PageDictionary's own
# 0.02-0.98 anchor takes ~4% off each side -> ~202px content height. Matches
# page_relationship.gd's own "~202px row_list height" comment — same page,
# same budget.
#
# Pages are cut by height (_paginate()): each entry is a word line, 1 or 2
# gloss lines and a separator, measured from the font, and a page holds as
# many as fit the page's real height. meaning_label is hard-capped to 2 wrap
# lines (max_lines_visible + ellipsis overrun) so an entry is never taller
# than that. It was a flat 4 entries of 47 px until the Nunito switch made
# the text taller; most glosses fit one line, so sizing every entry for two
# wasted half the page.
# Previously this wasn't capped: a long gloss could wrap to 3-4 lines and
# blow well past whatever the page size assumed, spilling the list past the
# page art into whatever sits underneath — that was the overflow bug.
# clip_contents on the root is a hard backstop in case this estimate is off.
extends Control

@onready var word_list: VBoxContainer = $WordList

## The page breaks moved because the page was resized (its arrows may change).
signal pages_changed

const LINE_TEXTURE := preload("res://assets/ui/book/line.png")

const PAGE_HEIGHT_BUDGET := 202.0
## Used until the page has been laid out once (narrower than any real page,
## so a gloss is never wrongly counted as one line).
const PAGE_WIDTH_FALLBACK := 260.0
## First entry index of each page of _filtered_entries; see _paginate().
var _page_starts: Array[int] = [0]
## Measured heights in the list, spacing included: [word line, 1 gloss line,
## 2 gloss lines, separator]. Empty until first measured.
var _heights: Array[float] = []

var _filter_query: String = ""
var _filter_category: String = ""  # "" = all categories
var _filtered_entries: Array = []  # word_ids passing current filter
var _offset: int = 0
## Entry highlighted by focus_word(); cleared on the next refresh().
var _focus_id: String = ""

func _ready() -> void:
	clip_contents = true
	# Page breaks depend on the real page size, known only after layout.
	resized.connect(func():
		if is_visible_in_tree() and not _filtered_entries.is_empty():
			var first: int = _offset
			_paginate()
			_offset = _page_start_of(first)
			_render_page()
			pages_changed.emit())

## Called by BookUI's generic page-refresh hook. No-op-safe from a cold
## start — GameState.word_exposures may be empty pre-Dictionary-unlock.
func refresh() -> void:
	_offset = 0
	_focus_id = ""
	_apply_filter_and_rebuild()

## Jumps to the page holding word_id and highlights it. Returns false if the
## current filters hide it (caller clears filters and retries) or it is not
## in the player's Dictionary yet.
func focus_word(word_id: String) -> bool:
	var index: int = _filtered_entries.find(word_id)
	if index == -1:
		return false
	_focus_id = word_id
	_offset = _page_start_of(index)
	_render_page()
	return true

## Called by page_dictionary_filter.gd via signal whenever search text
## or category dropdown changes.
func apply_filter(query: String, category: String) -> void:
	_filter_query = query.to_lower()
	_filter_category = category
	_offset = 0
	_apply_filter_and_rebuild()

func next_page() -> void:
	if has_next_page():
		_offset = _page_starts[_page_starts.find(_offset) + 1]
		_render_page()

func prev_page() -> void:
	if has_prev_page():
		_offset = _page_starts[_page_starts.find(_offset) - 1]
		_render_page()

func has_next_page() -> bool:
	return _page_starts.find(_offset) + 1 < _page_starts.size()

func has_prev_page() -> bool:
	return _offset > 0

func _apply_filter_and_rebuild() -> void:
	_filtered_entries.clear()
	# Dev "Show all" switch: every bank word, met or not, in bank order.
	var ids: Array = WordBank.words.keys() if GameState.dev_toggle("show_all_words") 			else GameState.word_exposures.keys()
	for word_id in ids:
		var word_data: Dictionary = WordBank.get_word(word_id)
		if word_data.is_empty():
			continue
		if not _passes_filter(word_data):
			continue
		_filtered_entries.append(word_id)
	_paginate()
	_render_page()

func _render_page() -> void:
	for child in word_list.get_children():
		word_list.remove_child(child)
		child.free()

	var page: int = _page_starts.find(_offset)
	var page_end: int = _page_starts[page + 1] if page + 1 < _page_starts.size() else _filtered_entries.size()
	var page_slice: Array = _filtered_entries.slice(_offset, page_end)
	for word_id in page_slice:
		_add_entry(word_id, WordBank.get_word(word_id))

func _passes_filter(word_data: Dictionary) -> bool:
	if not _filter_category.is_empty() and _filter_category not in WordBank.categories_of(word_data):
		return false
	if _filter_query.is_empty():
		return true
	# Either side matches: the Akeanon word (accents optional) or its English meaning.
	var akeanon: String = word_data.get("akeanon", "").to_lower()
	if akeanon.contains(_filter_query) or WordBank.plain_form(akeanon).contains(WordBank.plain_form(_filter_query)):
		return true
	return str(word_data.get("gloss", "")).to_lower().contains(_filter_query)

func _add_entry(word_id: String, word_data: Dictionary) -> void:
	# Row 1: [word, tag, encounters]
	var top_row := HBoxContainer.new()
	top_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	word_list.add_child(top_row)

	var word_label := Label.new()
	word_label.text = word_data.get("akeanon", "???")
	word_label.add_theme_color_override("font_color", UIThemeApplier.TEXT_EMPHASIS)
	word_label.add_theme_font_size_override("font_size", UIThemeApplier.FONT_SIZE_XL)
	word_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if word_id == _focus_id:
		var highlight := StyleBoxFlat.new()
		highlight.bg_color = Color(UIThemeApplier.TEXT_EMPHASIS, 0.18)
		highlight.set_corner_radius_all(2)
		word_label.add_theme_stylebox_override("normal", highlight)
	top_row.add_child(word_label)

	var cat_label := Label.new()
	cat_label.text = "[%s]" % word_data.get("category", "")
	cat_label.add_theme_color_override("font_color", UIThemeApplier.TEXT_DISABLED)
	cat_label.add_theme_font_size_override("font_size", UIThemeApplier.FONT_SIZE_XS)
	top_row.add_child(cat_label)

	var enc := Label.new()
	enc.text = "seen %d×" % GameState.get_exposure(word_id)
	enc.add_theme_color_override("font_color", UIThemeApplier.TEXT_DISABLED)
	enc.add_theme_font_size_override("font_size", UIThemeApplier.FONT_SIZE_XS)
	top_row.add_child(enc)

	# Row 2: [meaning] — hard-capped to 2 lines, ellipsis on overrun. This cap
	# is what makes _paginate() trustworthy; without it a long
	# gloss wraps to however many lines it needs and blows the page budget.
	# [CLAUDE NOTE] gloss field currently blank/unverified for some words
	# in word_bank.json. Falls back to placeholder until verified.
	var meaning_label := Label.new()
	var gloss: String = word_data.get("gloss", "")
	meaning_label.text = gloss if not gloss.is_empty() else "—"
	meaning_label.add_theme_color_override("font_color", UIThemeApplier.TEXT_DEFAULT)
	meaning_label.add_theme_font_size_override("font_size", UIThemeApplier.FONT_SIZE_S)
	meaning_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	meaning_label.max_lines_visible = 2
	meaning_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	word_list.add_child(meaning_label)

	word_list.add_child(_make_separator())

## Cuts _filtered_entries into pages that fit the page height.
func _paginate() -> void:
	_page_starts = [0]
	if _heights.is_empty():
		_measure_heights()
	var avail: float = size.y if size.y > 0.0 else PAGE_HEIGHT_BUDGET
	var width: float = word_list.size.x if word_list.size.x > 0.0 else PAGE_WIDTH_FALLBACK
	var font: Font = get_theme_font("font", "Label")
	var used: float = 0.0
	for i in _filtered_entries.size():
		var gloss: String = str(WordBank.get_word(_filtered_entries[i]).get("gloss", ""))
		# Word-smart wrapping can break a little early, so keep a margin.
		var two_lines: bool = font.get_string_size(gloss, HORIZONTAL_ALIGNMENT_LEFT, -1,
				UIThemeApplier.FONT_SIZE_S).x > width * 0.9
		var h: float = _heights[0] + _heights[2 if two_lines else 1] + _heights[3]
		if used > 0.0 and used + h > avail:
			_page_starts.append(i)
			used = 0.0
		used += h

## First entry index of the page holding entry `index`.
func _page_start_of(index: int) -> int:
	var start: int = 0
	for s in _page_starts:
		if s <= index:
			start = s
	return start

func _measure_heights() -> void:
	var word := Label.new()
	word.text = "Ag"
	word.add_theme_font_size_override("font_size", UIThemeApplier.FONT_SIZE_XL)
	var one := Label.new()
	one.text = "Ag"
	one.add_theme_font_size_override("font_size", UIThemeApplier.FONT_SIZE_S)
	var two := Label.new()
	two.text = "Ag\nAg"
	two.add_theme_font_size_override("font_size", UIThemeApplier.FONT_SIZE_S)
	_heights.clear()
	for node: Control in [word, one, two, _make_separator()]:
		word_list.add_child(node)
		_heights.append(node.get_combined_minimum_size().y + word_list.get_theme_constant("separation"))
		word_list.remove_child(node)
		node.free()

## Separator — line.png, tiled to fill width instead of stretched thin.
func _make_separator() -> HSeparator:
	var sep := HSeparator.new()
	var sep_style := StyleBoxTexture.new()
	sep_style.texture = LINE_TEXTURE
	sep_style.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
	sep_style.content_margin_top = 2
	sep_style.content_margin_bottom = 2
	sep.add_theme_stylebox_override("separator", sep_style)
	return sep
