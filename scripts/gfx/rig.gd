# A skeleton that takes its pose from a tree of pivots.
# Use as:  const RigM = preload("res://scripts/gfx/rig.gd")
#
# The actors are animated in code by turning pivots (plain Node3Ds made with B.pivot()).
# A Rig mirrors those pivots as the bones of a Skeleton3D, so that one skinned mesh can
# bend smoothly at every joint while the animation code stays exactly as it was:
#
#   var rig := RigM.Rig.new(root)                 # the skeleton hangs under `root`
#   rig.bone("body", body)                        # a bone that follows a pivot
#   rig.bone("neck", neck, "body")                # ...whose parent bone is "body"
#   rig.extra("lid_l", "head", rest)              # a bone posed by hand with set_pose()
#   rig.attach(mesh, material)                    # the skinned mesh
#   rig.sync()                                    # every frame, after the pivots have moved
#
# The pose of the pivots when bone() is called is the rest pose the mesh was modelled in.
extends RefCounted


class Rig:
	var skel := Skeleton3D.new()
	var mesh: MeshInstance3D
	var index := {}
	var _nodes: Array = []   # per bone: the pivot it follows, or null
	var _chains: Array = []  # per bone: pivots between it and its parent bone's pivot (nearest first)
	var _anchors: Array = [] # per bone: the pivot its child bones are measured from
	var _root: Node3D

	func _init(root: Node3D) -> void:
		_root = root
		skel.name = "Skeleton"
		root.add_child(skel)

	## Transform of `node` in the space of `upto` (an ancestor), from the pivots' own transforms.
	static func relative(node: Node3D, upto: Node3D) -> Transform3D:
		var t := node.transform
		var p = node.get_parent()
		while p != null and p != upto:
			t = (p as Node3D).transform * t
			p = p.get_parent()
		return t

	func bone(name: String, node: Node3D, parent := "") -> int:
		var i := skel.add_bone(name)
		index[name] = i
		if node == _root:
			# The root pivot itself: the skeleton already hangs on it, so this bone never moves.
			_nodes.append(null)
			_anchors.append(node)
			_chains.append([])
			return i
		var parent_node: Node3D = _root
		if parent != "":
			skel.set_bone_parent(i, index[parent])
			parent_node = _anchors[index[parent]]
		var chain: Array = []
		var p = node.get_parent()
		while p != null and p != parent_node:
			chain.append(p)
			p = p.get_parent()
		assert(p == parent_node, "bone %s: its pivot is not under the pivot of %s" % [name, parent])
		_nodes.append(node)
		_anchors.append(node)
		_chains.append(chain)
		var rest := relative(node, parent_node)
		skel.set_bone_rest(i, rest)
		skel.set_bone_pose(i, rest)
		return i

	## A bone with no pivot: pose it with set_pose().
	func extra(name: String, parent: String, rest: Transform3D) -> int:
		var i := skel.add_bone(name)
		index[name] = i
		if parent != "":
			skel.set_bone_parent(i, index[parent])
		_nodes.append(null)
		_anchors.append(null)
		_chains.append([])
		skel.set_bone_rest(i, rest)
		skel.set_bone_pose(i, rest)
		return i

	func set_pose(i: int, t: Transform3D) -> void:
		skel.set_bone_pose(i, t)

	func rest(i: int) -> Transform3D:
		return skel.get_bone_rest(i)

	## Rest transform of a bone in the skeleton's own space.
	func global_rest(i: int) -> Transform3D:
		return skel.get_bone_global_rest(i)

	func attach(m: Mesh, material: Material) -> MeshInstance3D:
		mesh = MeshInstance3D.new()
		mesh.name = "Skin"
		mesh.mesh = m
		mesh.material_override = material
		mesh.skin = skel.create_skin_from_rest_transforms()
		skel.add_child(mesh)
		mesh.skeleton = NodePath("..")
		# The pose can carry the mesh well outside its rest box (rearing, grazing, a thrown knight).
		if m != null:
			mesh.custom_aabb = m.get_aabb().grow(1.6)
		return mesh

	## Copy the pivots' transforms into the bones.
	func sync() -> void:
		for i in _nodes.size():
			var n: Node3D = _nodes[i]
			if n == null:
				continue
			var t := n.transform
			for c: Node3D in _chains[i]:
				t = c.transform * t
			skel.set_bone_pose(i, t)
