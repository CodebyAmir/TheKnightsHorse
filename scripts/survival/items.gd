# Every thing the squire can carry: resources, food, tools, weapons, armour.
# Data only, so the numbers can be tuned in one place.
# Use as:  const Items = preload("res://scripts/survival/items.gd")
#          Items.get_item("wood").name    Items.name_of("wood")
#
# An Item is a Dictionary:
#   name    what the player reads
#   kind    "resource" | "food" | "tool" | "weapon" | "armour" | "consumable"
#   stack   how many fit in one slot
#   w       weight of one, in kilograms (the squire is slowed past Needs.CARRY_EASY)
#   icon    which picture ui/icons.gd draws, col / col2 its colours (0xRRGGBB)
#   desc    one line for the tooltip, in the game's voice
# and, where it applies:
#   tool    "axe" | "pick" | "knife" | "spear" | "torch"   (what it gathers with)
#   power   1 stone, 2 iron: gathers faster and gets more
#   damage  per light swing (COMBAT scales heavy swings)
#   reach   metres (default 1.8)
#   visual  what the hero holds (hero.equip(visual))
#   slot    armour slot "head" | "body" | "legs" | "off"
#   armor   share of incoming damage it takes away (0..1, summed over the slots)
#   food    {hunger, thirst, health, regen}: what eating or drinking it does
#           (regen = seconds of "well fed": health comes back twice as fast)
#   horse   {hunger, stamina}: what it does for Pudding when fed to him
#   becomes the item left in the hand after using it (a drunk waterskin)
#   light   true: lights the night when held
extends RefCounted

