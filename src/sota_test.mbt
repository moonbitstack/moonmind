// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "Blackboard scoping, versions, subscript ops and MindConfig merge" {
  let parent = @spec.Blackboard::new()
  parent["hp"] = @spec.BbValue::Int(100)
  parent["id"] = @spec.BbValue::Int64(42L)
  parent["pos"] = @spec.BbValue::Vec2(3.0, 4.0)
  parent["pos3"] = @spec.BbValue::Vec3(1.0, 2.0, 3.0)
  parent["role"] = @spec.BbValue::Str("scout")
  assert_eq(parent.version_of("hp"), 1L)
  parent["hp"] = @spec.BbValue::Int(80)
  assert_eq(parent.version_of("hp"), 2L)
  assert_eq(parent.get_int("hp"), 80)
  assert_eq(parent.get_int64("id"), 42L)
  assert_eq(parent.get_str("role"), "scout")

  let child = @spec.Blackboard::with_parent(parent)
  assert_eq(child.get_int("hp"), 80)
  assert_eq(child.version_of("hp"), 2L)
  child["hp"] = @spec.BbValue::Int(50)
  assert_eq(child.get_int("hp"), 50)
  assert_eq(parent.get_int("hp"), 80)
  assert_eq(child["pos"], Some(@spec.BbValue::Vec2(3.0, 4.0)))
  assert_eq(child["pos3"], Some(@spec.BbValue::Vec3(1.0, 2.0, 3.0)))

  let base = @spec.MindConfig::preset()
  let cfg = @spec.MindConfig::resolve(
    config=base,
    max_bt_recursion=12,
    mcts_iterations=400,
    c_uct=1.2,
  )
  assert_eq(cfg.limits.max_bt_recursion, 12)
  assert_eq(cfg.limits.mcts_iterations, 400)
  assert_true((cfg.c_uct - 1.2).abs() < 1.0e-9)

  let refused : Result[Unit, @spec.MindError] = Ok(
    @spec.check_recursion_limit(13, 12),
  ) catch {
    e => Err(e)
  }
  assert_true(refused is Err(@spec.MindError::Refused(_)))
  let exceeded : Result[Unit, @spec.MindError] = Ok(@spec.check_budget(10, 10)) catch {
    e => Err(e)
  }
  assert_true(exceeded is Err(@spec.MindError::Exceeded(_)))
}

///|
test "BT v4 reactive halt preemption, new nodes, XML roundtrip and cycle guard" {
  let xml = "<root><BehaviorTree ID=\"Main\"><ReactiveFallback><Condition ID=\"alarm\"/><Action ID=\"patrol\"/></ReactiveFallback></BehaviorTree></root>"
  let tree = @moonmind.parse_bt_xml(xml)
  let reg = @bt.ActionRegistry::new()
  let mut halted = 0
  reg.register_condition("alarm", fn(b) { b.get_bool("alarm") })
  reg.register_action_with_halt("patrol", fn(_, _) { @spec.Status::Running }, fn(
    _,
  ) {
    halted = halted + 1
  })
  let bb = @moonmind.blackboard()
  let inst = @bt.BtInstance::new()
  assert_eq(tree.tick_instance(inst, 0.016, bb, reg), @spec.Status::Running)
  assert_eq(halted, 0)
  bb["alarm"] = @spec.BbValue::Bool(true)
  assert_eq(tree.tick_instance(inst, 0.016, bb, reg), @spec.Status::Success)
  assert_eq(halted, 1)
  assert_eq(inst.halt_count(), 1)

  // New BT v4 nodes via XML roundtrip: IfThenElse, WhileDoElse, ForceFailure, RunOnce
  let v4 = "<root><BehaviorTree><Sequence><IfThenElse><Condition ID=\"c\"/><Action ID=\"t\"/><Action ID=\"e\"/></IfThenElse><ForceFailure><Action ID=\"ok\"/></ForceFailure></Sequence></BehaviorTree></root>"
  let v4_tree = @moonmind.parse_bt_xml(v4)
  let out_xml = @bt.to_bt_xml(v4_tree)
  assert_true(out_xml.contains("IfThenElse"))
  assert_true(out_xml.contains("ForceFailure"))

  let once_tree = @moonmind.parse_bt_xml(
    "<BehaviorTree><RunOnce><Action ID=\"bump\"/></RunOnce></BehaviorTree>",
  )
  let mut bumps = 0
  let o_reg = @bt.ActionRegistry::new()
  o_reg.register_action("bump", fn(_, _) {
    bumps = bumps + 1
    @spec.Status::Success
  })
  let oi = @bt.BtInstance::new()
  assert_eq(
    once_tree.tick_instance(oi, 0.016, bb, o_reg),
    @spec.Status::Success,
  )
  assert_eq(
    once_tree.tick_instance(oi, 0.016, bb, o_reg),
    @spec.Status::Success,
  )
  assert_eq(bumps, 1)

  // Circular SubTree recursion raises RecursionLimit
  let loop_xml = "<BehaviorTree><SubTree ID=\"Self\"/></BehaviorTree>"
  let loop_tree = @moonmind.parse_bt_xml(loop_xml)
  let l_reg = @bt.ActionRegistry::new()
  l_reg.register_subtree("Self", loop_tree)
  let li = @bt.BtInstance::new()
  let res : Result[@spec.Status, @bt.BtError] = Ok(
    loop_tree.tick_instance_limited(li, 0.016, bb, l_reg, max_recursion=6),
  ) catch {
    e => Err(e)
  }
  assert_eq(res, Err(@bt.BtError::RecursionLimit(6)))

  // SubTree site isolation across two call sites sharing the same subtree
  let sub_tree = @moonmind.parse_bt_xml(
    "<BehaviorTree><RunOnce><Action ID=\"step\"/></RunOnce></BehaviorTree>",
  )
  let parent_tree = @moonmind.parse_bt_xml(
    "<BehaviorTree><Sequence><SubTree ID=\"S\"/><SubTree ID=\"S\"/></Sequence></BehaviorTree>",
  )
  let mut steps = 0
  let s_reg = @bt.ActionRegistry::new()
  s_reg.register_action("step", fn(_, _) {
    steps = steps + 1
    @spec.Status::Success
  })
  s_reg.register_subtree("S", sub_tree)
  let si = @bt.BtInstance::new()
  assert_eq(
    parent_tree.tick_instance(si, 0.016, bb, s_reg),
    @spec.Status::Success,
  )
  assert_eq(steps, 2)
}

