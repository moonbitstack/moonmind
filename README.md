<p align="center">
  <a href="https://moonbitstack.github.io/moonmind/"><img src="https://raw.githubusercontent.com/moonbitstack/moonmind/master/docs/assets/logo.svg" width="112" alt="moonmind logo"></a>
</p>

<h1 align="center">moonmind</h1>

<p align="center"><strong>Per-frame, low-latency decision AI in MoonBit.</strong><br>
Behavior trees from XML · hierarchical state machines · utility scoring · one open <code>Brain</code> trait.</p>

<p align="center">
  <a href="https://moonbitstack.github.io/moonmind/"><b>Home</b></a> ·
  <a href="https://moonbitstack.github.io/moonmind/guide.html"><b>Guide</b></a> ·
  <a href="https://moonbitstack.github.io/moonmind/api.html"><b>API reference</b></a> ·
  <a href="https://mooncakes.io/docs/moonbitstack/moonmind"><b>mooncakes</b></a>
</p>

`moonmind` is a small, dependency-light decision core for agents that must choose every tick: game characters, autonomous machines and NPCs backed by a slower planner. It provides three faculties behind one contract:

- **Behavior trees** — Arena-backed `Sequence`, `Selector` (XML alias `Fallback`), thresholded `Parallel`, `Inverter`, `Repeat`, `Condition` and `Action` nodes with a compact XML loader.
- **Hierarchical state machines** — parent states, guarded transitions and event dispatch that bubbles from the active leaf up its parent chain.
- **Utility scoring** — weighted power-mean action scoring over linear, quadratic, logistic and inverse response curves, plus a non-blocking polling slot for slow external decisions.

Everything implements one open trait:

```moonbit
pub(open) trait Brain {
  fn tick(Self, Double, @spec.Blackboard) -> @spec.Status
}
```

`Blackboard` is a small key-value perception board (`Bool`, `Int`, `Float`, `Str`); `Status` is `Running`, `Success` or `Failure`.

## Install

<!-- nocheck -->
```bash
moon add moonbitstack/moonmind
```

## Quick start

Read a behavior tree from XML, register a condition and an action, then tick it from a `BtBrain`:

