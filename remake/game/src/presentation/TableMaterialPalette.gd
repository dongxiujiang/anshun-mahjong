extends RefCounted

const FELT_SHADER = preload("res://src/presentation/TableFelt.gdshader")
const MotionConfig = preload("res://src/presentation/MotionConfig.gd")
const TableTheme = preload("res://src/presentation/TableTheme.gd")
const TileArt = preload("res://src/presentation/TileArt.gd")


static func build_surface(table) -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("#0e211d")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#fff6e4")
	environment.ambient_light_energy = 0.56
	table.camera.environment = environment
	table._felt_material = ShaderMaterial.new()
	table._felt_material.shader = FELT_SHADER
	table._felt_material.set_shader_parameter("half_side", table.table_edge())
	table._box("PlayingSurface", Vector3(0, -0.14, 0), Vector3(table.table_edge() * 2, 0.28, table.table_edge() * 2), table._felt_material)
	table._wood_material = StandardMaterial3D.new()
	table._wood_material.albedo_color = Color("#4d2f1c")
	table._wood_material.roughness = 0.44
	table._wood_material.metallic = 0.04
	table._trim_material = StandardMaterial3D.new()
	table._trim_material.albedo_color = Color("#b48f52")
	table._trim_material.roughness = 0.32
	table._trim_material.metallic = 0.65
	table._corner_material = StandardMaterial3D.new()
	table._corner_material.albedo_color = Color("#d1af68")
	table._corner_material.roughness = 0.28
	table._corner_material.metallic = 0.78


const KEY_LIGHT_ROTATION_DEG := Vector3(-61.0, -30.0, 0.0)
const RIM_LIGHT_ROTATION_DEG := Vector3(-38.0, 135.0, 0.0)


static func build_lights(table) -> void:
	var key := DirectionalLight3D.new()
	key.light_energy = 0.52
	key.shadow_opacity = 0.36
	key.shadow_blur = 1.35
	key.shadow_enabled = true
	key.directional_shadow_max_distance = 42.0
	table.add_child(key)
	table._key_light = key
	table._rim_light = DirectionalLight3D.new()
	table._rim_light.light_color = Color("#fff0d4")
	table._rim_light.light_energy = 0.08
	table._rim_light.shadow_enabled = false
	table._rim_light.visible = MotionConfig.is_detail(table.quality)
	table.add_child(table._rim_light)
	orient_lights(table)


static func orient_lights(table) -> void:
	var facing: Basis = table.Layout.facing(table.viewer)
	if is_instance_valid(table._key_light):
		table._key_light.basis = facing * Basis.from_euler(Vector3(
			deg_to_rad(KEY_LIGHT_ROTATION_DEG.x),
			deg_to_rad(KEY_LIGHT_ROTATION_DEG.y),
			deg_to_rad(KEY_LIGHT_ROTATION_DEG.z)
		))
	if is_instance_valid(table._rim_light):
		table._rim_light.basis = facing * Basis.from_euler(Vector3(
			deg_to_rad(RIM_LIGHT_ROTATION_DEG.x),
			deg_to_rad(RIM_LIGHT_ROTATION_DEG.y),
			deg_to_rad(RIM_LIGHT_ROTATION_DEG.z)
		))


static func apply_theme(table, table_theme_id: String, tile_back_id: String, back_style: String = "") -> void:
	table._table_theme_id = table_theme_id if TableTheme.TABLE_THEMES.has(table_theme_id) else "jade_classic"
	if not tile_back_id.is_empty():
		table._tile_back_id = tile_back_id if TableTheme.TILE_BACKS.has(tile_back_id) else "jade"
	TileArt.apply_back_theme(table._tile_back_id, back_style)
	var spec: Dictionary = TableTheme.table_data(table._table_theme_id)
	if table.camera.environment:
		table.camera.environment.background_color = Color("#102b24")
		table.camera.environment.ambient_light_color = spec.ambient
		table.camera.environment.ambient_light_energy = spec.ambient_energy
	if is_instance_valid(table._key_light):
		table._key_light.light_color = spec.key_color
		table._key_light.light_energy = spec.key_energy
	if table._felt_material != null:
		table._felt_material.set_shader_parameter("felt_center", spec.felt_center)
		table._felt_material.set_shader_parameter("felt_edge", spec.felt_edge)
		table._felt_material.set_shader_parameter("trim_gold", spec.trim_gold)
		table._felt_material.set_shader_parameter("half_side", table.table_edge())
	if table._wood_material != null:
		table._wood_material.albedo_color = spec.wood
		table._wood_material.roughness = spec.wood_roughness
	if table._trim_material != null:
		table._trim_material.albedo_color = spec.inlay
	if table._corner_material != null:
		table._corner_material.albedo_color = spec.corner_metal
	table.apply_quality(table.quality)


static func apply_quality(table) -> void:
	var detailed := MotionConfig.is_detail(table.quality)
	var soft_light := MotionConfig.is_soft(table.quality) and not MotionConfig.clear_priority
	var spec: Dictionary = TableTheme.table_data(table._table_theme_id)
	if is_instance_valid(table._key_light):
		table._key_light.shadow_enabled = detailed
		table._key_light.shadow_opacity = 0.36
		table._key_light.shadow_blur = 1.0 if MotionConfig.clear_priority else 1.35
		table._key_light.directional_shadow_max_distance = 42.0
		table._key_light.light_energy = spec.key_energy * (0.88 if detailed else 1.0)
		if soft_light:
			table._key_light.light_energy *= 0.72
			table._key_light.shadow_opacity = 0.24
	if is_instance_valid(table._rim_light):
		table._rim_light.visible = detailed
		table._rim_light.light_energy = 0.08 if detailed else 0.0
	if table._felt_material != null:
		table._felt_material.set_shader_parameter("detail_mode", 1.0 if detailed else 0.0)
	if table._wood_material != null:
		table._wood_material.clearcoat_enabled = detailed
		table._wood_material.clearcoat = 0.42 if detailed else 0.0
		table._wood_material.roughness = 0.28 if detailed else spec.wood_roughness
		if soft_light:
			table._wood_material.clearcoat = 0.18 if detailed else 0.0
			table._wood_material.roughness = 0.48 if detailed else 0.60
	if table._trim_material != null:
		table._trim_material.roughness = 0.18 if detailed else 0.32
		if soft_light:
			table._trim_material.roughness = 0.38 if detailed else 0.52
	if table._corner_material != null:
		table._corner_material.roughness = 0.14 if detailed else 0.28
	TileArt.apply_quality(MotionConfig.normalize_quality(table.quality))
	if table.camera.environment:
		table.camera.environment.reflected_light_source = Environment.REFLECTION_SOURCE_BG if detailed else Environment.REFLECTION_SOURCE_DISABLED
		table.camera.environment.tonemap_mode = Environment.TONE_MAPPER_ACES if detailed else Environment.TONE_MAPPER_LINEAR
		# Keep detail exposure balanced and bright enough for crisp tile readability under ACES.
		table.camera.environment.tonemap_white = 2.2 if detailed else 1.0
		table.camera.environment.tonemap_exposure = 0.75 if detailed else 1.0
		table.camera.environment.ambient_light_energy = spec.ambient_energy * (0.88 if detailed else 1.0)
		if soft_light:
			table.camera.environment.ambient_light_energy *= 1.12