///|
test "Utility curves, zero-veto short-circuit, buckets and UtilityBrain" {
  assert_true(
    (@utility.eval_curve(@utility.CurveKind::Step(0.5), 0.49) - 0.0).abs() <
    1.0e-12,
  )
  assert_true(
    (@utility.eval_curve(@utility.CurveKind::Step(0.5), 0.5) - 1.0).abs() <
    1.0e-12,
  )
  assert_true(
    (@utility.eval_curve(@utility.CurveKind::Sine(1.0), 1.0) - 1.0).abs() <
    1.0e-6,
  )
  assert_true(
    (@utility.eval_curve(
      @utility.CurveKind::Polynomial(1.0, 2.0, 0.0, 0.0),
      0.5,
    ) -
    0.25).abs() <
    1.0e-9,
  )
  assert_true(
    (@utility.eval_curve(
      @utility.CurveKind::Piecewise([(0.0, 0.0), (1.0, 1.0)]),
      0.3,
    ) -
    0.3).abs() <
    1.0e-9,
  )
  assert_true(@utility.eval_curve(@utility.CurveKind::Logit(4.0), 0.5) > 0.49)

  // Zero-veto short-circuit prevents expensive second closure from running
  let bb = @moonmind.blackboard()
  let mut second_calls = 0
  let vetoed : @utility.UtilityAction = {
    name: "shoot",
    considerations: [
      {
        name: "ammo",
        weight: 1.0,
        curve: @utility.CurveKind::Linear,
        input_fn: fn(_) { 0.0 },
      },
      {
        name: "expensive_los",
        weight: 1.0,
        curve: @utility.CurveKind::Linear,
        input_fn: fn(_) {
          second_calls = second_calls + 1
          0.9
        },
      },
    ],
  }
  assert_eq(vetoed.score_compensated(bb), 0.0)
  assert_eq(second_calls, 0)

  // Priority bucket blocks lower idle bucket
  let flee_act : @utility.UtilityAction = {
    name: "flee",
    considerations: [
      {
        name: "danger",
        weight: 1.0,
        curve: @utility.CurveKind::Linear,
        input_fn: fn(_) { 0.6 },
      },
    ],
  }
  let idle_act : @utility.UtilityAction = {
    name: "gather",
    considerations: [
      {
        name: "boredom",
        weight: 1.0,
        curve: @utility.CurveKind::Linear,
        input_fn: fn(_) { 0.99 },
      },
    ],
  }
  let survive : @utility.UtilityBucket = {
    name: "survive",
    priority: 10,
    threshold: 0.5,
    actions: [flee_act],
  }
  let routine : @utility.UtilityBucket = {
    name: "routine",
    priority: 1,
    threshold: 0.1,
    actions: [idle_act],
  }
  let ub = @utility.UtilityBrain::new([routine, survive])
  let st = (ub : &@spec.Brain).tick(0.016, bb)
  assert_eq(st, @spec.Status::Success)
  assert_eq(ub.current_bucket(), "survive")
  assert_eq(ub.current_action(), "flee")
}

