///|
/// Creates an empty shared blackboard.
pub fn blackboard() -> @spec.Blackboard {
  @spec.Blackboard::new()
}

///|
/// Loads the first `<BehaviorTree>` element from `xml_src`.
///
/// Convenience wrapper around `@bt.parse_bt_xml`.
pub fn parse_bt_xml(xml_src : String) -> @bt.BehaviorTree raise @bt.BtError {
  @bt.parse_bt_xml(xml_src)
}

///|
/// Creates a hierarchical state machine whose initial state id is `initial`.
///
/// Convenience wrapper around `@hfsm.Hfsm::new`.
pub fn hfsm(initial~ : Int32 = 0) -> @hfsm.Hfsm {
  @hfsm.Hfsm::new(initial~)
}
