extends RefCounted
## The general of one side. It earns supply from its sectors, buys groups with it, spreads them
## over the front, defends what is under attack, and attacks wherever it is strong enough.
##
## Its sectors also fill a budget for the air, which it hires pilots with: many cheap Novices, a few
## expensive Aces, or something in between. air_wing.gd asks it whenever a flight is needed.

const BASE_INCOME := 1.1 # Supply per second.
const SECTOR_INCOME := 0.16
const FACTORY_INCOME := 0.55
const START_SHARE := 0.7 # Of the largest army, at the start of an operation.
const START_SUPPLY := 60.0
const FULL_SUPPLY := 200.0 # No more than this is saved up.
## With a full army and supply to spare, it pays for a push: for a while every group goes on with
## its attack against worse odds.
const PUSH_COST := 130.0
const PUSH_TIME := 80.0
const PUSH_REST := 80.0 # Seconds between two pushes, whatever the size of the army.
const PUSH_ODDS := 0.5 # Multiplies the strength that an attack needs.
## What it buys in turn. Every side gets the same.
const LAND_ORDER := ["armor", "infantry", "armor", "artillery", "infantry"]
const COMMIT := 1.15 # It attacks when it is this much stronger than the defenders.
const PATIENCE := 150.0 # Seconds after which it attacks anyway...
const LEAST := 0.6 # ...unless it is weaker than this.
const GIVE_UP := 0.3 # An attack under way is called off when it gets this weak.
const PLAN_TIME := 200.0 # Seconds before a post may look for another target.
const CROWD := 2600.0 # Metres that each group already at a post makes it look farther away.
const THREAT_RANGE := 3600.0
const GATHERED := 1500.0 # A group this close to its sector has arrived.
## Squadrons that gather over their airfield are sent off early if the enemy has come this far with
## taking a sector, and always if that is the headquarters.
const ALARM := 0.35
const VALUES := {"headquarters": 1.1, "base": 1.5, "factory": 1.6, "strongpoint": 1.0, "harbor": 1.1, "platform": 1.0}

const PILOT := preload("res://scripts/ai/enemy_pilot.gd")
const AIR_SHARE := 0.4 # What the air budget gets for each supply that the sectors are worth.
const AIR_START := 230.0
const AIR_FULL := 420.0
## The price of one pilot with an aircraft, and how much more the aircraft of some roles cost.
const PRICES := {PILOT.Skill.NOVICE: 10.0, PILOT.Skill.PILOT: 20.0, PILOT.Skill.VETERAN: 32.0, PILOT.Skill.ACE: 50.0, PILOT.Skill.DEVIL: 75.0}
const ROLE_PRICES := {"fighter": 1.0, "attacker": 1.2, "bomber": 1.5}
## Better pilots come in smaller flights. This is the share of the jets that a flight can have.
const FLIGHT_SHARES := {PILOT.Skill.NOVICE: 1.0, PILOT.Skill.PILOT: 0.75, PILOT.Skill.VETERAN: 0.6, PILOT.Skill.ACE: 0.4, PILOT.Skill.DEVIL: 0.3}
## Nobody wastes an Ace on bombs that a Veteran drops just as well.
const BEST := {"fighter": PILOT.Skill.DEVIL, "attacker": PILOT.Skill.ACE, "bomber": PILOT.Skill.VETERAN}
## How often it wants each skill if it believes in numbers, and if it believes in quality.
const NUMBERS := {PILOT.Skill.NOVICE: 6.0, PILOT.Skill.PILOT: 3.0, PILOT.Skill.VETERAN: 1.0, PILOT.Skill.ACE: 0.4, PILOT.Skill.DEVIL: 0.15}
const QUALITY := {PILOT.Skill.NOVICE: 0.3, PILOT.Skill.PILOT: 1.5, PILOT.Skill.VETERAN: 3.0, PILOT.Skill.ACE: 4.0, PILOT.Skill.DEVIL: 3.0}
const RICH := 0.6 # Share of the full budget from which it thinks more of quality.
const MOOD := 0.4 # How much being rich, or in a hurry, changes its belief.

var front: Node3D
var is_enemy: bool
var army: int # Groups it may have.
var income: float
var supply := START_SUPPLY
var air_income: float
var air_supply: float
## Its belief, from 0 for numbers to 1 for quality. Each general has another one.
var taste := randf()
## The sector its largest force is after, by domain: false for land and true for sea. May be missing.
var focus := {}

var _posts := {} # Group to the own sector on the front that it belongs to.
var _plans := {} # Own sector to what is attacked from there.
var _push_until := -INF
var _bought := 0


