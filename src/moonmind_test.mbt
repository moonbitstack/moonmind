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
  let alive = sm.add_state("Alive")
  let alert = sm.add_state("Alert", parent=alive)
  let dead = sm.add_state("Dead")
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

///|
fn[T : @spec.Brain] run_brain(
  brain : T,
  dt : Double,
  bb : @spec.Blackboard,
) -> @spec.Status {
  brain.tick(dt, bb)
}

///|
test "bt selector fallback, nested leaves and parse errors" {
  let xml = "<root><BehaviorTree><Selector><Sequence><Condition ID=\"ok\"/><Action ID=\"strike\"/></Sequence><Sequence><Inverter><Condition ID=\"blocked\"/></Inverter><Action ID=\"guard\"/></Sequence><Action ID=\"hold\"/></Selector></BehaviorTree></root>"
  let tree = @moonmind.parse_bt_xml(xml)
  let reg = @bt.ActionRegistry::new()
  let bb = @moonmind.blackboard()
  reg.register_condition("ok", fn(b) { b.get_bool("ok") })
  reg.register_condition("blocked", fn(b) { b.get_bool("blocked") })
  reg.register_action("strike", fn(_, b) {
    b.set("strike", @spec.BbValue::Bool(true))
    @spec.Status::Success
  })
  reg.register_action("guard", fn(_, b) {
    b.set("guard", @spec.BbValue::Bool(true))
    @spec.Status::Success
  })
  reg.register_action("hold", fn(_, b) {
    if b.get_bool("allow_hold") {
      b.set("hold", @spec.BbValue::Bool(true))
      @spec.Status::Success
    } else {
      @spec.Status::Failure
    }
  })

  bb.set("blocked", @spec.BbValue::Bool(true))
  bb.set("allow_hold", @spec.BbValue::Bool(true))
  assert_eq(tree.tick(0.016, bb, reg), @spec.Status::Success)
  assert_true(bb.get_bool("hold"))
  assert_eq(bb.get_bool("strike"), false)
  assert_eq(bb.get_bool("guard"), false)

  bb.set("hold", @spec.BbValue::Bool(false))
  bb.set("allow_hold", @spec.BbValue::Bool(false))
  assert_eq(tree.tick(0.016, bb, reg), @spec.Status::Failure)

  bb.set("blocked", @spec.BbValue::Bool(false))
  assert_eq(tree.tick(0.016, bb, reg), @spec.Status::Success)
  assert_true(bb.get_bool("guard"))
  assert_eq(bb.get_bool("strike"), false)

  bb.set("ok", @spec.BbValue::Bool(true))
  assert_eq(tree.tick(0.016, bb, reg), @spec.Status::Success)
  assert_true(bb.get_bool("strike"))

  let fallback_xml = "<root><BehaviorTree><Fallback><Action ID=\"miss\"/><Action ID=\"hit\"/></Fallback></BehaviorTree></root>"
  let fallback_tree = @moonmind.parse_bt_xml(fallback_xml)
  let fallback_reg = @bt.ActionRegistry::new()
  fallback_reg.register_action("hit", fn(_, _) { @spec.Status::Success })
  assert_eq(fallback_tree.tick(0.016, bb, fallback_reg), @spec.Status::Success)

  let default_xml = "<root><BehaviorTree><Sequence><Condition/><Action/></Sequence></BehaviorTree></root>"
  let default_tree = @moonmind.parse_bt_xml(default_xml)
  let default_reg = @bt.ActionRegistry::new()
  default_reg.register_condition("cond", fn(_) { true })
  default_reg.register_action("act", fn(_, _) { @spec.Status::Success })
  assert_eq(default_tree.tick(0.016, bb, default_reg), @spec.Status::Success)

  let ghost_tree = @moonmind.parse_bt_xml(
    "<BehaviorTree><Action ID=\"ghost\"/></BehaviorTree>",
  )
  assert_eq(
    ghost_tree.tick(0.016, bb, @bt.ActionRegistry::new()),
    @spec.Status::Failure,
  )

  let none_root : Result[@bt.BehaviorTree, @bt.BtError] = Ok(
    @moonmind.parse_bt_xml("<root><Other/></root>"),
  ) catch {
    e => Err(e)
  }
  match none_root {
    Ok(_) => assert_true(false)
    Err(e) => assert_eq(e, @bt.BtError::EmptyTree)
  }

  let empty_tree : Result[@bt.BehaviorTree, @bt.BtError] = Ok(
    @moonmind.parse_bt_xml("<BehaviorTree></BehaviorTree>"),
  ) catch {
    e => Err(e)
  }
  match empty_tree {
    Ok(_) => assert_true(false)
    Err(e) => assert_eq(e, @bt.BtError::EmptyTree)
  }

  let malformed : Result[@bt.BehaviorTree, @bt.BtError] = Ok(
    @moonmind.parse_bt_xml("<root><BehaviorTree>"),
  ) catch {
    e => Err(e)
  }
  match malformed {
    Ok(_) => assert_true(false)
    Err(e) => assert_true(e is @bt.BtError::XmlParseError(_))
  }
}

