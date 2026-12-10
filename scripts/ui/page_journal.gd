# page_journal.gd — Quest Log, Journal (bucket_list) tab. Both pages.
#
# Uses the shared Header + List layout (scenes/ui/page_list_column.tscn) via
# PageListColumn. BookUI instantiates two columns: left = primary ("Quest Log"
# header, owns pagination), right = partner (continues the same list). See
# page_list_column.gd for the two-column contract.
#
# Achievements moved to their own tab (page_journal_achievements.gd) and the
# dev warp/cutscene menu to its own tab (page_dev.gd) — this page is quests
# only now.
#
# Every row is one line: the title label is clip_text=true (trims instead of
# wrapping), so rows_per_column() can divide by a measured row height.
extends PageListColumn

## ~202px page - 32px Header min height (page_list_column.tscn) = ~170px.
const LIST_HEIGHT_BUDGET := 170.0

func _get_header_text() -> String:
	return "Quest Log" if partner_column != null else ""

## Side quests only once offered and taken (they are optional; no spoilers).
func _get_items() -> Array:
	return QuestManager.quests.keys().filter(func(qid):
		var q: Dictionary = QuestManager.quests[qid]
		return q.get("category", "") != "side" or qid in QuestManager.active_quests \
				or GameState.get_flag(q.get("completion_flag", "")))

func rows_per_column() -> int:
	# status/title row + separator
	var row: float = list_line_height(UIThemeApplier.FONT_SIZE_M) + list_separator_height()
	return maxi(1, int(LIST_HEIGHT_BUDGET / row))

func _get_empty_text() -> String:
	return "No quests yet."

func _add_item_row(quest_id) -> void:
	var q: Dictionary = QuestManager.quests[quest_id]
	var completed: bool = GameState.get_flag(q.get("completion_flag", ""))
	var title: String = q.get("title", quest_id)
	if q.get("category", "") == "side":
		title = "Side: " + title
	add_status_row(completed, quest_id in QuestManager.active_quests, title, completed)
	add_separator()