func _init(owner: Node3D, hostile: bool, groups: int, supply_scale: float, air_scale := 1.0) -> void:
	front = owner
	is_enemy = hostile
	army = groups
	income = supply_scale
	air_income = air_scale
	air_supply = AIR_START * air_scale


func troops(naval: bool) -> Array:
	return front.groups.filter(func(group): return not group.fixed and group.is_enemy == is_enemy and group.naval == naval)


## Supply per second.
func rate() -> float:
	return _worth() * income


func air_rate() -> float:
	return _worth() * AIR_SHARE * air_income


## What its sectors and factories bring in.
func _worth() -> float:
	var sum := BASE_INCOME
	for sector: RefCounted in front.sectors_of(is_enemy):
		sum += SECTOR_INCOME + (FACTORY_INCOME if sector.factory_runs() else 0.0)
	return sum


## The army that is there when the operation starts, spread over the front.
func muster() -> void:
	for naval: bool in [false, true]:
		var posts: Array = front.sectors_of(is_enemy).filter(func(sector): return sector.naval == naval)
		if posts.is_empty():
			continue
		var line := posts.filter(func(sector): return sector.is_front())
		if line.is_empty():
			line = posts
		for i in ceili(_limit(naval) * START_SHARE):
			var sector: RefCounted = line[i % line.size()]
			var kind: String = "flotilla" if naval else LAND_ORDER[i % LAND_ORDER.size()]
			var yaw: float = front.yaw_to_enemy(sector, is_enemy)
			var group: RefCounted = front.raise_group(kind, is_enemy, sector.at, yaw)
			group.sector = sector
			var at: Vector2 = sector.stand_point(group)
			for unit in group.units:
				unit.goal = at
			group.settle(at, yaw)
			for unit in group.units: # They stand in their places already.
				unit.deploy(unit.goal, yaw)
				unit.facing = yaw
				unit.draw()
			group._measure()


func _limit(naval: bool) -> int:
	var at_sea: bool = front.sectors.any(func(sector): return sector.naval)
	var on_land: bool = front.sectors.any(func(sector): return not sector.naval)
	if naval:
		return 0 if not at_sea else maxi(2, roundi(army * (0.3 if on_land else 0.65)))
	return army if on_land else 0


func is_pushing() -> bool:
	return front.battle.now < _push_until


## Whether jets have to go now, even if their squadron is not complete: for a push of the army, and
## when a sector is about to fall. Then flights also come from elsewhere instead of an airfield.
func needs_haste() -> bool:
	return is_pushing() or front.sectors_of(is_enemy).any(func(sector): return sector.contested \
		and (sector.progress > ALARM or sector == front.headquarters(is_enemy)))


func step(delta: float) -> void:
	supply += rate() * delta
	refund(air_rate() * delta)
	_buy()
	for naval: bool in [false, true]:
		if _limit(naval) > 0:
			_direct(naval)


# --- Pilots ---

static func price(role: String, skill: int) -> float:
	return PRICES[skill] * ROLE_PRICES[role]


## How many jets with such pilots fly together, out of "most".
static func flight_size(skill: int, most: int) -> int:
	return ceili(most * FLIGHT_SHARES[skill])


## The skill it would like next for an aircraft. In a hurry it thinks more of numbers, and wants nobody who has to
## gather first.
func choose_skill(role: String, aircraft: String, hurry: bool) -> int:
	var rich := air_supply > AIR_FULL * air_income * RICH
	var belief := clampf(taste + (MOOD if rich else 0.0) - (MOOD if hurry else 0.0), 0.0, 1.0)
	var best := mini(BEST[role], PILOT.best_for(aircraft))
	var odds := {}
	for skill: int in PRICES:
		if skill <= best and not (hurry and skill >= PILOT.Skill.ACE):
			odds[skill] = lerpf(NUMBERS[skill], QUALITY[skill], belief)
	var pick: float = randf() * odds.values().reduce(func(sum, one): return sum + one, 0.0)
	for skill: int in odds:
		pick -= odds[skill]
		if pick <= 0.0:
			return skill
	return PILOT.Skill.NOVICE


## Pay for a flight of up to "most" jets. Returns its skill and size, or nothing while it saves up
## for the one it wants. With "settle" it takes the best that the budget allows instead.
func hire(role: String, wanted: int, most: int, settle: bool) -> Dictionary:
	for skill: int in range(wanted, PILOT.Skill.OFF, -1):
		if pay(role, skill, flight_size(skill, most)):
			return {"skill": skill, "jets": flight_size(skill, most)}
		if not settle:
			return {}
	var few := mini(most, floori(air_supply / price(role, PILOT.Skill.NOVICE)))
	return {"skill": PILOT.Skill.NOVICE, "jets": few} if few > 0 and pay(role, PILOT.Skill.NOVICE, few) else {}