///|
test "hfsm guards, parent bubbling and rejected events" {
  let sm = @moonmind.hfsm(initial=2)
  let alive = sm.add_state("Alive")
  let patrol = sm.add_state("Patrol", parent=alive)
  let alert = sm.add_state("Alert", parent=alive)
  let engage = sm.add_state("Engage", parent=alive)
  let retreat = sm.add_state("Retreat", parent=alive)
  sm.add_transition(patrol, "threat_up", alert)
  sm.add_transition(alert, "confirm", engage, guard_fn=fn(b) {
    b.get_bool("hostile")
  })
  sm.add_transition(alert, "calm_down", patrol)
  sm.add_transition(alive, "wounded", retreat, guard_fn=fn(b) {
    b.get_float("hp", default=1.0) < 0.3
  })
  sm.add_transition(retreat, "stabilised", alert, guard_fn=fn(b) {
    b.get_float("hp", default=0.0) >= 0.5
  })

  let bb = @moonmind.blackboard()
  assert_eq(sm.current_state(), alert)
  assert_eq(sm.dispatch("confirm", bb), false)
  assert_eq(sm.current_state(), alert)

  bb.set("hostile", @spec.BbValue::Bool(true))
  assert_true(sm.dispatch("confirm", bb))
  assert_eq(sm.current_state(), engage)

  bb.set("hp", @spec.BbValue::Float(0.2))
  assert_true(sm.dispatch("wounded", bb))
  assert_eq(sm.current_state(), retreat)

  assert_eq(sm.dispatch("stabilised", bb), false)
  bb.set("hp", @spec.BbValue::Float(0.8))
  assert_true(sm.dispatch("stabilised", bb))
  assert_eq(sm.current_state(), alert)

  assert_eq(sm.dispatch("unknown_event", bb), false)
  assert_true(sm.dispatch("calm_down", bb))
  assert_eq(sm.current_state(), patrol)
  assert_true(sm.dispatch("threat_up", bb))
  assert_eq(sm.current_state(), alert)

  let fresh = @moonmind.hfsm()
  assert_eq(fresh.current_state(), 0)
}

