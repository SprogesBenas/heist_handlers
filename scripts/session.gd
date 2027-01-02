extends RefCounted
# Phase 11: the session loop (several heists in a row), the earnings and the shop.
#
# One heist at a time: after each heist the team earns money, the host spends it in the shop (scenes/shop.tscn) and everybody goes
# back to the waiting room, where the host picks the level and starts the next heist. The money and the items the team bought stay
# for as long as the group stays together (Net.session is cleared when somebody leaves). Each heist after the first is a little
# harder (up to DIFFICULTY_STEPS_MAX heists), and the roles move one step on every time.
#
# The state is a plain Dictionary (Net.session) so it can be sent to everybody in one RPC. Every function here is static.
# ALL the numbers of this phase are in this file: prices, earnings, what an item does, how fast the difficulty rises.

const Items := preload("res://scripts/items.gd")
const START_MONEY := 0              # money of a new team (raise it to try the shop)
const DIFFICULTY_STEPS_MAX := 3     # the difficulty stops rising after this many heists

# ----- earnings -----
const EARN_WIN := 400                # for a completed heist
const EARN_TIME_PER_SECOND := 0.5    # ...plus this for every second that was left on the clock
const EARN_NO_ALARM := 150           # ...plus this when there was no alarm at all
const EARN_ALARM_COST := 60          # ...minus this for every alarm point
const EARN_LOSS := 0                 # a failed heist pays nothing
const EARN_WIN_MIN := 100            # a completed heist always pays at least this

# ----- difficulty: every heist after the first is a bit harder (heist index 0, 1, 2 ... counted since the group formed) -----
const GUARD_SPEED_PER_HEIST := 0.07  # guards are this much faster (x 1.07, 1.14 ...), on top of the player-count scaling
const EVENT_RATE_PER_HEIST := 0.20   # sabotage events come this much more often
const TIME_LOSS_PER_HEIST := 0.07    # the time limit is this much shorter
const TIME_FACTOR_MIN := 0.7

# ----- the item shop -----
# The shop sells ITEMS in four categories. You own one item per category (the best one you bought; at the start the "stock" one).
# Buying a better item replaces the old one: it is a different product ("Mic 3000"), not an upgrade of the old one.
# tier 1, 2, 3 = how good it is; an item can only be bought if it is better than what you own.
const CATEGORIES := {
	"bodycam": {"name": "Bodycam", "stock": "Stock bodycam"},
	"cables": {"name": "Cables", "stock": "Tangled old cables"},
	"mic": {"name": "Microphone", "stock": "Stock microphone"},
	"cooling": {"name": "Cooling", "stock": "Open window"},
}
const CATEGORY_ORDER := ["bodycam", "cables", "mic", "cooling"]
const ITEMS := [
	{"id": "cam_lite", "cat": "bodycam", "tier": 1, "name": "CamLite 240", "price": 300, "info": "A sharper, smoother Runner feed."},
	{"id": "cam_view", "cat": "bodycam", "tier": 2, "name": "ViewMax 320", "price": 500, "info": "Even sharper, much less grain."},
	{"id": "cam_hawk", "cat": "bodycam", "tier": 3, "name": "Hawkeye 480", "price": 800, "info": "The best feed money can buy."},
	{"id": "cable_braid", "cat": "cables", "tier": 1, "name": "Braided Cable", "price": 250, "info": "The mic cable gets unplugged 30% less often."},
	{"id": "cable_ti", "cat": "cables", "tier": 2, "name": "Titanium Cable XL", "price": 450, "info": "The mic cable gets unplugged 60% less often."},
	{"id": "cable_9000", "cat": "cables", "tier": 3, "name": "Unplug-Proof 9000", "price": 700, "info": "The mic cable gets unplugged 90% less often."},
	{"id": "mic_1000", "cat": "mic", "tier": 1, "name": "Mic 1000", "price": 250, "info": "Guards hear the Runner only when he is 3 dB louder."},
	{"id": "mic_2000", "cat": "mic", "tier": 2, "name": "Mic 2000", "price": 450, "info": "Guards hear the Runner only when he is 6 dB louder."},
	{"id": "mic_3000", "cat": "mic", "tier": 3, "name": "Mic 3000", "price": 700, "info": "Guards hear the Runner only when he is 9 dB louder."},
	{"id": "cool_fan", "cat": "cooling", "tier": 1, "name": "Desk Fan", "price": 250, "info": "The PC overheats 35% less often."},
	{"id": "cool_water", "cat": "cooling", "tier": 2, "name": "Water Cooling Kit", "price": 450, "info": "The PC overheats 70% less often."},
	{"id": "cool_ln2", "cat": "cooling", "tier": 3, "name": "Liquid Nitrogen Rig", "price": 700, "info": "The PC hardly ever overheats (90% less)."},
]
const CABLES_WEIGHT_CUT := 0.30      # per tier
const COOLING_WEIGHT_CUT := 0.35     # per tier
const MIC_DB_PER_TIER := 3.0
const BODYCAM_BASE_QUALITY := 0      # feed quality level with the stock bodycam (0 = worst, 3 = best)