func pay(role: String, skill: int, jets: int) -> bool:
	var cost := price(role, skill) * jets
	if cost > air_supply:
		return false
	air_supply -= cost
	return true


func refund(amount: float) -> void:
	air_supply = minf(air_supply + amount, AIR_FULL * air_income)


# --- Buying ---

func _buy() -> void:
	var land := _limit(false) - troops(false).size()
	var sea := _limit(true) - troops(true).size()
	if land <= 0 and sea <= 0:
		supply = minf(supply, FULL_SUPPLY)
		if supply == FULL_SUPPLY and front.battle.now > _push_until + PUSH_REST:
			supply -= PUSH_COST
			_push_until = front.battle.now + PUSH_TIME
		return
	# Whichever lacks the larger share goes first.
	var naval := sea > 0 and (land <= 0 or sea / float(_limit(true)) > land / float(_limit(false)))
	var kind: String = "flotilla" if naval else LAND_ORDER[_bought % LAND_ORDER.size()]
	var cost: float = front.GROUP.KINDS[kind].cost
	if supply < cost:
		return
	var at: Variant = _muster_point(naval)
	if at == null:
		return
	supply -= cost
	if not naval:
		_bought += 1
	front.raise_group(kind, is_enemy, at, front._headings[is_enemy])


## Where new groups start: the sector nearest to the front that can raise some. Ships may also
## come in from the open sea.
func _muster_point(naval: bool) -> Variant:
	var best: RefCounted
	var least := INF
	var aim: RefCounted = focus.get(naval)
	for sector: RefCounted in front.sectors_of(is_enemy):
		if sector.naval != naval or not sector.raises_troops():
			continue
		var gap: float = sector.at.distance_to(aim.at) if aim else 0.0
		if gap < least:
			least = gap
			best = sector
	if best:
		return front.map.open_spot(best.at - Vector2(-sin(front._headings[is_enemy]), -cos(front._headings[is_enemy])) * 320.0, naval)
	if naval:
		var sea: Array = front.sectors.filter(func(sector): return sector.naval)
		return front.map.sea_entry(is_enemy, sea[0].at)
	return null


# --- Orders ---

## Every group has a post: one of the own sectors on the front. From each post the army attacks one
## of the neighbors as soon as it is strong enough there, so there is fighting in several places.
func _direct(naval: bool) -> void:
	var free := troops(naval)
	if free.is_empty():
		return
	var mine: Array = front.sectors_of(is_enemy).filter(func(sector): return sector.naval == naval)
	var posts: Array = mine.filter(func(sector): return sector.is_front())
	if posts.is_empty():
		_storm(naval, free)
		return
	for sector: RefCounted in mine:
		free = _defend(sector, free)
	_assign(naval, free, posts)
	var most := 0.0
	var leading: RefCounted
	for post: RefCounted in posts:
		var here := free.filter(func(group): return _posts.get(group) == post)
		if here.is_empty():
			continue
		for group: RefCounted in here:
			group.daring = is_pushing()
		var target := _choose_target(post, here)
		_lead(post, target, here)
		var weight := _sum(here)
		if target and weight > most:
			most = weight
			leading = target
	if leading:
		focus[naval] = leading


## Without a sector left, whoever remains goes for the nearest enemy one.
func _storm(naval: bool, free: Array) -> void:
	for group: RefCounted in free:
		var best: RefCounted
		for sector: RefCounted in front.sectors_of(not is_enemy):
			if sector.naval == naval and (best == null or group.place_2d().distance_to(sector.at) < group.place_2d().distance_to(best.at)):
				best = sector
		if best:
			group.go_to(best, true)
			focus[naval] = best


## Groups keep their post while it is on the front. Others go where they are close and needed.
func _assign(naval: bool, free: Array, posts: Array) -> void:
	for group: RefCounted in _posts.keys():
		if group.is_lost() or (group.naval == naval and not posts.has(_posts[group])):
			_posts.erase(group)
	for group: RefCounted in free:
		if _posts.has(group):
			continue
		var best: RefCounted
		var least := INF
		for post: RefCounted in posts:
			var crowd := _posts.keys().filter(func(other): return _posts[other] == post and other.rules.get("stays_back", false) == group.rules.get("stays_back", false)).size()
			var cost: float = group.place_2d().distance_to(post.at) + CROWD * crowd / _importance(post)
			if cost < least:
				least = cost
				best = post
		_posts[group] = best


