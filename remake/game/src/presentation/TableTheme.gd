extends RefCounted
## 牌桌桌布、边框与牌背的新中式主题定义。只影响视觉材质，不改变任何牌桌物理坐标或规则。

const TABLE_ORDER := ["jade_classic", "walnut_classic", "obsidian_gold", "bamboo_mist", "indigo_ginkgo", "plum_lacquer"]
const RANDOM_TABLE := "random"
const TABLE_OPTION_ORDER := [RANDOM_TABLE] + TABLE_ORDER
const TILE_BACK_ORDER := ["jade", "amber", "porcelain", "cinnabar", "apricot_glaze", "celadon"]
const TILE_BACK_STYLES := {"legacy": "旧版牌背", "carved": "新版牌背"}

const TABLE_THEMES := {
	"jade_classic": {
		"label": "翠玉雅轩",
		"bg": Color("#9e988a"),
		"felt_center": Color("#326858"),
		"felt_edge": Color("#214c41"),
		"trim_gold": Color("#b99b61"),
		"wood": Color("#573824"),
		"wood_roughness": 0.44,
		"inlay": Color("#ac8c56"),
		"corner_metal": Color("#c2a066"),
		"ambient": Color("#fff6e4"),
		"ambient_energy": 0.62,
		"key_color": Color("#fffaf0"),
		"key_energy": 0.52,
		"hub_plate": Color("#173a48"),
		"hub_rim": Color("#c7a258"),
		"hub_glow": Color("#ffcf6e"),
	},
	"walnut_classic": {
		"label": "胡桃古韵",
		"bg": Color("#9c8f7f"),
		"felt_center": Color("#6c5745"),
		"felt_edge": Color("#4e3d31"),
		"trim_gold": Color("#ccaa77"),
		"wood": Color("#48291f"),
		"wood_roughness": 0.40,
		"inlay": Color("#b48a60"),
		"corner_metal": Color("#c79764"),
		"ambient": Color("#ffefd6"),
		"ambient_energy": 0.62,
		"key_color": Color("#fff2dd"),
		"key_energy": 0.54,
		"hub_plate": Color("#241812"),
		"hub_rim": Color("#cfa158"),
		"hub_glow": Color("#ffd075"),
	},
	"obsidian_gold": {
		"label": "墨韵鎏金",
		"bg": Color("#969187"),
		"felt_center": Color("#454a53"),
		"felt_edge": Color("#292e38"),
		"trim_gold": Color("#d8ae66"),
		"wood": Color("#27232b"),
		"wood_roughness": 0.36,
		"inlay": Color("#a68a56"),
		"corner_metal": Color("#d3b376"),
		"ambient": Color("#f4f6ff"),
		"ambient_energy": 0.62,
		"key_color": Color("#fffaf2"),
		"key_energy": 0.52,
		"hub_plate": Color("#141a1d"),
		"hub_rim": Color("#dfb96d"),
		"hub_glow": Color("#ffd97d"),
	},
	"bamboo_mist": {
		"label": "松竹清风",
		"bg": Color("#aaa995"),
		"felt_center": Color("#5b7050"),
		"felt_edge": Color("#3d5240"),
		"trim_gold": Color("#b6b181"),
		"wood": Color("#735735"),
		"wood_roughness": 0.48,
		"inlay": Color("#b6b17f"),
		"corner_metal": Color("#c4bc8c"),
		"ambient": Color("#f6fff7"),
		"ambient_energy": 0.62,
		"key_color": Color("#fafff5"),
		"key_energy": 0.50,
		"hub_plate": Color("#173631"),
		"hub_rim": Color("#b4bf96"),
		"hub_glow": Color("#e8e49c"),
	},
	"indigo_ginkgo": {
		"label": "霁蓝银杏",
		"bg": Color("#b8ad97"),
		"felt_center": Color("#426382"),
		"felt_edge": Color("#2e425f"),
		"trim_gold": Color("#c9b385"),
		"wood": Color("#3a3b44"),
		"wood_roughness": 0.50,
		"inlay": Color("#a78f61"),
		"corner_metal": Color("#c5b187"),
		"ambient": Color("#f3f5fa"),
		"ambient_energy": 0.62,
		"key_color": Color("#fff6e8"),
		"key_energy": 0.51,
		"hub_plate": Color("#293647"),
		"hub_rim": Color("#baa06c"),
		"hub_glow": Color("#efd59b"),
	},
	"plum_lacquer": {
		"label": "梅染漆案",
		"bg": Color("#aaaeb0"),
		"felt_center": Color("#754954"),
		"felt_edge": Color("#55313e"),
		"trim_gold": Color("#c9a39a"),
		"wood": Color("#422a32"),
		"wood_roughness": 0.46,
		"inlay": Color("#a76c72"),
		"corner_metal": Color("#c39993"),
		"ambient": Color("#f8f3f1"),
		"ambient_energy": 0.62,
		"key_color": Color("#faf6f3"),
		"key_energy": 0.51,
		"hub_plate": Color("#42313d"),
		"hub_rim": Color("#bb9686"),
		"hub_glow": Color("#efd1b6"),
	},
}

const TILE_BACKS := {
	"jade": {
		"label": "翡翠玉背（默认）",
		"back": Color(0.18, 0.58, 0.32, 1.0),
		"carved": Color("#507f64"),
		"ivory": Color(0.99, 0.98, 0.94, 1.0),
	},
	"amber": {
		"label": "琥珀鎏金",
		"back": Color(0.62, 0.41, 0.14, 1.0),
		"carved": Color("#a27d48"),
		"ivory": Color(0.99, 0.97, 0.91, 1.0),
	},
	"porcelain": {
		"label": "青花瓷蓝",
		"back": Color(0.15, 0.33, 0.56, 1.0),
		"carved": Color("#536c95"),
		"ivory": Color(0.97, 0.98, 0.99, 1.0),
	},
	"cinnabar": {
		"label": "朱砂赤玉",
		"back": Color(0.56, 0.17, 0.15, 1.0),
		"carved": Color("#964e50"),
		"ivory": Color(0.99, 0.96, 0.91, 1.0),
	},
	"apricot_glaze": {
		"label": "杏陶暖釉",
		"back": Color("#d58c64"),
		"carved": Color("#c79578"),
		"ivory": Color("#f7eddf"),
	},
	"celadon": {
		"label": "月白青瓷",
		"back": Color("#4b8f82"),
		"carved": Color("#73a69a"),
		"ivory": Color("#eef3ef"),
	},
}

static func table_data(id: String) -> Dictionary:
	return TABLE_THEMES.get(id, TABLE_THEMES.jade_classic)

static func tile_back_data(id: String) -> Dictionary:
	return TILE_BACKS.get(id, TILE_BACKS.jade)

static func tile_back_color(id: String, style: String) -> Color:
	var data := tile_back_data(id)
	return data.carved if style == "carved" else data.back

static func table_labels() -> Array:
	return TABLE_OPTION_ORDER.map(func(id): return "百变牌桌" if id == RANDOM_TABLE else TABLE_THEMES[id].label)

static func tile_back_labels() -> Array:
	return TILE_BACK_ORDER.map(func(id): return TILE_BACKS[id].label)
