extends "res://tests/combined_smoke.gd"
const Tanks = preload("res://tank_world.gd")
const Combat = preload("res://combat_world.gd")
func run() -> void:
 var expected := {
  2:[Vector2(232,372),Vector2(1048,372)],
  3:[Vector2(520,212),Vector2(280,532),Vector2(904,612)],
  4:[Vector2(520,212),Vector2(1048,372),Vector2(280,492),Vector2(712,572)],
 }
 if not check(Tanks.cell_center(Vector2i(4,3)) == Tanks.ice_centers()[0] and Tanks.cell_center(Vector2i(11,4)) == Vector2(616,292), "Image grid aligns with existing ice geometry"):
  return
 for count in [2,3,4]:
  var tanks = Tanks.new(count)
  var peers: Array = [1,22,33,44].slice(0,count)
  for peer in peers:
   tanks.add_player(peer)
  for i in range(count):
   var at: Vector2 = tanks.positions[peers[i]]
   if not check(at == expected[count][i] and Tanks.CENTER_BOUNDS.has_point(at), "Count-specific image cell and world position"):
    return
   for other in peers:
    if other != peers[i] and not check(at.distance_to(tanks.positions[other]) >= 72, "Distinct non-overlapping tank starts"):
     return
   for corner in Combat.CORNERS:
    if not check(at.distance_to(corner) > 90, "No initial moose body overlap"):
     return
   for ice in Tanks.ice_centers():
    var offset: Vector2 = (at-ice).abs()
    if not check(offset.x >= 48 or offset.y >= 44, "No spawn overlaps ice"):
     return
   for direction in [Vector2.UP,Vector2.DOWN,Vector2.LEFT,Vector2.RIGHT]:
    var moved: Vector2 = tanks.move_body(peers[i],at,direction*2).position
    if not check(moved.distance_to(at+direction*2) < 0.01, "Each spawn has immediate movement clearance"):
     return
  var combat = Combat.new()
  combat.tanks = tanks
  combat.process_mode = Node.PROCESS_MODE_DISABLED
  root.add_child(combat)
  await physics_frame
  await physics_frame
  for peer in peers:
   var proxy = combat.proxies[peer]
   proxy.position += Vector2(15,0)
   proxy.take_damage(100)
   if not check(proxy.lives == 2 and proxy.position == expected[count][peers.find(peer)] and proxy.spawn_position == proxy.position, "Life loss retains round-specific assigned anchor"):
    return
  for brick in combat.get_children():
   if brick is Combat.Brick and int(brick.get_meta("ice_id",-1)) >= 0:
    brick.hit()
  await process_frame
  await process_frame
  combat.retry_pending_ice()
  if not check(not tanks.extra_ice.is_empty(), "Replacement probe actually places ice"):
   return
  for at in tanks.extra_ice.values():
   if not check(tanks.spawn_points.all(func(spawn): return spawn.distance_to(at) >= 90), "Existing replacement exclusion follows round anchors"):
    return
  var anchors: Array = tanks.spawn_points.duplicate()
  combat.remove_player(peers[-1])
  if not check(tanks.spawn_points == anchors and combat.proxies[1].spawn_position == expected[count][0], "Departure cannot switch round preset or respawn anchor"):
   return
  combat.free()
 print("PASS image spawns: all 2/3/4 cells, geometry, movement, life respawn, fixed round anchors and existing ice exclusion")
 quit()
