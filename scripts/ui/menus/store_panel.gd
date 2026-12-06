# store_panel.gd — Store (G3 hint store): mini-game power-ups bought with
# pesos. One card per power-up (data/items.json shop "powerups"): name, what it
# does, price and how many the player has. Buy opens the usual coin-counting
# exchange (Economy.buy_powerup -> market_panel), where the price is said in
# Akeanon, so buying still practices the number words. Power-ups show up in the
# mini-games that support them (scripts/ui/power_up_bar.gd), one use of each
# per game.
extends "res://scripts/ui/menus/menu_panel.gd"

const SHOP_ID := "powerups"

var _list: VBoxContainer
var _wallet: Label
var _buying: bool = false

func _init() -> void:
	super("Store")
	_wallet = MenuStyle.label("", UIThemeApplier.FONT_SIZE_S, UIThemeApplier.TEXT_EMPHASIS)
	header_extra.add_child(_wallet)

	var hint := MenuStyle.label("Hints for mini-games. Each one can be used once per game.",
			UIThemeApplier.FONT_SIZE_XS, UIThemeApplier.TEXT_DISABLED)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(hint)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 6)
	scroll.add_child(_list)

func _on_show() -> void:
	_rebuild()

func _rebuild() -> void:
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	_wallet.text = "₱%d" % GameState.pesos
	for item_id: String in Economy.shops.get(SHOP_ID, {}).get("stock", []):
		_list.add_child(_make_card(item_id))

func _make_card(item_id: String) -> PanelContainer:
	var item: Dictionary = Economy.get_item(item_id)
	var price: int = int(item.get("base_price", 0))
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", MenuStyle.card_style(6))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	card.add_child(row)

	var text := VBoxContainer.new()
	text.add_theme_constant_override("separation", 0)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(text)
	text.add_child(MenuStyle.label(Economy.item_name(item_id), UIThemeApplier.FONT_SIZE_M, UIThemeApplier.TEXT_EMPHASIS))
	var desc := MenuStyle.label(str(item.get("description", "")), UIThemeApplier.FONT_SIZE_XS)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.custom_minimum_size.x = 1  # let the card's width decide the wrap
	text.add_child(desc)

	var have := MenuStyle.label("You have %d" % GameState.get_item_count(item_id),
			UIThemeApplier.FONT_SIZE_XS, UIThemeApplier.TEXT_DISABLED)
	have.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(have)
	var buy := MenuStyle.text_button("Buy  ₱%d" % price, null, "confirm")
	buy.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	buy.disabled = GameState.pesos < price
	buy.pressed.connect(_on_buy.bind(item_id))
	row.add_child(buy)
	return card

func _on_buy(item_id: String) -> void:
	if _buying:
		return
	_buying = true
	AudioManager.play_sfx("menu_click")
	await Economy.buy_powerup(item_id)
	_buying = false
	if visible:
		_rebuild()
