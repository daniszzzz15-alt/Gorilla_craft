class_name HandVisual
extends Node3D
## One gorilla arm with its three-fingered hand. The model rests as a fist; the finger bones straighten
## when the matching button is released (trigger = index, grip = middle, thumb rest = thumb).
## The arm hangs from a shoulder point below the head: a two-bone solver bends the elbow.

const FINGERS := ["index", "middle", "thumb"]

## Turns the model so that its fingers, palm and thumb line up with the OpenXR grip pose.
var grip_fix := Basis.IDENTITY
var curl := Vector3(1, 1, 1)
var _skeleton: Skeleton3D
var _joints: Array = []     # per finger: [[bone, rest_rotation, local_axis, angle], ...]
var _arm: Array[int] = []   # bones: upper arm, forearm, hand
var _rest: Array[Transform3D] = []
var _len_u := 0.5
var _len_f := 0.4


func setup(side: String) -> void:
	var model: Node3D = (load("res://models/arm_%s.glb" % side) as PackedScene).instantiate()
	add_child(model)
	var material := ShaderMaterial.new()
	material.shader = load("res://shaders/hand.gdshader")
	material.set_shader_parameter("skin", load("res://textures/skin.png"))
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		mesh.material_override = material
		mesh.extra_cull_margin = 1.0
	_skeleton = model.find_children("*", "Skeleton3D", true, false)[0]
	for part in ["upper_arm", "forearm", "hand"]:
		var bone := _find_bone(part, side)
		_arm.append(bone)
		_rest.append(_skeleton.get_bone_global_rest(bone))
	_len_u = (_rest[1].origin - _rest[0].origin).length()
	_len_f = (_rest[2].origin - _rest[1].origin).length()

	# fingers, palm normal and thumb as built in Blender, and as OpenXR's grip pose wants them
	var model_frame := Basis(Vector3(0, -0.58, 0.81), Vector3(0, -0.81, -0.58), Vector3(-1 if side == "L" else 1, 0, 0))
	var grip_frame := Basis(Vector3.DOWN, Vector3.RIGHT if side == "L" else Vector3.LEFT, Vector3.FORWARD)
	grip_fix = (grip_frame * model_frame.transposed()).orthonormalized()

	for finger: String in FINGERS:
		var chain: Array[int] = []
		for part in ["1", "2", "3", "tip"]:
			var bone := _find_bone("%s_%s" % [finger, part], side)
			if bone >= 0:
				chain.append(bone)
		var joints: Array = []
		for k in range(1, chain.size() - 1):
			var here := _skeleton.get_bone_global_rest(chain[k])
			var before := (here.origin - _skeleton.get_bone_global_rest(chain[k - 1]).origin).normalized()
			var after := (_skeleton.get_bone_global_rest(chain[k + 1]).origin - here.origin).normalized()
			var axis := before.cross(after)
			if axis.length() < 0.001:
				continue
			joints.append([chain[k], _skeleton.get_bone_rest(chain[k]).basis.get_rotation_quaternion(),
					(here.basis.orthonormalized().inverse() * axis.normalized()).normalized(), before.angle_to(after)])
		_joints.append(joints)
	set_curl(curl)


func _find_bone(prefix: String, side: String) -> int:
	for name_try in ["%s.%s" % [prefix, side], "%s_%s" % [prefix, side]]:
		var bone := _skeleton.find_bone(name_try)
		if bone >= 0:
			return bone
	return -1


## How far the wrist can be from the shoulder.
func arm_length() -> float:
	return _len_u + _len_f


## Bends the arm between `shoulder` (world) and the wrist; `pole` is the direction the elbow points to.
## The hand bone keeps its place, so the node's own transform (the palm) has to be set first.
func update_arm(shoulder: Vector3, pole: Vector3) -> void:
	if _arm.size() < 3 or _arm.has(-1):
		return
	var inv := _skeleton.global_transform.affine_inverse()
	var s := inv * shoulder
	var w: Vector3 = _rest[2].origin
	var total := _len_u + _len_f - 0.002
	var to := w - s
	if to.length() > total:                  # out of reach: the top of the arm follows the hand
		s = w - to.normalized() * total
		to = w - s
	var dist := maxf(to.length(), 0.05)
	var dir := to / dist
	var a := (_len_u * _len_u - _len_f * _len_f + dist * dist) / (2.0 * dist)
	var h := sqrt(maxf(_len_u * _len_u - a * a, 0.0))
	var p := (inv.basis * pole)
	var perp := p - dir * p.dot(dir)
	if perp.length() < 0.001:
		perp = dir.cross(Vector3.RIGHT)
	var elbow := s + dir * a + perp.normalized() * h
	_aim(0, s, elbow)
	_aim(1, elbow, w)
	_skeleton.set_bone_global_pose(_arm[2], _rest[2])


func _aim(k: int, from: Vector3, to: Vector3) -> void:
	var rest: Transform3D = _rest[k]
	var q := Quaternion((_rest[k + 1].origin - rest.origin).normalized(), (to - from).normalized())
	_skeleton.set_bone_global_pose(_arm[k], Transform3D(Basis(q) * rest.basis, from))


func finger_joint_count() -> int:
	var total := 0
	for joints: Array in _joints:
		total += joints.size()
	return total


## x = index, y = middle, z = thumb; 0 = stretched out, 1 = closed fist.
func set_curl(value: Vector3) -> void:
	curl = value
	for f in _joints.size():
		var open := 1.0 - clampf(value[f], 0.0, 1.0)
		for j: Array in _joints[f]:
			_skeleton.set_bone_pose_rotation(j[0], j[1] * Quaternion(j[2], -j[3] * 0.85 * open))