///|
test "utility curves, selector edge cases and slot lifecycle" {
  assert_true(
    (@utility.eval_curve(@utility.CurveKind::Linear, -1.0) - 0.0).abs() <
    1.0e-12,
  )
  assert_true(
    (@utility.eval_curve(@utility.CurveKind::Linear, 2.0) - 1.0).abs() < 1.0e-12,
  )
  assert_true(
    (@utility.eval_curve(@utility.CurveKind::Quadratic, 0.5) - 0.25).abs() <
    1.0e-12,
  )
  assert_true(
    (@utility.eval_curve(@utility.CurveKind::Inverse, 0.25) - 0.75).abs() <
    1.0e-12,
  )
  assert_true(
    (@utility.eval_curve(@utility.CurveKind::Logistic(0.0), 0.5) - 0.5).abs() <
    1.0e-12,
  )
  assert_true(@utility.eval_curve(@utility.CurveKind::Logistic(6.0), 1.0) > 0.9)
  assert_true(@utility.eval_curve(@utility.CurveKind::Logistic(6.0), 0.0) < 0.1)

  let bb = @moonmind.blackboard()
  let empty : @utility.UtilityAction = { name: "empty", considerations: [], }
  assert_true((empty.score(bb) - 0.0).abs() < 1.0e-12)

  let zero_weight : @utility.UtilityAction = {
    name: "zero_weight",
    considerations: [
      {
        name: "v",
        weight: 0.0,
        curve: @utility.CurveKind::Linear,
        input_fn: fn(_) { 0.25 },
      },
    ],
  }
  assert_true((zero_weight.score(bb) - 0.25).abs() < 1.0e-12)

  let no_actions : Array[@utility.UtilityAction] = []
  assert_true(@utility.UtilitySelector::new(no_actions).select(bb) is None)

  let make_action = fn(
    name : String,
    value : Double,
  ) -> @utility.UtilityAction {
    let action : @utility.UtilityAction = {
      name,
      considerations: [
        {
          name: "v",
          weight: 1.0,
          curve: @utility.CurveKind::Linear,
          input_fn: fn(_) { value },
        },
      ],
    }
    action
  }
  let tied = @utility.UtilitySelector::new([
    make_action("first", 0.5),
    make_action("second", 0.5),
  ])
  match tied.select(bb) {
    Some((name, score)) => {
      assert_eq(name, "first")
      assert_true((score - 0.5).abs() < 1.0e-12)
    }
    None => assert_true(false)
  }
  let tri = @utility.UtilitySelector::new([
    make_action("low", 0.2),
    make_action("high", 0.8),
    make_action("mid", 0.5),
  ])
  match tri.select(bb) {
    Some((name, score)) => {
      assert_eq(name, "high")
      assert_true((score - 0.8).abs() < 1.0e-12)
    }
    None => assert_true(false)
  }

  let slot = @utility.AsyncDecisionSlot::new()
  assert_eq(slot.poll(), @spec.Status::Failure)
  slot.request("hold")
  assert_eq(slot.poll(), @spec.Status::Running)
  slot.resolve("press")
  assert_eq(slot.poll(), @spec.Status::Success)
  slot.request("second")
  assert_eq(slot.poll(), @spec.Status::Running)
  slot.resolve("fallback")
  assert_eq(slot.poll(), @spec.Status::Success)
}

///|
test "blackboard accessors, defaults and generic Brain dispatch" {
  let bb = @spec.Blackboard::new()
  assert_true(bb.get("missing") is None)
  assert_eq(bb.get_bool("missing"), false)
  assert_true((bb.get_float("missing", default=0.25) - 0.25).abs() < 1.0e-12)

  bb.set("flag", @spec.BbValue::Int(7))
  assert_eq(bb.get_bool("flag"), false)
  bb.set("hp", @spec.BbValue::Float(0.4))
  assert_eq(bb.get_bool("hp"), false)
  assert_true((bb.get_float("hp") - 0.4).abs() < 1.0e-12)
  assert_eq(bb.get("hp"), Some(@spec.BbValue::Float(0.4)))
  bb.set("name", @spec.BbValue::Str("scout"))
  assert_eq(bb.get("name"), Some(@spec.BbValue::Str("scout")))
  bb.set("hp", @spec.BbValue::Float(0.9))
  assert_true((bb.get_float("hp") - 0.9).abs() < 1.0e-12)

  let tree = @moonmind.parse_bt_xml(
    "<BehaviorTree><Action ID=\"pass\"/></BehaviorTree>",
  )
  let reg = @bt.ActionRegistry::new()
  reg.register_action("pass", fn(_, _) { @spec.Status::Running })
  let brain = @bt.BtBrain::new(tree, reg)
  assert_eq(run_brain(brain, 0.016, bb), @spec.Status::Running)
  assert_eq(brain.tick(0.016, bb), @spec.Status::Running)
}
