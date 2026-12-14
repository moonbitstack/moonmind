---
name: moonmind
description: Per-frame behavior trees (BehaviorTree.CPP XML), HFSM, utility AI and async Brain trait in MoonBit.
---

# moonmind

Use `@moonmind` for behavior trees, hierarchical state machines, and utility AI scoring.

```moonbit
test "skill_hfsm" {
  let sm = @moonmind.hfsm(initial=0)
  let s0 = sm.add_state("Idle")
  let s1 = sm.add_state("Run")
  sm.add_transition(s0, "go", s1)
  assert_true(sm.dispatch("go", @moonmind.blackboard()))
  assert_eq(sm.current_state(), s1)
}
```
