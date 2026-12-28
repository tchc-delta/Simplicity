class_name RewardAbilities
## Proj_Additions: the transfer-screen reward abilities. Each entry has a
## display name, a one-line simplified description (shown in-game) and an
## `apply` callable that mutates the player. Adding a new ability is one
## more entry in ALL -- future abilities plug in without touching the
## transfer scene.

const ALL: Array = [
	{
		"name": "Double Dash",
		"desc": "2 dash charges with a 1.25 s cooldown each.",
		"id": &"double_dash",
	},
	{
		"name": "Shadow Step",
		"desc": "Dashing makes you invincible until it ends.",
		"id": &"shadow_step",
	},
	{
		"name": "Montante",
		"desc": "150% slash that also reflects bullets.",
		"id": &"montante",
	},
	{
		"name": "Quick Draw",
		"desc": "Q: slow to 75%, spin a gun and fire 3 aimed shots.",
		"id": &"quick_draw",
	},
	{
		"name": "Holy Beam",
		"desc": "Laser burns and blinds enemies for 3 s.",
		"id": &"holy_beam",
	},
]


## Abilities the player already owns; reset only on a mid-game restart
## (game.gd calls reset_chosen when the level restarts from death or the
## Back to Menu path restarts the run -- Proj_Bugs v1.6: chosen abilities
## must never reappear in a later transfer).
static var _chosen: Array = []


## Returns `count` unique random ability dicts, EXCLUDING every ability the
## player already chose in an earlier transfer.
static func pick_random(count: int) -> Array:
	var pool := ALL.filter(func(a: Dictionary) -> bool:
		return not _chosen.has(a["id"]))
	pool.shuffle()
	# fewer than count remain: fill up from the already-chosen ones so the
	# screen always shows three buttons
	if pool.size() < count:
		var used := ALL.filter(func(a: Dictionary) -> bool:
			return _chosen.has(a["id"]))
		used.shuffle()
		pool.append_array(used.slice(0, count - pool.size()))
	return pool.slice(0, mini(count, pool.size()))


## Records the chosen ability (so it never appears in a later transfer) and
## applies it to the player; every future ability plugs into the switch.
static func apply(id: StringName, player: Player, game: Node) -> void:
	if not _chosen.has(id):
		_chosen.append(id)
	match id:
		&"double_dash":
			player.reward_double_dash = true
		&"shadow_step":
			player.reward_shadow_step = true
		&"montante":
			player.reward_montante = true
		&"quick_draw":
			player.reward_quick_draw = true
		&"holy_beam":
			player.reward_holy_beam = true
		_:
			push_warning("unknown reward ability %s" % id)


## Proj_Bugs v1.6: restarting a level mid-game (death restart or Back to
## Menu -> Start Game) resets the extra abilities AND the chosen list, so
## every ability can appear in the new run's transfers again.
static func reset_chosen() -> void:
	_chosen.clear()
