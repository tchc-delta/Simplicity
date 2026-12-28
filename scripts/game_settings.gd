extends Node
## Global toggle state for the Pause/Settings HUD buttons:
##   AUDIO -- all game audio (none shipped yet, default ENABLED; mutes the
##   Master bus so every future audio node obeys it)
##   HITBOX -- Proj_Bugs v1.2 fix: this now toggles ONLY the VISUAL
##   hitbox sprites (the translucent damage rectangles, e.g. the yellow
##   slash rect, the laser wind-up rect, the minion slash telegraph). The
##   actual collision/damage hitboxes are ALWAYS active -- disabling the
##   visuals never stops damage from being dealt or taken. Proj_Bugs v1.4:
##   the FIRED laser beam texture is plain art, not a hitbox visual, so it
##   stays visible with the toggle off.
## Visual nodes register themselves in the "hitbox_visuals" group and
## listen to `hitbox_visibility_changed` (or call hitbox_visual_visible()).
## Autoloaded as GameSettings so every scene reaches the same instance.

signal changed
signal hitbox_visibility_changed(visible: bool)

var audio_enabled := true
var hitbox_visuals_visible := true


func set_audio_enabled(on: bool) -> void:
	# master mute bus: no audio ships yet, but every future player/stream
	# routes through Master, so this always works
	audio_enabled = on
	var bus := AudioServer.get_bus_index("Master")
	if bus >= 0:
		AudioServer.set_bus_mute(bus, not on)
	changed.emit()


func set_hitbox_visuals_visible(on: bool) -> void:
	# visual-only toggle: every node in the "hitbox_visuals" group hides or
	# shows its damage-rectangle visuals; damage itself is unaffected
	hitbox_visuals_visible = on
	hitbox_visibility_changed.emit(on)
	changed.emit()


## Runtime-safe accessor (the HUD scripts also run in --script tools).
func hitbox_visual_visible() -> bool:
	return hitbox_visuals_visible
