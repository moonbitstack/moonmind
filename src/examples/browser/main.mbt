///|
/// Browser-facing glue for the live decision machine and decision terrain.
///
/// Every number shown by the page is computed here by the published packages:
/// the behavior tree is parsed and ticked with `bt`, the state ladder is an
/// `hfsm` instance with parent bubbling, and utility scores come from
/// `utility.UtilityAction::score` / `utility.UtilitySelector::select`. The page
/// only formats the JSON these exports return.

///|
let demo_xml = "<root><BehaviorTree ID=\"FieldMind\"><Selector><Sequence><Condition ID=\"wounded\"/><Action ID=\"retreat\"/></Sequence><Sequence><Condition ID=\"threat_close\"/><Action ID=\"attack\"/></Sequence><Sequence><Condition ID=\"contact\"/><Action ID=\"advance\"/></Sequence><Action ID=\"patrol\"/></Selector></BehaviorTree></root>"

///|
priv struct Demo {
  mut frame : Int32
  mut tree : @bt.BehaviorTree
  mut reg : @bt.ActionRegistry
  mut bb : @spec.Blackboard
  mut sm : @hfsm.Hfsm
  mut history : Array[String]
}

///|
fn build_tree_and_registry() -> (@bt.BehaviorTree, @bt.ActionRegistry) {
  let tree = @moonmind.parse_bt_xml(demo_xml) catch {
    _ => abort("demo behavior tree XML failed to parse")
  }
  let reg = @bt.ActionRegistry::new()
  reg.register_condition("wounded", fn(bb) { bb.get_float("health") < 0.32 })
  reg.register_condition("threat_close", fn(bb) {
    bb.get_float("threat") > 0.6 && bb.get_float("distance") < 0.45
  })
  reg.register_condition("contact", fn(bb) { bb.get_float("threat") > 0.25 })
  reg.register_action("attack", fn(_, bb) {
    if bb.get_float("distance") < 0.3 {
      @spec.Status::Success
    } else {
      @spec.Status::Running
    }
  })
  reg.register_action("retreat", fn(_, _) { @spec.Status::Success })
  reg.register_action("advance", fn(_, _) { @spec.Status::Running })
  reg.register_action("patrol", fn(_, _) { @spec.Status::Success })
  (tree, reg)
}

///|
fn build_hfsm() -> @hfsm.Hfsm {
  let sm = @moonmind.hfsm(initial=1)
  let alive = sm.add_state("Alive")
  let patrol = sm.add_state("Patrol", parent=alive)
  let alert = sm.add_state("Alert", parent=alive)
  let engage = sm.add_state("Engage", parent=alive)
  let retreat = sm.add_state("Retreat", parent=alive)
  sm.add_transition(patrol, "threat_up", alert)
  sm.add_transition(alert, "calm_down", patrol)
  sm.add_transition(alert, "confirm", engage)
  sm.add_transition(engage, "lose_target", alert)
  sm.add_transition(engage, "overwhelmed", retreat)
  sm.add_transition(alive, "wounded", retreat, guard_fn=fn(bb) {
    bb.get_float("health") < 0.32
  })
  sm.add_transition(retreat, "stabilised", alert, guard_fn=fn(bb) {
    bb.get_float("health") >= 0.55
  })
  sm
}

///|
fn new_demo() -> Demo {
  let (tree, reg) = build_tree_and_registry()
  {
    frame: 0,
    tree,
    reg,
    bb: @moonmind.blackboard(),
    sm: build_hfsm(),
    history: ["Patrol"],
  }
}

///|
let demo : Demo = new_demo()

///|
fn state_name(id : Int32) -> String {
  match id {
    1 => "Patrol"
    2 => "Alert"
    3 => "Engage"
    4 => "Retreat"
    _ => "Alive"
  }
}

