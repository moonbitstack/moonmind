---
name: moonmind
description: "Per-frame decision AI for MoonBit: XML behavior trees, hierarchical state machines, utility scoring and an async decision slot behind one open Brain trait. Use when an NPC, robot or game agent needs a low-latency tick(dt, blackboard) decision."
---

# moonmind

`moonbitstack/moonmind` is a small decision core for agents that act every tick. Install it with `moon add moonbitstack/moonmind` and import the packages you need (`moonbitstack/moonmind`, `.../spec`, `.../bt`, `.../hfsm`, `.../utility`, `.../laws`). All three faculties implement the same contract:

```moonbit
pub(open) trait Brain {
  fn tick(Self, Double, @spec.Blackboard) -> @spec.Status
}
```

## Tick a behavior tree loaded from XML

```moonbit
test "skill_bt_xml" {
  let xml = "<root><BehaviorTree ID=\"Guard\"><Sequence><Inverter><Condition ID=\"has_enemy\"/></Inverter><Action ID=\"watch\"/></Sequence></BehaviorTree></root>"
  let tree = @moonmind.parse_bt_xml(xml)
  let reg = @bt.ActionRegistry::new()
  reg.register_condition("has_enemy", fn(bb) { bb.get_bool("enemy") })
  reg.register_action("watch", fn(_, bb) {
    bb.set("did_patrol", @spec.BbValue::Bool(true))
    @spec.Status::Success
  })
  let bb = @moonmind.blackboard()
  bb.set("enemy", @spec.BbValue::Bool(false))
  let brain = @bt.BtBrain::new(tree, reg)
  assert_eq(brain.tick(0.016, bb), @spec.Status::Success)
  assert_true(bb.get_bool("did_patrol"))
}
```

XML elements understood by `parse_bt_xml`: `Sequence`, `Selector` (alias `Fallback`), `Inverter`, `Condition`, `Action`. Leaf names come from `ID`, then `name`, then a default. `Parallel` and `Repeat` exist in `BtNode` but are built programmatically through `BehaviorTree::new`.

## Guard transitions in a hierarchical state machine

```moonbit
test "skill_hfsm" {
  let sm = @moonmind.hfsm(initial=1)
  let alive = sm.add_state("Alive")
  let patrol = sm.add_state("Patrol", parent=alive)
  let alert = sm.add_state("Alert", parent=alive)
  let retreat = sm.add_state("Retreat", parent=alive)
  sm.add_transition(patrol, "threat_up", alert)
  sm.add_transition(alive, "wounded", retreat, guard_fn=fn(bb) {
    bb.get_float("hp", default=1.0) < 0.3
  })
  let bb = @moonmind.blackboard()
  bb.set("hp", @spec.BbValue::Float(0.2))
  assert_true(sm.dispatch("threat_up", bb))
  assert_eq(sm.current_state(), alert)
  assert_true(sm.dispatch("wounded", bb))
  assert_eq(sm.current_state(), retreat)
}
```

The active state id is read with `sm.current_state()`. An event the active state cannot handle bubbles up its `parent` chain; the first guarded match fires and returns `true`.

## Score actions and park slow calls

```moonbit
test "skill_utility_slot" {
  let bb = @moonmind.blackboard()
  bb.set("threat", @spec.BbValue::Float(0.8))
  let strike : @utility.UtilityAction = {
    name: "Strike",
    considerations: [
      {
        name: "threat",
        weight: 1.0,
        curve: @utility.CurveKind::Linear,
        input_fn: fn(b) { b.get_float("threat") },
      },
    ],
  }
  let cover : @utility.UtilityAction = {
    name: "Cover",
    considerations: [
      {
        name: "threat",
        weight: 1.0,
        curve: @utility.CurveKind::Inverse,
        input_fn: fn(b) { b.get_float("threat") },
      },
    ],
  }
  let selector = @utility.UtilitySelector::new([strike, cover])
  match selector.select(bb) {
    Some((name, score)) => {
      assert_eq(name, "Strike")
      assert_true((score - 0.8).abs() < 1.0e-9)
    }
    None => assert_true(false)
  }
  let slot = @utility.AsyncDecisionSlot::new()
  slot.request("ally or hostile?")
  assert_eq(slot.poll(), @spec.Status::Running)
  slot.resolve("ally")
  assert_eq(slot.poll(), @spec.Status::Success)
}
```

`UtilityAction::score` returns the weighted power mean of its considerations (clamped inputs, non-positive weights become `1.0`, empty actions score `0.0`). `UtilitySelector::select` returns `(name, score)?`; the first action wins ties.

## Pitfalls

- `parse_bt_xml` raises `BtError`: malformed XML raises `XmlParseError`, and a document without a non-empty `<BehaviorTree>` raises `EmptyTree`. Handle it with `catch`.
- Unknown condition or action names evaluate to `Failure` instead of aborting; register every leaf name used by the XML.
- `Blackboard::get_bool` returns `false` for missing or non-boolean entries; `get_float` accepts a `default=` argument and otherwise returns `0.0`.
- `Hfsm::dispatch` moves at most one transition per call and never consults the history of earlier events.
- `AsyncDecisionSlot::request` clears any previous result; `poll` reports `Running`, `Success` or `Failure` without blocking.
