///|
/// Outcome of one decision tick.
///
/// `Running` asks the caller to keep ticking the same brain on the next frame;
/// `Success` and `Failure` report a resolved branch of the current frame.
#derive(Eq, Debug)
pub(all) enum Status {
  /// Still in progress; tick again next frame.
  Running
  /// Resolved with success this frame.
  Success
  /// Resolved with failure this frame.
  Failure
}

///|
/// Value stored under a blackboard key.
#derive(Eq, Debug)
pub(all) enum BbValue {
  /// Boolean perception such as a spotted-enemy flag.
  Bool(Bool)
  /// Signed 32-bit integer such as an ammo count or target id.
  Int(Int32)
  /// Normalised floating-point perception in `[0.0, 1.0]`.
  Float(Double)
  /// Short text label such as a named target.
  Str(String)
}

///|
/// Shared key-value perception board read by conditions, actions and
/// considerations during a tick.
pub struct Blackboard {
  entries : Map[String, BbValue]
}

///|
/// Creates an empty blackboard.
pub fn Blackboard::new() -> Blackboard {
  { entries: Map([]), }
}

///|
/// Writes `val` under `key`, replacing any previous value.
pub fn Blackboard::set(self : Blackboard, key : String, val : BbValue) -> Unit {
  self.entries[key] = val
}

///|
/// Reads the raw value under `key`, or `None` when unset.
pub fn Blackboard::get(self : Blackboard, key : String) -> BbValue? {
  self.entries.get(key)
}

///|
/// Reads `key` as a boolean; unset or non-boolean values read as `false`.
pub fn Blackboard::get_bool(self : Blackboard, key : String) -> Bool {
  match self.entries.get(key) {
    Some(BbValue::Bool(b)) => b
    _ => false
  }
}

///|
/// Reads `key` as a float; returns `default` when it is unset or not a float.
pub fn Blackboard::get_float(
  self : Blackboard,
  key : String,
  default~ : Double = 0.0,
) -> Double {
  match self.entries.get(key) {
    Some(BbValue::Float(f)) => f
    _ => default
  }
}

///|
/// Anything that can decide once per frame.
///
/// Implement this open trait to plug a behavior tree, state machine, utility
/// selector or external planner into the same tick loop.
pub(open) trait Brain {
  /// Advances the brain by `dt` seconds using the shared blackboard and
  /// returns this frame's status.
  fn tick(Self, Double, Blackboard) -> Status
}