## A post with valuable neighbors, or one that the enemy has gathered at, gets more groups.
func _importance(post: RefCounted) -> float:
	var most := 0.0
	for other: RefCounted in post.links:
		if other.is_enemy != is_enemy:
			most = maxf(most, VALUES[other.kind])
	return most * (1.5 if post.kind == "headquarters" or post.contested else 1.0)


## The groups at one post gather, and then attack together.
func _lead(post: RefCounted, target: RefCounted, here: Array) -> void:
	var guns := here.filter(func(group): return group.rules.get("stays_back", false))
	here = here.filter(func(group): return not group.rules.get("stays_back", false))
	for group: RefCounted in guns:
		if group.sector != post:
			group.go_to(post, false)
	if target == null:
		for group: RefCounted in here:
			group.go_to(post, false)
		return
	var ready := here.filter(func(group): return _is_near(group, post) or (group.attacking and group.sector == target))
	var odds := _sum(ready) / maxf(_defenders(target), 1.0)
	var plan: Dictionary = _plans[post]
	if plan.under_way:
		plan.under_way = odds > GIVE_UP
	elif not ready.is_empty():
		plan.under_way = odds > COMMIT * (PUSH_ODDS if is_pushing() else 1.0) or (odds > LEAST and front.battle.now - plan.since > PATIENCE)
	for group: RefCounted in here:
		if plan.under_way and ready.has(group):
			group.go_to(target, true)
		else:
			group.go_to(post, false)


func _is_near(group: RefCounted, sector: RefCounted) -> bool:
	return group.place_2d().distance_to(sector.at) < GATHERED


func _sum(list: Array) -> float:
	return list.reduce(func(sum, group): return sum + group.strength, 0.0)


## Send just enough of the free groups, nearest first, to a sector that is under attack. Returns
## those that are left.
func _defend(sector: RefCounted, free: Array) -> Array:
	var danger := 0.0
	for group: RefCounted in front.groups:
		if group.is_enemy != is_enemy and not group.fixed and group.naval == sector.naval and group.attacking \
				and (group.sector == sector or sector.contested) and group.place_2d().distance_to(sector.at) < THREAT_RANGE:
			danger += group.strength
	if danger == 0.0:
		return free
	danger -= sector.garrison.strength
	free = free.duplicate()
	free.sort_custom(func(a, b): return a.place_2d().distance_to(sector.at) < b.place_2d().distance_to(sector.at))
	while danger > 0.0 and not free.is_empty():
		var group: RefCounted = free.pop_front()
		danger -= group.strength
		group.go_to(sector, false)
	return free


## The neighbor to attack from a post: weak, close and worth having. It is kept for a while. There
## is none if the only neighbor is the headquarters and the time for that has not come.
func _choose_target(post: RefCounted, here: Array) -> RefCounted:
	var now: float = front.battle.now
	var plan: Dictionary = _plans.get(post, {})
	if plan and plan.target.is_enemy != is_enemy and (plan.under_way or now - plan.since < PLAN_TIME):
		return plan.target
	var best: RefCounted
	var least := INF
	for sector: RefCounted in post.links:
		if sector.is_enemy == is_enemy or (sector.kind in ["headquarters", "harbor"] and not _may_storm(sector.naval)):
			continue
		var cost: float = (8.0 + _defenders(sector) + sector.at.distance_to(post.at) * 0.002) / VALUES[sector.kind] * randf_range(0.85, 1.15)
		if plan and sector == plan.target:
			cost *= 1.4 # It has tried that one.
		if cost < least:
			least = cost
			best = sector
	if best == null:
		_plans.erase(post)
		return null
	_plans[post] = {"target": best, "since": now, "under_way": false}
	return best


## The last place of the enemy is only attacked by a side that holds most of the map.
func _may_storm(naval: bool) -> bool:
	var mine: int = front.sectors_of(is_enemy).filter(func(sector): return sector.naval == naval).size()
	var theirs: int = front.sectors_of(not is_enemy).filter(func(sector): return sector.naval == naval).size()
	return mine >= theirs * 2


func _defenders(sector: RefCounted) -> float:
	var sum: float = sector.garrison.strength
	for group: RefCounted in front.groups:
		if group.is_enemy != is_enemy and not group.fixed and group.naval == sector.naval and group.place_2d().distance_to(sector.at) < GATHERED:
			sum += group.strength
	return sum


## Forget everything, since groups and sectors refer to each other.
func dismiss() -> void:
	focus.clear()
	_posts.clear()
	_plans.clear()