```moonbit
test "readme_quick_start" {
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

## Three faculties in practice

### Hierarchical states with a parent-bubbling guard

```moonbit
test "readme_hfsm_guard" {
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

`dispatch` checks transitions on the active state first, then its parent, grandparent and so on. The first matching event whose guard returns `true` wins; if none matches, the machine stays put and returns `false`.

### Utility scoring and the async decision slot

```moonbit
test "readme_utility_and_slot" {
  let bb = @moonmind.blackboard()
  bb.set("threat", @spec.BbValue::Float(0.8))
  bb.set("ammo", @spec.BbValue::Float(0.5))
  let strike : @utility.UtilityAction = {
    name: "Strike",
    considerations: [
      {
        name: "threat",
        weight: 1.0,
        curve: @utility.CurveKind::Linear,
        input_fn: fn(b) { b.get_float("threat") },
      },
      {
        name: "ammo",
        weight: 1.0,
        curve: @utility.CurveKind::Linear,
        input_fn: fn(b) { b.get_float("ammo") },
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
      assert_true((score - 0.6324555).abs() < 1.0e-5)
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

Each consideration contributes `v(x)^w`; the action score is the product raised to `1 / sum(w)`. Non-positive weights fall back to `1.0`, an action without considerations scores `0.0`, and inputs are clamped to `[0.0, 1.0]` before the curve is applied. `AsyncDecisionSlot::poll` returns `Running` while a request is pending, `Success` once a result is stored and `Failure` when it is idle with no result.

### Writing to the open contract

```moonbit
struct StepBrain {
  mut ticks : Int32
}

impl @spec.Brain for StepBrain with fn tick(self, _dt, _bb) {
  self.ticks = self.ticks + 1
  if self.ticks >= 2 {
    @spec.Status::Success
  } else {
    @spec.Status::Running
  }
}

fn[T : @spec.Brain] drive(brain : T, dt : Double, bb : @spec.Blackboard) -> @spec.Status {
  brain.tick(dt, bb)
}

test "readme_custom_brain" {
  let brain : StepBrain = { ticks: 0 }
  let bb = @moonmind.blackboard()
  assert_eq(drive(brain, 0.016, bb), @spec.Status::Running)
  assert_eq(drive(brain, 0.016, bb), @spec.Status::Success)
}
```

## API at a glance

| Package | Role | Main entry points |
|:--|:--|:--|
| `moonmind` | Convenience entry points | `blackboard()`, `parse_bt_xml(xml)`, `hfsm(initial~)` |
| `moonmind/spec` | Shared contract and perception | `Brain::tick`, `Status`, `BbValue`, `Blackboard::{new, set, get, get_bool, get_float}` |
| `moonmind/bt` | Behavior trees and XML loading | `parse_bt_xml`, `ActionRegistry`, `BehaviorTree::{new, tick}`, `BtBrain`, `BtNode`, `BtError` |
| `moonmind/hfsm` | Hierarchical state machines | `Hfsm::{new, add_state, add_transition, current_state, dispatch}`, `StateDef`, `Transition` |
| `moonmind/utility` | Utility scoring and async slot | `eval_curve`, `CurveKind`, `Consideration`, `UtilityAction::score`, `UtilitySelector::{new, select}`, `AsyncDecisionSlot::{new, request, resolve, poll}` |
| `moonmind/laws` | Executable invariants | `law_bt_node_index_valid`, `law_parallel_threshold`, `law_utility_score_clamped`, `law_hfsm_state_valid`, `law_tick_dt_nonneg` |

## Behavior notes

- **XML trees.** `parse_bt_xml` looks for the first `<BehaviorTree>` element anywhere in the document and builds its first child element as the root. Supported element names are `Sequence`, `Selector` (or `Fallback`), `Inverter`, `Condition` and `Action`; leaves read `ID`, then `name`, then a default (`cond` / `act`). Malformed XML raises `BtError::XmlParseError`; a missing or empty tree raises `BtError::EmptyTree`. Unknown condition or action names evaluate to `Failure`.
- **Tree status rules.** `Sequence` stops at the first non-`Success`; `Selector` stops at the first non-`Failure`; `Parallel` resolves `Success` when at least `success_threshold` children succeed, `Failure` when enough children fail (`children - success_threshold + 1`), otherwise `Running`; `Inverter` swaps `Success` and `Failure`; `Repeat` runs `times` times and stops early on anything other than `Success`.
- **State machine.** State ids are assigned in insertion order starting at `0`; `Hfsm::new(initial~ = 0)` chooses the starting id. `add_state(name, parent?)`, `add_transition(from, event, to, guard_fn~)` and `dispatch(event, bb)` return `true` only when a transition actually fires.
- **Response curves.** `Linear` is identity, `Quadratic` squares, `Logistic(k)` is `1 / (1 + exp(-k * (x - 0.5)))`, and `Inverse` is `1 - x`.
- **Targets.** The library builds for `wasm`, `wasm-gc`, `js` and `native` with no network dependencies.

## Live sheet

The project site at [moonbitstack.github.io/moonmind](https://moonbitstack.github.io/moonmind/) runs the library compiled to JavaScript: the decision machine ticks a tree, a state ladder and a utility selector on three perception dials, the decision terrain draws the utility envelope over threat × distance, and the playground plays a scripted 60-frame reel through the same engine.

## Conformance

CI verifies all targets on `ubuntu-26.04`, `macos-26`, and `windows-2025`, and runs a parallel `conformance` job covering `moon prove src/laws` formal invariants, `scripts/verify_mind_ref.py`, `moon test` conformance suite.

## License

Apache-2.0. See [LICENSE](LICENSE).
