extends RefCounted

## How far a stuck arrow sways around the point where it entered the surface.
## Only the drawing moves: the simulation keeps the arrow still, so the duel
## over the network never depends on it. Each arrow is a damped spring: a kick
## sets it swinging a few short cycles and it comes to rest in about half a
## second, like the arrows of the classic arena archers.

## Natural frequency in cycles per second and damping ratio of the spring.
const FREQUENCY := 11.0
const DAMPING := 0.13
const OMEGA := TAU * FREQUENCY
## Peak swing in radians: when the arrow sticks, when another one sticks
## close by and when an archer brushes or steps on it.
const IMPACT := 0.30
const NEARBY := 0.12
const TOUCH := 0.18
## Arrows within this distance of a new impact feel it.
const NEARBY_REACH := 70.0
## Below this swing (and its matching speed) the arrow is still again.
const REST := 0.004
const STEP := 1.0 / 240.0

## Arrow id -> Vector2(angle, angular speed).
var bodies := {}


func clear() -> void:
	bodies.clear()


## Sets the arrow swinging with this peak, on top of any swing it already has.
## The sign chooses the side the tail swings to first.
func kick(id: int, peak: float) -> void:
	var body: Vector2 = bodies.get(id, Vector2.ZERO)
	body.y += peak * OMEGA
	bodies[id] = body


func angle(id: int) -> float:
	return bodies.get(id, Vector2.ZERO).x


func swinging(id: int) -> bool:
	return bodies.has(id)


func advance(dt: float) -> void:
	if bodies.is_empty():
		return
	var steps := maxi(1, ceili(dt / STEP))
	var h := dt / steps
	for id: int in bodies.keys():
		var body: Vector2 = bodies[id]
		for i in steps:
			# Semi-implicit Euler stays stable at this step size.
			body.y += (-OMEGA * OMEGA * body.x - 2.0 * DAMPING * OMEGA * body.y) * h
			body.x += body.y * h
		if absf(body.x) < REST and absf(body.y) < REST * OMEGA:
			bodies.erase(id)
		else:
			bodies[id] = body


## Drops arrows that are gone or no longer stuck.
func keep(ids: Dictionary) -> void:
	for id: int in bodies.keys():
		if not ids.has(id):
			bodies.erase(id)