const ITEMS := {
	# ------------------------------------------------------------------ resources
	"wood": {"name": "Wood", "kind": "resource", "stack": 30, "w": 1.0, "icon": "log", "col": 0x8a6238, "col2": 0xd9b98a,
		"desc": "Split, stacked, and heavier than it looks."},
	"sticks": {"name": "Sticks", "kind": "resource", "stack": 40, "w": 0.2, "icon": "sticks", "col": 0xa07a48,
		"desc": "Kindling, handles, and things to poke with."},
	"stone": {"name": "Stone", "kind": "resource", "stack": 30, "w": 1.4, "icon": "rock", "col": 0xa9a59a,
		"desc": "A rock. Sir Osric calls them masonry."},
	"flint": {"name": "Flint", "kind": "resource", "stack": 30, "w": 0.4, "icon": "flint", "col": 0x4f5663,
		"desc": "Sharp enough for tools. Sharp enough to make you careful."},
	"fiber": {"name": "Plant fibre", "kind": "resource", "stack": 60, "w": 0.05, "icon": "fiber", "col": 0x8fb05a,
		"desc": "Twisted into rope, woven into cloth, chewed by Pudding."},
	"resin": {"name": "Resin", "kind": "resource", "stack": 30, "w": 0.1, "icon": "resin", "col": 0xd99a2a,
		"desc": "Sticky, golden, and very good at catching fire."},
	"clay": {"name": "Clay", "kind": "resource", "stack": 30, "w": 1.2, "icon": "clay", "col": 0xb0704a,
		"desc": "Wet earth with ambitions. The marsh has plenty."},
	"iron_ore": {"name": "Iron ore", "kind": "resource", "stack": 20, "w": 2.0, "icon": "ore", "col": 0x9a6a52, "col2": 0x8a8678,
		"desc": "Rusty-streaked rock. A forge turns it into something useful."},
	"coal": {"name": "Coal", "kind": "resource", "stack": 40, "w": 0.5, "icon": "coal", "col": 0x2e2d30,
		"desc": "Black, dusty, and exactly what a forge wants."},
	"hardwood": {"name": "Hardwood", "kind": "resource", "stack": 20, "w": 1.6, "icon": "log", "col": 0x5a3a22, "col2": 0xb08a5a,
		"desc": "From the giants of the deep wood. Takes an iron axe and patience."},
	"hide": {"name": "Hide", "kind": "resource", "stack": 20, "w": 0.8, "icon": "hide", "col": 0x9a6a42,
		"desc": "Still smells of whoever wore it first."},
	"bone": {"name": "Bone", "kind": "resource", "stack": 30, "w": 0.3, "icon": "bone", "col": 0xe8dcc0,
		"desc": "Hooks, handles, and a reminder to be careful."},
	"fang": {"name": "Fang", "kind": "resource", "stack": 40, "w": 0.05, "icon": "fang", "col": 0xf2ead2,
		"desc": "Sir Osric wants a necklace of these. He will say he pulled them himself."},
	"iron": {"name": "Iron ingot", "kind": "resource", "stack": 20, "w": 1.5, "icon": "ingot", "col": 0x8a8f9a,
		"desc": "Proper metal. Tools, blades, horseshoes."},
	"cloth": {"name": "Cloth", "kind": "resource", "stack": 20, "w": 0.2, "icon": "cloth", "col": 0xd8c8a0,
		"desc": "Woven fibre. Bandages, bedding, a banner if anyone insists."},
	"rope": {"name": "Rope", "kind": "resource", "stack": 20, "w": 0.3, "icon": "rope", "col": 0xbca06a,
		"desc": "Holds things together. Including, most days, this household."},
	"leather": {"name": "Leather", "kind": "resource", "stack": 20, "w": 0.5, "icon": "leather", "col": 0x7a4a28,
		"desc": "Hide that has been dried and talked to sternly."},
	"coins": {"name": "Coins", "kind": "resource", "stack": 999, "w": 0.01, "icon": "coins", "col": 0xe2b84a,
		"desc": "Brigand money. Sir Osric calls it a tithe."},
	"hay": {"name": "Hay", "kind": "resource", "stack": 20, "w": 0.5, "icon": "hay", "col": 0xe0c060,
		"desc": "Dried fibre. Pudding's favourite subject.", "horse": {"hunger": 35.0, "stamina": 25.0}},

	# ------------------------------------------------------------------ food
	"berries": {"name": "Berries", "kind": "food", "stack": 30, "w": 0.05, "icon": "berries", "col": 0x8c2f5a,
		"desc": "A handful. Mostly juice and optimism.", "food": {"hunger": 6.0, "thirst": 3.0},
		"horse": {"hunger": 5.0, "stamina": 8.0}},
	"mushroom": {"name": "Mushrooms", "kind": "food", "stack": 20, "w": 0.1, "icon": "mushroom", "col": 0xc8a070,
		"desc": "Edible. Raw, they taste of cellar. Roast them.", "food": {"hunger": 5.0, "health": -2.0}},
	"herbs": {"name": "Herbs", "kind": "food", "stack": 30, "w": 0.05, "icon": "leaf", "col": 0x5f9a3c,
		"desc": "Bitter. Good for cuts. Better in a bandage.", "food": {"health": 5.0}},
	"fruit": {"name": "Sunfruit", "kind": "food", "stack": 20, "w": 0.3, "icon": "fruit", "col": 0xf0a030,
		"desc": "Grows only in the deep wood. Sweet, and wetter than it has any right to be.",
		"food": {"hunger": 14.0, "thirst": 16.0}, "horse": {"hunger": 20.0, "stamina": 40.0}},
	"meat_raw": {"name": "Raw meat", "kind": "food", "stack": 20, "w": 0.4, "icon": "meat", "col": 0xc8504a,
		"desc": "You could. You should not. Cook it.", "food": {"hunger": 8.0, "health": -6.0}},
	"meat_cooked": {"name": "Cooked meat", "kind": "food", "stack": 20, "w": 0.35, "icon": "meat", "col": 0x8a4a2a,
		"desc": "Charred outside, warm inside. Proper food.", "food": {"hunger": 32.0, "health": 8.0, "regen": 60.0}},
	"fish_raw": {"name": "Raw fish", "kind": "food", "stack": 20, "w": 0.4, "icon": "fish", "col": 0x8fb0c8,
		"desc": "It is looking at you.", "food": {"hunger": 6.0, "health": -3.0}},
	"fish_cooked": {"name": "Grilled fish", "kind": "food", "stack": 20, "w": 0.35, "icon": "fish", "col": 0xc89a5a,
		"desc": "It has stopped looking at you.", "food": {"hunger": 26.0, "thirst": 4.0, "health": 6.0, "regen": 45.0}},
	"mushroom_roast": {"name": "Roast mushrooms", "kind": "food", "stack": 20, "w": 0.1, "icon": "mushroom", "col": 0x8a6038,
		"desc": "Nutty, smoky, and no longer tasting of cellar.", "food": {"hunger": 14.0, "health": 4.0}},
	"stew": {"name": "Hunter's stew", "kind": "food", "stack": 10, "w": 0.8, "icon": "bowl", "col": 0x9a5a2a,
		"desc": "Meat, mushrooms and herbs. Fills you up for half a day.",
		"food": {"hunger": 50.0, "thirst": 20.0, "health": 20.0, "regen": 150.0}},
	"jerky": {"name": "Jerky", "kind": "food", "stack": 30, "w": 0.15, "icon": "jerky", "col": 0x7a3a22,
		"desc": "Dried meat. Keeps for ever, chews for nearly as long.", "food": {"hunger": 18.0, "thirst": -4.0}},
	"bread": {"name": "Bread", "kind": "food", "stack": 10, "w": 0.3, "icon": "bread", "col": 0xc89850,
		"desc": "Two days old. The last of Sir Osric's provisions.", "food": {"hunger": 20.0}},
	"oat_mash": {"name": "Pudding's mash", "kind": "food", "stack": 10, "w": 0.6, "icon": "bowl", "col": 0xd8b060,
		"desc": "Hay, berries and warm water. For the horse. Not for you. Fine, a little.",
		"food": {"hunger": 4.0}, "horse": {"hunger": 70.0, "stamina": 100.0}},

	# ------------------------------------------------------------------ things to use up
	"bandage": {"name": "Bandage", "kind": "consumable", "stack": 10, "w": 0.1, "icon": "bandage", "col": 0xf0e8d8,
		"desc": "Cloth and herbs. Wrap, wince, feel better.", "food": {"health": 30.0}},
	"waterskin_full": {"name": "Waterskin", "kind": "consumable", "stack": 1, "w": 1.0, "icon": "skin", "col": 0x8a5a32,
		"desc": "Full. Drink when thirsty; refill at a river or the well.", "food": {"thirst": 40.0}, "becomes": "waterskin_empty"},
	"waterskin_empty": {"name": "Waterskin (empty)", "kind": "consumable", "stack": 1, "w": 0.2, "icon": "skin_empty", "col": 0x8a5a32,
		"desc": "Fill it at a river, a pond or the well."},
	"fishing_line": {"name": "Fishing line", "kind": "tool", "stack": 1, "w": 0.2, "icon": "line", "col": 0xbca06a,
		"desc": "A bone hook on a rope on a stick. Keep it in your pack and stand by deep water."},

	# ------------------------------------------------------------------ tools and weapons
	"knife": {"name": "Squire's knife", "kind": "tool", "stack": 1, "w": 0.3, "icon": "knife", "col": 0xb8bec8,
		"desc": "Standard issue. Mostly for cheese.", "tool": "knife", "power": 1, "damage": 9.0, "reach": 1.4, "visual": "knife"},
	"axe_stone": {"name": "Stone axe", "kind": "tool", "stack": 1, "w": 1.2, "icon": "axe", "col": 0x6a6e78, "col2": 0x8a6238,
		"desc": "Fells trees. Slowly. Also wolves, in a pinch.", "tool": "axe", "power": 1, "damage": 12.0, "visual": "axe_stone"},
	"pick_stone": {"name": "Stone pick", "kind": "tool", "stack": 1, "w": 1.4, "icon": "pick", "col": 0x6a6e78, "col2": 0x8a6238,
		"desc": "Breaks rocks into smaller, more useful rocks.", "tool": "pick", "power": 1, "damage": 10.0, "visual": "pick_stone"},
	"club": {"name": "Club", "kind": "weapon", "stack": 1, "w": 1.5, "icon": "club", "col": 0x7a5232,
		"desc": "A large stick with a large opinion.", "damage": 15.0, "visual": "club"},
	"spear": {"name": "Flint spear", "kind": "weapon", "stack": 1, "w": 1.3, "icon": "spear", "col": 0x8a6238, "col2": 0x4f5663,
		"desc": "Keeps wolves at a polite distance.", "damage": 19.0, "reach": 2.6, "visual": "spear", "tool": "spear"},
	"torch": {"name": "Torch", "kind": "tool", "stack": 5, "w": 0.4, "icon": "torch", "col": 0x8a6238, "col2": 0xf0a030,
		"desc": "Light in the dark, and wolves do not care for it.", "tool": "torch", "damage": 7.0, "visual": "torch", "light": true},
	"axe_iron": {"name": "Iron axe", "kind": "tool", "stack": 1, "w": 1.6, "icon": "axe", "col": 0xb8bec8, "col2": 0x5a3a22,
		"desc": "Bites deep. Fells giants in the deep wood.", "tool": "axe", "power": 2, "damage": 20.0, "visual": "axe_iron"},
	"pick_iron": {"name": "Iron pick", "kind": "tool", "stack": 1, "w": 1.8, "icon": "pick", "col": 0xb8bec8, "col2": 0x5a3a22,
		"desc": "Iron veins, coal seams, other people's walls.", "tool": "pick", "power": 2, "damage": 16.0, "visual": "pick_iron"},
	"sword": {"name": "Arming sword", "kind": "weapon", "stack": 1, "w": 1.4, "icon": "sword", "col": 0xd0d6e0, "col2": 0x8c2f39,
		"desc": "Sharp on both edges. Unlike its last owner.", "damage": 30.0, "reach": 2.0, "visual": "sword"},

	# ------------------------------------------------------------------ armour
	"shield_wood": {"name": "Wooden shield", "kind": "armour", "stack": 1, "w": 2.5, "icon": "shield", "col": 0x8a6238, "col2": 0x8c2f39,
		"desc": "Planks, hide and a coat of paint. Blocks better than an arm.", "slot": "off", "armor": 0.12, "visual": "shield"},
	"hide_cap": {"name": "Hide cap", "kind": "armour", "stack": 1, "w": 0.5, "icon": "cap", "col": 0x9a6a42,
		"desc": "Warm, and it keeps the rain off. Mostly.", "slot": "head", "armor": 0.05},
	"hide_vest": {"name": "Hide jerkin", "kind": "armour", "stack": 1, "w": 1.5, "icon": "vest", "col": 0x9a6a42,
		"desc": "Stiff hide over the ribs. Wolves find it disappointing.", "slot": "body", "armor": 0.1},
	"hide_boots": {"name": "Hide boots", "kind": "armour", "stack": 1, "w": 0.8, "icon": "boots", "col": 0x9a6a42,
		"desc": "Better than wet socks.", "slot": "legs", "armor": 0.05},
	"iron_helm": {"name": "Iron helm", "kind": "armour", "stack": 1, "w": 1.5, "icon": "cap", "col": 0xb8bec8,
		"desc": "Sir Osric says his is better. His has a feather.", "slot": "head", "armor": 0.1},
	"iron_mail": {"name": "Iron mail", "kind": "armour", "stack": 1, "w": 5.0, "icon": "vest", "col": 0xb8bec8,
		"desc": "Heavy, noisy, and worth both.", "slot": "body", "armor": 0.2},
	"iron_greaves": {"name": "Iron greaves", "kind": "armour", "stack": 1, "w": 2.0, "icon": "boots", "col": 0xb8bec8,
		"desc": "Shins are for other people now.", "slot": "legs", "armor": 0.1},
}

