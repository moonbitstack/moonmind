///|
pub fn blackboard() -> @spec.Blackboard {
  @spec.Blackboard::new()
}

///|
pub fn parse_bt_xml(xml_src : String) -> @bt.BehaviorTree raise @bt.BtError {
  @bt.parse_bt_xml(xml_src)
}

///|
pub fn hfsm(initial~ : Int32 = 0) -> @hfsm.Hfsm {
  @hfsm.Hfsm::new(initial~)
}