static func new_state() -> Dictionary:
	return {"active": true, "heist": 0, "money": START_MONEY, "stash": [], "hands": {}, "total_earned": 0, "total_spent": 0, "gear": {"bodycam": 0, "cables": 0, "mic": 0, "cooling": 0},
		"settled": -1, "last_earn": 0, "last_won": false, "history": []}

static func is_active(s: Dictionary) -> bool:
	return bool(s.get("active", false))

# the heist that is running / just ended has this number (0-based); the session is over when the last one has been played
static func heist_index(s: Dictionary) -> int:
	return int(s.get("heist", 0))

static func steps(s: Dictionary) -> int:
	return mini(heist_index(s), DIFFICULTY_STEPS_MAX)

static func is_settled(s: Dictionary) -> bool:
	return int(s.get("settled", -1)) == heist_index(s)

# ----- difficulty -----
static func guard_speed_factor(s: Dictionary) -> float:
	return 1.0 + GUARD_SPEED_PER_HEIST * steps(s) if is_active(s) else 1.0

static func event_rate_factor(s: Dictionary) -> float:
	return 1.0 + EVENT_RATE_PER_HEIST * steps(s) if is_active(s) else 1.0

static func time_factor(s: Dictionary) -> float:
	return maxf(1.0 - TIME_LOSS_PER_HEIST * steps(s), TIME_FACTOR_MIN) if is_active(s) else 1.0

# ----- what the items do -----
static func item(id: String) -> Dictionary:
	for it in ITEMS:
		if it["id"] == id:
			return it
	return {}

# the tier of the item you own in a category (0 = the stock one)
static func gear_tier(s: Dictionary, cat: String) -> int:
	return int((s.get("gear", {}) as Dictionary).get(cat, 0))

# the name of the item you own in a category
static func owned_name(s: Dictionary, cat: String) -> String:
	var t := gear_tier(s, cat)
	for it in ITEMS:
		if it["cat"] == cat and it["tier"] == t:
			return it["name"]
	return CATEGORIES[cat]["stock"]

static func feed_quality(s: Dictionary) -> int:
	return BODYCAM_BASE_QUALITY + gear_tier(s, "bodycam")

static func mic_weight_factor(s: Dictionary) -> float:
	return maxf(1.0 - CABLES_WEIGHT_CUT * gear_tier(s, "cables"), 0.1)

static func heat_weight_factor(s: Dictionary) -> float:
	return maxf(1.0 - COOLING_WEIGHT_CUT * gear_tier(s, "cooling"), 0.1)

static func mic_db(s: Dictionary) -> float:
	return MIC_DB_PER_TIER * gear_tier(s, "mic")

# ----- money -----
static func earnings(won: bool, time_left: float, alarms: int) -> int:
	if not won:
		return EARN_LOSS
	var e := EARN_WIN + roundi(maxf(time_left, 0.0) * EARN_TIME_PER_SECOND) - EARN_ALARM_COST * alarms
	if alarms == 0:
		e += EARN_NO_ALARM
	return maxi(e, EARN_WIN_MIN)

# 0 = can buy, 1 = you own it, 2 = you own a better one, 3 = not enough money
static func item_status(s: Dictionary, id: String) -> int:
	var it := item(id)
	var own := gear_tier(s, it["cat"])
	if own == int(it["tier"]):
		return 1
	if own > int(it["tier"]):
		return 2
	if int(s.get("money", 0)) < int(it["price"]):
		return 3
	return 0

static func can_buy(s: Dictionary, id: String) -> bool:
	return not item(id).is_empty() and item_status(s, id) == 0

