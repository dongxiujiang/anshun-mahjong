extends RefCounted

const Tiles := preload("res://src/anshun/scoring/Tiles.gd")
## Exact normal-hand distance, with cached suit decompositions and seven pairs.
## Caches are per calling thread: the authority may run AI in a worker while
## the main thread still evaluates legal human actions.
static var _thread_caches := {}
static var _thread_cache_mutex := Mutex.new()

static func _thread_cache() -> Dictionary:
	var id := OS.get_thread_caller_id()
	_thread_cache_mutex.lock()
	if not _thread_caches.has(id):
		_thread_caches[id] = {"cache": {}, "suit": {}}
	var local: Dictionary = _thread_caches[id]
	_thread_cache_mutex.unlock()
	return local

## 短期排序线程退出前释放自己的缓存，不影响主线程或AI线程。
static func release_thread_cache() -> void:
	_thread_cache_mutex.lock()
	_thread_caches.erase(OS.get_thread_caller_id())
	_thread_cache_mutex.unlock()

static func shanten(concealed: Array, melds: Array) -> int:
	var open_melds := melds.size()
	if open_melds > 4: return 8
	var local := _thread_cache()
	var cache: Dictionary = local.cache
	var counts := Tiles.hand_to_counts_array(concealed)
	var wan: Variant = _suit_key(counts, 0)
	var tiao: Variant = _suit_key(counts, 9)
	var tong: Variant = _suit_key(counts, 18)
	var key: Variant = Vector4i(wan, tiao, tong, open_melds) if wan is int and tiao is int and tong is int else [wan, tiao, tong, open_melds]
	if cache.has(key):
		return cache[key]
	# Only the largest partial count per (complete meld count, head-pair count)
	# matters. Reuse suit decompositions across hypothetical draws/discards.
	var combined := _empty_states()
	combined[2 * open_melds] = 0
	for suit in 3:
		var states := _suit_states(counts, 9 * suit, key[suit], local.suit)
		var next := _empty_states()
		for left in 10:
			if combined[left] < 0: continue
			for right in 10:
				if states[right] < 0: continue
				var completed: int = left / 2 + right / 2
				var heads := left % 2 + right % 2
				if completed > 4 or heads > 1: continue
				var target := 2 * completed + heads
				next[target] = maxi(next[target], combined[left] + states[right])
		combined = next
	var result := 8
	for index in 10:
		if combined[index] >= 0:
			var completed: int = index / 2
			result = mini(result, 8 - 2 * completed - mini(combined[index], 4 - completed) - index % 2)
	if melds.is_empty():
		var pairs := 0
		for count in counts:
			pairs += int(count) / 2
		result = mini(result, 6 - mini(7, pairs))
	if cache.size() > 24000:
		cache.clear()
	cache[key] = result
	return result

static func _empty_states() -> Array[int]:
	var states: Array[int] = []
	states.resize(10)
	states.fill(-1)
	return states

static func _suit_key(counts: Array, offset: int) -> Variant:
	var key := 0
	for index in range(offset, offset + 9):
		var count: int = counts[index]
		# Settlement can test a hypothetical fifth copy. Keep it distinct from radix-5 carry.
		if count > 4:
			var extended: Array[int] = []
			for rank in range(offset, offset + 9):
				extended.append(counts[rank])
			return extended
		key = key * 5 + count
	return key

static func _suit_states(counts: Array, offset: int, key: Variant, cache: Dictionary) -> Array[int]:
	if cache.has(key): return cache[key]
	var states := _empty_states()
	_search(counts, offset + 9, offset, 0, 0, 0, states)
	if cache.size() >= 6000: cache.clear()
	cache[key] = states
	return states

static func _search(counts: Array, end: int, start: int, melds: int, partials: int, pair: int, states: Array[int]) -> void:
	if melds > 4:
		return
	var index := start
	while index < end and counts[index] == 0:
		index += 1
	if index == end:
		var target := 2 * melds + pair
		states[target] = maxi(states[target], partials)
		return
	if counts[index] >= 3:
		counts[index] -= 3
		_search(counts, end, index, melds + 1, partials, pair, states)
		counts[index] += 3
	if index + 2 < end and counts[index + 1] > 0 and counts[index + 2] > 0:
		counts[index] -= 1
		counts[index + 1] -= 1
		counts[index + 2] -= 1
		_search(counts, end, index, melds + 1, partials, pair, states)
		counts[index] += 1
		counts[index + 1] += 1
		counts[index + 2] += 1
	if counts[index] >= 2:
		counts[index] -= 2
		if pair == 0:
			_search(counts, end, index, melds, partials, 1, states)
		_search(counts, end, index, melds, partials + 1, pair, states)
		counts[index] += 2
	for offset in [1, 2]:
		if index + offset < end and counts[index + offset] > 0:
			counts[index] -= 1
			counts[index + offset] -= 1
			_search(counts, end, index, melds, partials + 1, pair, states)
			counts[index] += 1
			counts[index + offset] += 1
	counts[index] -= 1
	_search(counts, end, index, melds, partials, pair, states)
	counts[index] += 1
