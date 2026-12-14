///|
test "bt xml parser, inverter, blackboard and hfsm parent bubbling" {
  let xml = "<root><BehaviorTree ID=\"Patrol\"><Sequence><Inverter><Condition ID=\"has_enemy\"/></Inverter><Action ID=\"patrol\"/></Sequence></BehaviorTree></root>"
  let tree = @moonmind.parse_bt_xml(xml)
  let reg = @bt.ActionRegistry::new()
  reg.register_condition("has_enemy", fn(bb) { bb.get_bool("enemy") })
  reg.register_action("patrol", fn(_, bb) {
    bb.set("did_patrol", @spec.BbValue::Bool(true))
    @spec.Status::Success
  })

  let bb = @moonmind.blackboard()
  bb.set("enemy", @spec.BbValue::Bool(false))
  let brain = @bt.BtBrain::new(tree, reg)
  assert_eq(brain.tick(0.016, bb), @spec.Status::Success)
  assert_true(bb.get_bool("did_patrol"))

  bb.set("enemy", @spec.BbValue::Bool(true))
  assert_eq(brain.tick(0.016, bb), @spec.Status::Failure)

  // HFSM parent bubbling: Alert(1) is child of Alive(0); Dead(2) reached on "fatal" from Alive
  let sm = @moonmind.hfsm(initial=1)
  let alive = sm.add_state("Alive", parent=None)
  let alert = sm.add_state("Alert", parent=Some(alive))
  let dead = sm.add_state("Dead", parent=None)
  sm.add_transition(alive, "fatal", dead)
  assert_eq(sm.current_state(), alert)
  assert_true(sm.dispatch("fatal", bb))
  assert_eq(sm.current_state(), dead)
}

///|
test "utility selector scoring and async brain polling slot" {
  let bb = @moonmind.blackboard()
  bb.set("hp", @spec.BbValue::Float(0.8))
  bb.set("ammo", @spec.BbValue::Float(0.5))

  let attack : @utility.UtilityAction = {
    name: "attack",
    considerations: [
      {
        name: "hp",
        weight: 1.0,
        curve: @utility.CurveKind::Linear,
        input_fn: fn(b) { b.get_float("hp") },
      },
      {
        name: "ammo",
        weight: 1.0,
        curve: @utility.CurveKind::Linear,
        input_fn: fn(b) { b.get_float("ammo") },
      },
    ],
  }
  let idle : @utility.UtilityAction = {
    name: "idle",
    considerations: [
      {
        name: "const",
        weight: 1.0,
        curve: @utility.CurveKind::Linear,
        input_fn: fn(_) { 0.2 },
      },
    ],
  }
  let sel = @utility.UtilitySelector::new([attack, idle])
  let (best_name, best_score) = sel.select(bb).unwrap()
  assert_eq(best_name, "attack")
  assert_true((best_score - 0.6324555).abs() < 1.0e-5)

  let slot = @utility.AsyncDecisionSlot::new()
  slot.request("negotiate")
  assert_eq(slot.poll(), @spec.Status::Running)
  slot.resolve("ally")
  assert_eq(slot.poll(), @spec.Status::Success)
}