# returns the new state (the old one is not changed). The new item replaces the one you had in that category.
static func buy(s: Dictionary, id: String) -> Dictionary:
	if not can_buy(s, id):
		return s
	var it := item(id)
	var n := s.duplicate(true)
	n["money"] = int(n["money"]) - int(it["price"])
	n["total_spent"] = int(n["total_spent"]) + int(it["price"])
	n["gear"][it["cat"]] = int(it["tier"])
	return n

# the heist is over: pay the team (once per heist)
static func settle(s: Dictionary, won: bool, time_left: float, alarms: int) -> Dictionary:
	if is_settled(s):
		return s
	var n := s.duplicate(true)
	var e := earnings(won, time_left, alarms)
	n["money"] = int(n["money"]) + e
	n["total_earned"] = int(n["total_earned"]) + e
	n["settled"] = heist_index(s)
	n["last_earn"] = e
	n["last_won"] = won
	n["history"].append({"won": won, "earned": e, "alarms": alarms})
	return n

static func next_heist(s: Dictionary) -> Dictionary:
	var n := s.duplicate(true)
	n["heist"] = heist_index(s) + 1
	return n

# ----- roles -----
# Everybody moves one role further each heist: the Runner becomes the Navigator, the Navigator the Eyes, ..., the last Handler the Runner.
# role_names = the roles in use, in order, e.g. ["Runner", "Navigator", "Eyes"]. If somebody has no known role (someone joined or left),
# everybody is simply given a role in the order of their id.
static func rotated_roles(current: Dictionary, player_ids: Array, role_names: Array) -> Dictionary:
	var n := role_names.size()
	var out := {}
	var ok := current.size() == player_ids.size()
	if ok:
		for id in player_ids:
			if not current.has(id) or role_names.find(current[id]) == -1:
				ok = false
	if ok:
		for id in player_ids:
			out[id] = role_names[(role_names.find(current[id]) + 1) % n]
		return out
	var ids := player_ids.duplicate()
	ids.sort()
	for i in ids.size():
		out[ids[i]] = role_names[i % n]
	return out

# the text under the HEIST COMPLETE / FAILED message
static func result_text(s: Dictionary) -> String:
	if not is_active(s):
		return ""
	var t := "\nHeist %d" % (heist_index(s) + 1)
	if is_settled(s):
		t += "   Earned: $%d   Team money: $%d" % [int(s["last_earn"]), int(s["money"])]
	return t

# ----- items (items.gd): the team's "stash" (waiting room box, no limit) and each player's three slots ("hands") -----
static func stash(s: Dictionary) -> Array:
	return s.get("stash", [])

static func hands(s: Dictionary, id: int) -> Array:
	return (s.get("hands", {}) as Dictionary).get(id, ["", "", ""])

static func buy_item(s: Dictionary, item: String) -> Dictionary:
	var it := Items.get_item(item)
	if it.is_empty() or int(s.get("money", 0)) < int(it["price"]):
		return s
	var n := s.duplicate(true)
	n["money"] = int(n["money"]) - int(it["price"])
	n["total_spent"] = int(n["total_spent"]) + int(it["price"])
	n["stash"].append(item)
	return n

static func take(s: Dictionary, id: int, item: String) -> Dictionary:
	var slot := hands(s, id).find("")
	if slot < 0 or not stash(s).has(item):
		return s
	var n := s.duplicate(true)
	n["stash"].erase(item)
	var h: Array = hands(n, id).duplicate()
	h[slot] = item
	n["hands"][id] = h
	return n

# empties a slot; back = the thing returns to the stash, otherwise it was used up
static func empty_slot(s: Dictionary, id: int, slot: int, back: bool) -> Dictionary:
	if slot < 0 or slot >= Items.BAG_SIZE or hands(s, id)[slot] == "":
		return s
	var n := s.duplicate(true)
	var h: Array = hands(n, id).duplicate()
	if back:
		n["stash"].append(h[slot])
	h[slot] = ""
	n["hands"][id] = h
	return n

# nothing that was not used gets lost
static func return_all(s: Dictionary) -> Dictionary:
	var n := s.duplicate(true)
	for id in n.get("hands", {}):
		for item in n["hands"][id]:
			if item != "":
				n["stash"].append(item)
	n["hands"] = {}
	return n

# caught: what he carried is gone
static func lose(s: Dictionary, id: int) -> Dictionary:
	var n := s.duplicate(true)
	(n.get("hands", {}) as Dictionary).erase(id)
	return n