## Armour slots in the order the inventory screen shows them.
const SLOTS := ["head", "body", "legs", "off"]
const SLOT_NAMES := {"head": "Head", "body": "Body", "legs": "Legs", "off": "Off hand"}

## What a creature leaves behind (COMBAT reports deaths through ev.on_loot).
## Each entry: [item, min, max, chance]
const LOOT := {
	"wolf": [["hide", 1, 1, 1.0], ["fang", 1, 2, 0.9], ["meat_raw", 1, 1, 1.0], ["bone", 1, 1, 0.5]],
	"boar": [["meat_raw", 2, 3, 1.0], ["hide", 1, 1, 1.0], ["bone", 1, 2, 0.6], ["fang", 1, 1, 0.4]],
	"deer": [["meat_raw", 2, 3, 1.0], ["hide", 1, 2, 1.0], ["bone", 1, 1, 0.7]],
	"bear": [["meat_raw", 4, 5, 1.0], ["hide", 3, 3, 1.0], ["fang", 2, 3, 1.0], ["bone", 2, 3, 1.0]],
	"brigand": [["coins", 3, 9, 1.0], ["cloth", 1, 2, 0.5], ["rope", 1, 1, 0.3], ["iron", 1, 1, 0.2], ["bread", 1, 1, 0.3], ["leather", 1, 1, 0.25]],
}

