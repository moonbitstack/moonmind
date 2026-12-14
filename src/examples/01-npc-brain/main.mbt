///|
fn main {
  let xml = "<root><BehaviorTree ID=\"Patrol\"><Sequence><Inverter><Condition ID=\"has_enemy\"/></Inverter><Action ID=\"patrol\"/></Sequence></BehaviorTree></root>"
  let tree = @moonmind.parse_bt_xml(xml) catch { _ => return }
  let reg = @bt.ActionRegistry::new()
  reg.register_condition("has_enemy", fn(bb) { bb.get_bool("enemy") })
  reg.register_action("patrol", fn(_, _) { @spec.Status::Success })
  let bb = @moonmind.blackboard()
  let st = tree.tick(0.016, bb, reg)
  let st_str = match st {
    @spec.Status::Success => "Success"
    @spec.Status::Failure => "Failure"
    @spec.Status::Running => "Running"
  }
  println("01-npc-brain OK: status=\{st_str}")
}
