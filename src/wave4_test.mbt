// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Minimal Nim game state (take 1 or 2 stones; player taking last stone wins)
/// for testing Alpha-Beta and UCT MCTS.
struct Nim {
  stones : Int32
  player : Int32
}

///|
impl @mcts.GameState for Nim with fn legal_moves(self) {
  let ms : Array[Int32] = []
  if self.stones >= 1 {
    ms.push(1)
  }
  if self.stones >= 2 {
    ms.push(2)
  }
  ms
}

///|
impl @mcts.GameState for Nim with fn apply_move(self, mv) {
  { stones: self.stones - mv, player: 1 - self.player, }
}

///|
impl @mcts.GameState for Nim with fn is_terminal(self) {
  self.stones <= 0
}

///|
impl @mcts.GameState for Nim with fn evaluate(self) {
  if self.stones <= 0 {
    // Previous player took the last stone and won.
    if self.player == 1 {
      1.0
    } else {
      -1.0
    }
  } else {
    0.0
  }
}

///|
impl @mcts.GameState for Nim with fn turn(self) {
  self.player
}

///|
impl @mcts.GameState for Nim with fn state_key(self) {
  ((self.stones.to_int64() << 1) | self.player.to_int64()).reinterpret_as_uint64()
}

///|
test "Wave4: DecisionTrace, ReactiveBT, BtInstance, XML roundtrip, HFSM LCA & history" {
  // MD02: DecisionTrace zero-overhead when off, records when on
  let trace = @spec.DecisionTrace::new()
  let bb = @moonmind.blackboard()
  trace.set_tracked(bb, "hp", @spec.BbValue::Float(0.9))
  assert_eq(trace.len(), 0)
  trace.set_enabled(true)
  trace.next_frame()
  trace.set_tracked(bb, "alert", @spec.BbValue::Bool(true))
  trace.record(
    @spec.TraceEvent::Node(path="root/attack", status=@spec.Status::Success),
  )
  assert_eq(trace.len(), 2)
  assert_eq(trace.frame_events(1L).length(), 2)

  // MD04 & MD12: ReactiveFallback interrupts patrol on alarm; BtInstance isolates agents
  let xml = "<root><BehaviorTree ID=\"Guard\"><ReactiveFallback><Condition ID=\"alarm\"/><Action ID=\"patrol\"/></ReactiveFallback></BehaviorTree></root>"
  let tree = @moonmind.parse_bt_xml(xml)
  assert_true(@bt.to_bt_xml(tree).contains("ReactiveFallback"))
  let reg = @bt.ActionRegistry::new()
  reg.register_condition("alarm", fn(b) { b.get_bool("alert") })
  reg.register_action("patrol", fn(_, _) { @spec.Status::Running })
  let a1 = @bt.BtInstance::new()
  let a2 = @bt.BtInstance::new()
  let bb_calm = @moonmind.blackboard()
  assert_eq(tree.tick_instance(a1, 0.016, bb, reg), @spec.Status::Success)
  assert_eq(a1.last_leaf(), "alarm")
  assert_eq(tree.tick_instance(a2, 0.016, bb_calm, reg), @spec.Status::Running)
  assert_eq(a2.last_leaf(), "patrol")

  // MD04: Cooldown and Timeout decorators via XML
  let cool_tree = @moonmind.parse_bt_xml(
    "<BehaviorTree><Cooldown sec=\"1.0\"><Action ID=\"ping\"/></Cooldown></BehaviorTree>",
  )
  let c_reg = @bt.ActionRegistry::new()
  c_reg.register_action("ping", fn(_, _) { @spec.Status::Success })
  let ci = @bt.BtInstance::new()
  assert_eq(
    cool_tree.tick_instance(ci, 0.1, bb_calm, c_reg),
    @spec.Status::Success,
  )
  assert_eq(
    cool_tree.tick_instance(ci, 0.5, bb_calm, c_reg),
    @spec.Status::Failure,
  )
  assert_eq(
    cool_tree.tick_instance(ci, 0.6, bb_calm, c_reg),
    @spec.Status::Success,
  )

  // MD05: HFSM LCA exact exit->enter ordering + deep history + embedded Brain
  let log : Array[String] = []
  let sm = @moonmind.hfsm(initial=2)
  let root = sm.add_state("Root")
  let combat = sm.add_state("Combat", parent=root)
  let melee = sm.add_state("Melee", parent=combat)
  let idle = sm.add_state("Idle", parent=root)
  sm.set_hooks(root, on_enter=fn(_) { log.push("+Root") }, on_exit=fn(_) {
    log.push("-Root")
  })
  sm.set_hooks(combat, on_enter=fn(_) { log.push("+Combat") }, on_exit=fn(_) {
    log.push("-Combat")
  })
  sm.set_hooks(melee, on_enter=fn(_) { log.push("+Melee") }, on_exit=fn(_) {
    log.push("-Melee")
  })
  sm.set_hooks(idle, on_enter=fn(_) { log.push("+Idle") }, on_exit=fn(_) {
    log.push("-Idle")
  })
  sm.add_transition(combat, "disengage", idle)
  assert_true(sm.dispatch("disengage", bb_calm))
  // LCA is Root: must exit Melee then Combat, enter Idle, never touch Root.
  assert_eq(log, ["-Melee", "-Combat", "+Idle"])
  assert_true(sm.restore_deep(combat, bb_calm))
  assert_eq(sm.current_state(), melee)
  let hb : &@spec.Brain = @hfsm.HfsmBrain::new(sm)
  assert_eq(hb.tick(0.016, bb_calm), @spec.Status::Running)
}

