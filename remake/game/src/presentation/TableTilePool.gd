extends RefCounted

const TileArt = preload("res://src/presentation/TileArt.gd")
const Wall = preload("res://src/domain/Wall.gd")


static func prewarm_tiles(parent: Node3D, pool: Array[MeshInstance3D], placed: int, amount: int) -> void:
	for i in mini(amount, Wall.COUNT - placed - pool.size()):
		var node := MeshInstance3D.new()
		node.mesh = TileArt.mesh("")
		node.material_override = TileArt.material(false)
		node.hide()
		parent.add_child(node)
		pool.append(node)


static func acquire(parent: Node3D, pool: Array[MeshInstance3D]) -> MeshInstance3D:
	var node: MeshInstance3D
	if pool.is_empty():
		node = MeshInstance3D.new()
		parent.add_child(node)
	else:
		node = pool.pop_back()
		node.show()
	return node


static func update_node(table, node: MeshInstance3D, value: String, zone: String) -> void:
	if node.get_meta("value", "unset") != value:
		node.mesh = TileArt.mesh(value)
		node.material_override = table._material(value)
		node.set_meta("value", value)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if zone in ["wall", "discard"] else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	node.set_meta("zone", zone)


static func recycle(node: MeshInstance3D, pool: Array[MeshInstance3D]) -> void:
	node.hide()
	for field in node.get_meta_list(): node.remove_meta(field)
	pool.append(node)
