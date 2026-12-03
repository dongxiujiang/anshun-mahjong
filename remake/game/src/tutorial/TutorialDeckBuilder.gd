extends RefCounted
## 按教学剧本精准构造合法的 108 张初始牌墙，并保证 TileCatalog.valid_deck 为真。

const Catalog := preload("res://src/domain/TileCatalog.gd")
const Wall := preload("res://src/domain/Wall.gd")
const Seats := preload("res://src/domain/Seats.gd")
const Tiles := preload("res://src/anshun/scoring/Tiles.gd")

const CN_NUMS := ["", "一", "二", "三", "四", "五", "六", "七", "八", "九"]
const CN_SUITS := {"wan": "万", "tiao": "条", "tong": "筒"}


static func tile_name(val: String) -> String:
	if val.is_empty():
		return ""
	var s: String = Tiles.suit(val)
	var r: int = Tiles.rank(val)
	if r in range(1, 10) and CN_SUITS.has(s):
		return CN_NUMS[r] + str(CN_SUITS[s])
	return val


static func tiles_summary(vals: Array) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for v in vals:
		parts.append(tile_name(str(v)))
	return " ".join(parts)


static func build_deck(
	dealer: int,
	red: int,
	seat_hands: Array,
	head_draws: Array,
	tail_draws: Array = []
) -> Array:
	if dealer not in range(4) or red not in range(1, 7):
		return []
	var ref_wall := Wall.new(Catalog.values(1))
	if not ref_wall.open(dealer, red):
		return []

	var seat_slots := [[], [], [], []]
	for amount in [4, 4, 4, 1]:
		var seat: int = dealer
		for _p in 4:
			for _t in amount:
				var sid: int = ref_wall.take_head()
				if sid < 0:
					return []
				seat_slots[seat].append(sid)
			seat = Seats.next(seat)

	var head_slots: Array[int] = []
	for _i in head_draws.size():
		var hid: int = ref_wall.take_head()
		if hid < 0:
			return []
		head_slots.append(hid)

	var tail_slots: Array[int] = []
	for _i in tail_draws.size():
		var tid: int = ref_wall.take_tail()
		if tid < 0 or tid in head_slots:
			return []
		tail_slots.append(tid)

	var deck: Array = []
	deck.resize(Wall.COUNT)
	deck.fill("")

	var pool := {}
	for v in Tiles.all_values():
		pool[v] = 4

	var take_from_pool := func(tile_val: String) -> bool:
		var left: int = int(pool.get(tile_val, 0))
		if left <= 0:
			return false
		pool[tile_val] = left - 1
		return true

	# 1) Fixed initial hands (up to 13 tiles per seat)
	for s in mini(4, seat_hands.size()):
		var req: Array = seat_hands[s]
		if req.size() > 13:
			return []
		for i in req.size():
			var tv: String = str(req[i])
			if not take_from_pool.call(tv):
				return []
			deck[int(seat_slots[s][i])] = tv

	# 2) Scripted head & tail draws
	for i in head_draws.size():
		var tv: String = str(head_draws[i])
		if not take_from_pool.call(tv):
			return []
		deck[head_slots[i]] = tv

	for i in tail_draws.size():
		var tv: String = str(tail_draws[i])
		if not take_from_pool.call(tv):
			return []
		deck[tail_slots[i]] = tv

	# 3) Fill remaining empty slots from remaining pool tiles (shuffled deterministically to reduce accidental melds)
	var leftover: Array[String] = []
	for v in Tiles.all_values():
		for _c in int(pool.get(v, 0)):
			leftover.append(v)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261203 ^ (dealer * 101 + red * 17)
	for i in range(leftover.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp: String = leftover[i]
		leftover[i] = leftover[j]
		leftover[j] = tmp

	var li := 0
	for slot in Wall.COUNT:
		if str(deck[slot]).is_empty():
			if li >= leftover.size():
				return []
			deck[slot] = leftover[li]
			li += 1

	if not Catalog.valid_deck(deck):
		return []
	return deck