///|
test "Wave4: Utility compensation/inertia/TopK, GOAP, HTN, InfluenceMap, Alpha-Beta & MCTS" {
  let bb = @moonmind.blackboard()
  // MD07: Dave Mark compensation lifts 5 x 0.9 well above raw 0.9^5 and beats 2 x 0.8
  let many : @utility.UtilityAction = {
    name: "many",
    considerations: Array::makei(5, fn(_) {
      {
        name: "c",
        weight: 1.0,
        curve: @utility.CurveKind::Linear,
        input_fn: fn(_) { 0.9 },
      }
    }),
  }
  let few : @utility.UtilityAction = {
    name: "few",
    considerations: Array::makei(2, fn(_) {
      {
        name: "c",
        weight: 1.0,
        curve: @utility.CurveKind::Linear,
        input_fn: fn(_) { 0.8 },
      }
    }),
  }
  assert_true(many.score_compensated(bb) > 0.78)
  assert_true(many.score_compensated(bb) > few.score_compensated(bb))
  let sel = @utility.UtilitySelector::new([many, few])
  let (picked, _) = sel.select_with_inertia(bb, "few", inertia=0.25).unwrap()
  assert_eq(picked, "few")
  let seed = FixedArray::make(32, b'\x07')
  let rng = @moonrand.seeded(Bytes::from_array(seed)[:])
  assert_true(sel.sample_topk(bb, rng, k=2, temperature=0.3) is Some(_))

  // MD08: GOAP classic axe -> chop -> fire A* optimal plan
  let start = @goap.WorldState::from_entries([
    ("has_axe", false),
    ("has_wood", false),
    ("has_fire", false),
  ])
  let actions = [
    @goap.GoapAction::new(
      "get_axe",
      cost=1.0,
      effects=@goap.WorldState::from_entries([("has_axe", true)]),
    ),
    @goap.GoapAction::new(
      "chop_wood",
      cost=2.0,
      preconditions=@goap.WorldState::from_entries([("has_axe", true)]),
      effects=@goap.WorldState::from_entries([("has_wood", true)]),
    ),
    @goap.GoapAction::new(
      "make_fire",
      cost=1.0,
      preconditions=@goap.WorldState::from_entries([("has_wood", true)]),
      effects=@goap.WorldState::from_entries([("has_fire", true)]),
    ),
  ]
  let goal = @goap.GoapGoal::new(
    "warmth",
    @goap.WorldState::from_entries([("has_fire", true)]),
  )
  let plan = @goap.GoapPlanner::new().plan(start, actions, goal).unwrap()
  assert_eq(plan, ["get_axe", "chop_wood", "make_fire"])

  // MD09: HTN backtracking chooses second method when first fails deeply
  let dom = @htn.HtnDomain::new()
  dom.add_primitive(
    @htn.PrimitiveTask::new("step_a", effect=fn(s) { s.set("a_done", true) }),
  )
  dom.add_primitive(
    @htn.PrimitiveTask::new("needs_key", precondition=fn(s) { s.get("has_key") }),
  )
  dom.add_primitive(
    @htn.PrimitiveTask::new("fallback_op", precondition=fn(s) {
      !s.get("a_done")
    }),
  )
  dom.add_compound(
    @htn.CompoundTask::new("open_door", [
      @htn.Method::new("unlock", [
        @htn.TaskRef::Primitive("step_a"),
        @htn.TaskRef::Primitive("needs_key"),
      ]),
      @htn.Method::new("kick", [@htn.TaskRef::Primitive("fallback_op")]),
    ]),
  )
  let hplan = dom
    .plan(@htn.HtnState::new(), @htn.TaskRef::Compound("open_door"))
    .unwrap()
  // State rollback ensured `a_done` stayed false for the fallback method.
  assert_eq(hplan.steps(), ["fallback_op"])

  // MD10: InfluenceMap threat blocked by wall -> cover cell beats exposed cell
  let threat = @tactic.InfluenceMap::new(5, 3)
  threat.set_blocked(2, 1, true)
  threat.splat(0, 1, 1.0)
  threat.propagate(steps=4, decay=0.75, momentum=0.0)
  assert_true(threat.get(1, 1) > threat.get(3, 1))
  let cover = @tactic.InfluenceMap::new(5, 3)
  cover.set_blocked(2, 1, true)
  cover.splat(3, 1, 1.0)
  let blended = threat.combine(-1.0, cover, 1.0)
  let (bx, by, _) = blended.best_cell().unwrap()
  assert_eq((bx, by), (3, 1))

  // MD11: Alpha-Beta and UCT MCTS find winning move in Nim (4 stones -> take 1)
  let root : Nim = { stones: 4, player: 0, }
  let (ab_mv, ab_val) = @mcts.alpha_beta(root, max_depth=6)
  assert_eq(ab_mv, Some(1))
  assert_eq(ab_val, 1.0)
  let mcts_mv = @mcts.Mcts::new(iterations=200, rollout_limit=16).search(
    root, rng,
  )
  assert_eq(mcts_mv, Some(1))
}
