class_name HudTheme
## Shared styling for the menu / pause / settings HUDs (Proj_NewFeatures):
## normal-grey HUD rectangles, light-grey buttons, toggle buttons that go
## bright yellow when enabled / dark yellow when disabled, and tooltip
## descriptions on hover. Centralising the colours keeps every HUD
## consistent and future HUDs can reuse the same helpers.
## v1.4 adds the square black-"X" close button of the keybinds screens.

const CYAN_BG := Color(0.098, 1.0, 0.918, 0.922)          # HUD rectangle
const BORDER_COLOR := Color(0.667, 0.808, 1.0, 1.0)
const BUTTON_NORMAL := Color(0.83, 0.83, 0.83)          # light grey
const BUTTON_HOVER := Color(0.93, 0.93, 0.93)
const BUTTON_PRESSED := Color(0.184, 1.0, 0.847, 1.0)
const TOGGLE_ON := Color(1.0, 0.9, 0.2)                # bright yellow
const TOGGLE_OFF := Color(0.55, 0.45, 0.05)            # dark yellow
const TEXT_DARK := Color(0.1, 0.1, 0.1)

const FONT_SIZE_BUTTON := 20
const FONT_SIZE_KEYBIND := 16
const FONT_SIZE_CLOSE := 18

## Label colour of the keybinds screens' close button (Proj_Additions v1.4).
const CLOSE_BUTTON_TEXT := Color.BLACK


static func panel_style() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = CYAN_BG
	sb.set_corner_radius_all(8)
	sb.border_color = BORDER_COLOR
	sb.set_border_width_all(2)
	return sb


static func button_stylebox(base: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = base
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 12.0
	sb.content_margin_right = 12.0
	sb.content_margin_top = 8.0
	sb.content_margin_bottom = 8.0
	return sb


## Apply the light-grey (non-toggle) button styling in one call.
static func style_button(btn: Button) -> void:
	btn.add_theme_stylebox_override("normal", button_stylebox(BUTTON_NORMAL))
	btn.add_theme_stylebox_override("hover", button_stylebox(BUTTON_HOVER))
	btn.add_theme_stylebox_override("pressed", button_stylebox(BUTTON_PRESSED))
	btn.add_theme_color_override("font_color", TEXT_DARK)
	btn.add_theme_color_override("font_hover_color", TEXT_DARK)
	btn.add_theme_color_override("font_pressed_color", TEXT_DARK)
	btn.add_theme_font_size_override("font_size", FONT_SIZE_BUTTON)


## Toggle buttons: the button (not the texture) tints bright yellow when
## enabled and dark yellow when disabled.
static func style_toggle(btn: Button, enabled: bool) -> void:
	var base := TOGGLE_ON if enabled else TOGGLE_OFF
	btn.add_theme_stylebox_override("normal", button_stylebox(base))
	btn.add_theme_stylebox_override("hover", button_stylebox(
		base.lerp(Color.WHITE, 0.15)))
	btn.add_theme_stylebox_override("pressed", button_stylebox(
		base.lerp(Color.BLACK, 0.15)))
	btn.add_theme_color_override("font_color", TEXT_DARK)
	btn.add_theme_color_override("font_hover_color", TEXT_DARK)
	btn.add_theme_font_size_override("font_size", FONT_SIZE_BUTTON)


## Close button of the keybinds screen (Proj_Additions v1.4): a small
## SQUARE normal-grey button (the HUD buttons' normal grey, but with square
## corners) whose label is a black "X", centred by the button itself.
static func style_close_button(btn: Button) -> void:
	btn.add_theme_stylebox_override("normal", close_button_stylebox(BUTTON_NORMAL))
	btn.add_theme_stylebox_override("hover", close_button_stylebox(BUTTON_HOVER))
	btn.add_theme_stylebox_override("pressed", close_button_stylebox(BUTTON_PRESSED))
	btn.add_theme_color_override("font_color", CLOSE_BUTTON_TEXT)
	btn.add_theme_color_override("font_hover_color", CLOSE_BUTTON_TEXT)
	btn.add_theme_color_override("font_pressed_color", CLOSE_BUTTON_TEXT)
	btn.add_theme_color_override("font_focus_color", CLOSE_BUTTON_TEXT)
	btn.add_theme_font_size_override("font_size", FONT_SIZE_CLOSE)


static func close_button_stylebox(base: Color) -> StyleBoxFlat:
	var sb := button_stylebox(base)
	sb.set_corner_radius_all(0)   # square, unlike the rounded HUD buttons
	sb.content_margin_left = 2.0
	sb.content_margin_right = 2.0
	sb.content_margin_top = 2.0
	sb.content_margin_bottom = 2.0
	return sb
