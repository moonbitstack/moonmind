# moonmind

Per-frame low-latency decision AI in MoonBit: `seq.Arena` behavior trees with BehaviorTree.CPP XML loading, StateSmith-style HFSM, utility AI response curves, and async `Brain` polling slots.

## Quick Start

```moonbit
test "readme_quick_start" {
  let xml = "<root><BehaviorTree ID=\"Guard\"><Action ID=\"watch\"/></BehaviorTree></root>"
  let tree = @moonmind.parse_bt_xml(xml)
  let reg = @bt.ActionRegistry::new()
  reg.register_action("watch", fn(_, _) { @spec.Status::Success })
  let bb = @moonmind.blackboard()
  assert_eq(tree.tick(0.016, bb, reg), @spec.Status::Success)
}
```

## Conformance

- BehaviorTree.CPP XML, StateSmith HFSM parent bubbling, and utility scoring laws verified in `src/laws` (`moon prove src/laws`) and `scripts/verify_mind_ref.py`.
- All 4 targets (`wasm`, `wasm-gc`, `js`, `native`) tested on CI.