///|
fn build_actions() -> Array[@utility.UtilityAction] {
  let actions : Array[@utility.UtilityAction] = [
    {
      name: "Strike",
      considerations: [
        {
          name: "threat",
          weight: 1.2,
          curve: @utility.CurveKind::Linear,
          input_fn: fn(bb) { bb.get_float("threat") },
        },
        {
          name: "close",
          weight: 1.0,
          curve: @utility.CurveKind::Quadratic,
          input_fn: fn(bb) { bb.get_float("close") },
        },
        {
          name: "health",
          weight: 0.8,
          curve: @utility.CurveKind::Linear,
          input_fn: fn(bb) { bb.get_float("health") },
        },
      ],
    },
    {
      name: "Retreat",
      considerations: [
        {
          name: "wounded",
          weight: 1.5,
          curve: @utility.CurveKind::Linear,
          input_fn: fn(bb) { bb.get_float("wounded") },
        },
        {
          name: "distance",
          weight: 0.5,
          curve: @utility.CurveKind::Linear,
          input_fn: fn(bb) { bb.get_float("distance") },
        },
      ],
    },
    {
      name: "Hold",
      considerations: [
        {
          name: "health",
          weight: 0.7,
          curve: @utility.CurveKind::Linear,
          input_fn: fn(bb) { bb.get_float("health") },
        },
        {
          name: "calm",
          weight: 0.9,
          curve: @utility.CurveKind::Inverse,
          input_fn: fn(bb) { bb.get_float("threat") },
        },
        {
          name: "distance",
          weight: 0.6,
          curve: @utility.CurveKind::Linear,
          input_fn: fn(bb) { bb.get_float("distance") },
        },
      ],
    },
  ]
  actions
}

///|
fn seed_blackboard(
  bb : @spec.Blackboard,
  health : Double,
  distance : Double,
  threat : Double,
) -> Unit {
  bb.set("health", @spec.BbValue::Float(health))
  bb.set("distance", @spec.BbValue::Float(distance))
  bb.set("threat", @spec.BbValue::Float(threat))
  bb.set("wounded", @spec.BbValue::Float(1.0 - health))
  bb.set("close", @spec.BbValue::Float(1.0 - distance))
}

///|
fn scores_json(
  actions : Array[@utility.UtilityAction],
  bb : @spec.Blackboard,
) -> String {
  let parts : Array[String] = []
  for action in actions {
    parts.push(
      "{\"name\":" +
      json_str(action.name) +
      ",\"score\":" +
      json_num(action.score(bb)) +
      "}",
    )
  }
  "[" + parts.join(",") + "]"
}

///|
fn best_of(
  actions : Array[@utility.UtilityAction],
  bb : @spec.Blackboard,
) -> (String, Double) {
  let selector = @utility.UtilitySelector::new(actions)
  match selector.select(bb) {
    Some(pair) => pair
    None => ("Hold", 0.0)
  }
}

///|
fn result_word(status : @spec.Status) -> String {
  match status {
    @spec.Status::Success => "OK"
    @spec.Status::Running => "RUN"
    @spec.Status::Failure => "FAIL"
  }
}

///|
fn choose_event(
  sm : @hfsm.Hfsm,
  bb : @spec.Blackboard,
  health : Double,
  distance : Double,
  threat : Double,
) -> String {
  let id = sm.current_state()
  let event = if id != 4 && health < 0.32 {
    "wounded"
  } else {
    match id {
      1 => if threat > 0.25 { "threat_up" } else { "" }
      2 =>
        if threat <= 0.25 {
          "calm_down"
        } else if threat > 0.55 && distance < 0.6 && health > 0.35 {
          "confirm"
        } else {
          ""
        }
      3 =>
        if threat <= 0.4 {
          "lose_target"
        } else if threat > 0.8 && distance < 0.3 && health < 0.5 {
          "overwhelmed"
        } else {
          ""
        }
      4 => if health >= 0.55 { "stabilised" } else { "" }
      _ => ""
    }
  }
  if event == "" {
    ""
  } else if sm.dispatch(event, bb) {
    event
  } else {
    ""
  }
}

///|
fn route_text(wounded : Bool, threat_close : Bool, contact : Bool) -> String {
  if wounded {
    "Selector → Seq(wounded ✓) → Action(retreat)"
  } else if threat_close {
    "Selector → Seq(wounded ✗) → Seq(threat_close ✓) → Action(attack)"
  } else if contact {
    "Selector → Seq(wounded ✗) → Seq(threat_close ✗) → Seq(contact ✓) → Action(advance)"
  } else {
    "Selector → Seq(wounded ✗) → Seq(threat_close ✗) → Seq(contact ✗) → Action(patrol)"
  }
}

///|
fn rows_json(
  wounded : Bool,
  threat_close : Bool,
  contact : Bool,
  distance : Double,
  status : @spec.Status,
) -> String {
  let root = result_word(status)
  let wounded_row = if wounded { "OK" } else { "FAIL" }
  let attack_row = if wounded {
    "—"
  } else if threat_close {
    if distance < 0.3 {
      "OK"
    } else {
      "RUN"
    }
  } else {
    "FAIL"
  }
  let patrol_row = if !wounded && !threat_close && !contact {
    "OK"
  } else {
    "—"
  }
  "[{\"key\":\"root\",\"result\":" +
  json_str(root) +
  "},{\"key\":\"wounded\",\"result\":" +
  json_str(wounded_row) +
  "},{\"key\":\"attack\",\"result\":" +
  json_str(attack_row) +
  "},{\"key\":\"patrol\",\"result\":" +
  json_str(patrol_row) +
  "}]"
}

