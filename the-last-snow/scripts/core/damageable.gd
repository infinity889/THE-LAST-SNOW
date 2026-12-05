class_name Damageable
extends RefCounted

## Contract implemented by enemies and boss so projectiles/sword do not depend on enemy scripts.
## Any node in GROUP_DAMAGEABLE must provide:
##   func apply_snowball_hit(damage: float, impulse_dir: Vector3, projectile_mass: float, projectile_id: int) -> bool
##   func apply_sword_hit(damage: float) -> bool

const GROUP_DAMAGEABLE := &"damageable"
const METHOD_SNOWBALL_HIT := &"apply_snowball_hit"
const METHOD_SWORD_HIT := &"apply_sword_hit"


static func is_damageable(node: Node) -> bool:
	if node == null:
		return false
	if not node.is_in_group(GROUP_DAMAGEABLE):
		return false
	return node.has_method(METHOD_SNOWBALL_HIT) and node.has_method(METHOD_SWORD_HIT)