## What the squire sets out with.
const START_KIT := [["knife", 1], ["bread", 2], ["waterskin_full", 1], ["torch", 1]]


static func exists(id: String) -> bool:
	return ITEMS.has(id)


## The item record (an empty-ish one for unknown ids, so the UI never crashes on old saves).
static func get_item(id: String) -> Dictionary:
	if ITEMS.has(id):
		return ITEMS[id]
	return {"name": id.capitalize(), "kind": "resource", "stack": 1, "w": 0.0, "icon": "rock", "col": 0xff00ff, "desc": ""}


static func name_of(id: String) -> String:
	return get_item(id).name


static func stack_of(id: String) -> int:
	return int(get_item(id).stack)


static func weight_of(id: String) -> float:
	return float(get_item(id).w)


## "3 Wood", "Stone axe", "a Waterskin".
static func label(id: String, n: int) -> String:
	if n == 1 and stack_of(id) == 1:
		return name_of(id)
	return "%d %s" % [n, name_of(id)]


## Can it be eaten, drunk or applied from the hotbar?
static func usable(id: String) -> bool:
	var it := get_item(id)
	return it.has("food") and (it.kind == "food" or it.kind == "consumable")


## What the squire holds when this sits in the selected hotbar slot.
static func visual_of(id: String) -> String:
	if id == "":
		return "none"
	return str(get_item(id).get("visual", "none"))


## Everything COMBAT and the hero need to know about what is in the hand.
## {id, name, kind, visual, tool, power, damage, reach, light, usable}
static func held_info(id: String) -> Dictionary:
	if id == "" or not ITEMS.has(id):
		return {"id": "", "name": "Bare hands", "kind": "none", "visual": "none", "tool": "none", "power": 0, "damage": 4.0, "reach": 1.3, "light": false, "usable": false}
	var it: Dictionary = ITEMS[id]
	return {
		"id": id, "name": it.name, "kind": it.kind, "visual": str(it.get("visual", "none")),
		"tool": str(it.get("tool", "none")), "power": int(it.get("power", 0)),
		"damage": float(it.get("damage", 4.0)), "reach": float(it.get("reach", 1.8)),
		"light": bool(it.get("light", false)), "usable": usable(id),
	}