///|
#export_name("mind_reset")
pub fn mind_reset() -> String {
  demo.frame = 0
  let (tree, reg) = build_tree_and_registry()
  demo.tree = tree
  demo.reg = reg
  demo.bb = @moonmind.blackboard()
  demo.sm = build_hfsm()
  demo.history = ["Patrol"]
  "{\"ok\":true,\"frame\":0,\"state\":\"Patrol\"}"
}

///|
#export_name("mind_step")
pub fn mind_step(health : Double, distance : Double, threat : Double) -> String {
  let h = clamp01(health)
  let d = clamp01(distance)
  let t = clamp01(threat)
  demo.frame = demo.frame + 1
  seed_blackboard(demo.bb, h, d, t)
  let event = choose_event(demo.sm, demo.bb, h, d, t)
  let state = state_name(demo.sm.current_state())
  if demo.history.length() == 0 ||
    demo.history[demo.history.length() - 1] != state {
    demo.history.push(state)
  }

  let status = demo.tree.tick(0.016, demo.bb, demo.reg)
  let actions = build_actions()
  let (best, best_score) = best_of(actions, demo.bb)
  let wounded = h < 0.32
  let threat_close = t > 0.6 && d < 0.45
  let contact = t > 0.25

  "{\"ok\":true,\"frame\":" +
  demo.frame.to_string() +
  ",\"health\":" +
  json_num(h) +
  ",\"distance\":" +
  json_num(d) +
  ",\"threat\":" +
  json_num(t) +
  ",\"bt_status\":" +
  json_str(
    match status {
      @spec.Status::Success => "Success"
      @spec.Status::Running => "Running"
      @spec.Status::Failure => "Failure"
    },
  ) +
  ",\"bt_route\":" +
  json_str(route_text(wounded, threat_close, contact)) +
  ",\"bt_rows\":" +
  rows_json(wounded, threat_close, contact, d, status) +
  ",\"state\":" +
  json_str(state) +
  ",\"event\":" +
  json_str(event) +
  ",\"history\":" +
  json_string_array(demo.history) +
  ",\"best\":" +
  json_str(best) +
  ",\"best_score\":" +
  json_num(best_score) +
  ",\"scores\":" +
  scores_json(actions, demo.bb) +
  "}"
}

///|
#export_name("mind_probe")
pub fn mind_probe(
  health : Double,
  distance : Double,
  threat : Double,
) -> String {
  let h = clamp01(health)
  let d = clamp01(distance)
  let t = clamp01(threat)
  let bb = @moonmind.blackboard()
  seed_blackboard(bb, h, d, t)
  let actions = build_actions()
  let (best, best_score) = best_of(actions, bb)
  let selector = @utility.UtilitySelector::new(actions)
  let chosen = match selector.select(bb) {
    Some((name, _)) => name
    None => best
  }
  "{\"ok\":true,\"best\":" +
  json_str(best) +
  ",\"selector_best\":" +
  json_str(chosen) +
  ",\"best_score\":" +
  json_num(best_score) +
  ",\"scores\":" +
  scores_json(actions, bb) +
  "}"
}

///|
#export_name("mind_field")
pub fn mind_field(steps : Int32, health : Double) -> String {
  let n = if steps < 8 { 8 } else if steps > 80 { 80 } else { steps }
  let h = clamp01(health)
  let actions = build_actions()
  let strike : Array[Double] = []
  let retreat : Array[Double] = []
  let hold : Array[Double] = []
  for gy = 0; gy < n; gy = gy + 1 {
    let distance = 1.0 - gy.to_double() / (n - 1).to_double()
    for gx = 0; gx < n; gx = gx + 1 {
      let threat = gx.to_double() / (n - 1).to_double()
      let bb = @moonmind.blackboard()
      seed_blackboard(bb, h, distance, threat)
      strike.push(actions[0].score(bb))
      retreat.push(actions[1].score(bb))
      hold.push(actions[2].score(bb))
    }
  }
  "{\"ok\":true,\"n\":" +
  n.to_string() +
  ",\"strike\":" +
  json_number_array(strike) +
  ",\"retreat\":" +
  json_number_array(retreat) +
  ",\"hold\":" +
  json_number_array(hold) +
  "}"
}