///|
test "GOAP numeric predicates, dynamic cost, HTN MTR preemption and Slot" {
  let start = @goap.WorldState::from_entries([("armed", false)])
  start.set_num("ammo", 0)
  let reload_eff = @goap.WorldState::new()
  reload_eff.set_num("ammo", 2)
  let goal_ws = @goap.WorldState::from_entries([("armed", true)])
  goal_ws.set_num("ammo", 2)
  let actions = [
    @goap.GoapAction::new("reload", cost=1.0, effects=reload_eff),
    @goap.GoapAction::new(
      "equip",
      cost=2.0,
      cost_fn=fn(ws) { if ws.get_num("ammo") >= 2 { 0.5 } else { 5.0 } },
      effects=@goap.WorldState::from_entries([("armed", true)]),
    ),
  ]
  let goal = @goap.GoapGoal::new("ready", goal_ws)
  let plan = @goap.GoapPlanner::new().plan(start, actions, goal).unwrap()
  assert_eq(plan, ["reload", "equip"])

  // HTN MTR preemption and dynamic Slot mounting
  let dom = @htn.HtnDomain::new()
  dom.add_primitive(
    @htn.PrimitiveTask::new("heal", execute_fn=fn(_, _) {
      @spec.Status::Running
    }),
  )
  dom.add_primitive(
    @htn.PrimitiveTask::new("patrol", execute_fn=fn(_, _) {
      @spec.Status::Running
    }),
  )
  dom.add_compound(
    @htn.CompoundTask::new("root", [
      @htn.Method::new("urgent_heal", [@htn.TaskRef::Slot("recovery")], precondition=fn(
        s,
      ) {
        s.get("low_hp")
      }),
      @htn.Method::new("patrol_m", [@htn.TaskRef::Primitive("patrol")]),
    ]),
  )
  dom.mount_slot("recovery", @htn.TaskRef::Primitive("heal"))
  let bb = @moonmind.blackboard()
  let brain = @htn.HtnBrain::new(dom, @htn.TaskRef::Compound("root"), fn(b) {
    @htn.HtnState::from_entries([("low_hp", b.get_bool("low_hp"))])
  })
  assert_eq((brain : &@spec.Brain).tick(0.016, bb), @spec.Status::Running)
  assert_eq(brain.last_mtr(), [1])
  // Equal-priority re-eval must NOT preempt
  assert_eq(brain.reevaluate(bb), false)
  assert_eq(brain.preempt_count(), 0)
  // Higher-priority method becoming valid MUST preempt
  bb["low_hp"] = @spec.BbValue::Bool(true)
  assert_eq(brain.reevaluate(bb), true)
  assert_eq(brain.last_mtr(), [0])
  assert_eq(brain.preempt_count(), 1)
}

///|
test "TacticalQuery Top-K LOS, PVS Alpha-Beta and PUCT MCTS" {
  let cover = @tactic.InfluenceMap::new(5, 5)
  cover.set_blocked(2, 2, true)
  cover.splat(3, 2, 1.0)
  cover.splat(0, 0, 2.0)
  let q = @tactic.TacticalQuery::new(5, 5)
  q.add_layer(cover, 1.0)
  q.within_range(2, 2, 2.0)
  q.with_los(fn(x, y) { x >= 3 && y == 2 }, require=true)
  let best = q.evaluate(top_k=3)
  assert_eq(best.length() > 0, true)
  assert_eq((best[0].0, best[0].1), (3, 2))

  // PVS Alpha-Beta and PUCT MCTS both find winning move (take 1) from 4 stones
  let root : Nim = { stones: 4, player: 0, }
  let (pv_mv, pv_val, pv_nodes) = @mcts.pvs_alpha_beta(root, max_depth=6)
  assert_eq(pv_mv, Some(1))
  assert_eq(pv_val, 1.0)
  assert_true(pv_nodes > 0)

  let ev : @mcts.StateEvaluator[Nim] = {
    evaluate: fn(s) {
      if s.stones <= 0 {
        if s.player == 1 {
          1.0
        } else {
          -1.0
        }
      } else if s.stones % 3 == 0 {
        if s.player == 0 {
          -0.7
        } else {
          0.7
        }
      } else if s.player == 0 {
        0.7
      } else {
        -0.7
      }
    },
    priors: fn(s, moves) {
      let out : Array[Double] = []
      for mv in moves {
        if (s.stones - mv) % 3 == 0 {
          out.push(0.9)
        } else {
          out.push(0.1)
        }
      }
      out
    },
  }
  let puct_mv = @mcts.Mcts::new(iterations=120).search_puct(
    root,
    ev,
    c_puct=1.4,
  )
  assert_eq(puct_mv, Some(1))
}
