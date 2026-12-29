// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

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
  /// Signed 64-bit integer such as an entity handle or tick counter.
  Int64(Int64)
  /// Floating-point perception or parameter.
  Float(Double)
  /// 2D spatial coordinate or direction vector.
  Vec2(Double, Double)
  /// 3D spatial coordinate or direction vector.
  Vec3(Double, Double, Double)
  /// Short text label such as a named target.
  Str(String)
}

///|
/// Shared key-value perception board read by conditions, actions and
/// considerations during a tick. Supports monotonic per-key change versions
/// and zero-copy lexical fallback to a parent scope.
pub struct Blackboard {
  entries : Map[String, BbValue]
  versions : Map[String, Int64]
  parent : Blackboard?
}

///|
/// Creates an empty blackboard.
pub fn Blackboard::new() -> Blackboard {
  { entries: Map([]), versions: Map([]), parent: None, }
}

///|
/// Creates a child blackboard whose missing keys fall back to `parent`.
pub fn Blackboard::with_parent(parent : Blackboard) -> Blackboard {
  { entries: Map([]), versions: Map([]), parent: Some(parent), }
}

///|
/// Writes `val` under `key`, replacing any previous value and advancing its
/// monotonic version counter.
#alias("_[_]=_")
pub fn Blackboard::set(self : Blackboard, key : String, val : BbValue) -> Unit {
  self.entries[key] = val
  let next_ver = self.versions.get(key).unwrap_or(0L) + 1L
  self.versions[key] = next_ver
}

///|
/// Reads the raw value under `key`, falling back to `parent` scopes if unset.
#alias("_[_]")
pub fn Blackboard::get(self : Blackboard, key : String) -> BbValue? {
  match self.entries.get(key) {
    Some(v) => Some(v)
    None =>
      match self.parent {
        Some(p) => p.get(key)
        None => None
      }
  }
}

///|
/// Returns the monotonic write version for `key` (`0` when never written in
/// this scope or its ancestors).
pub fn Blackboard::version_of(self : Blackboard, key : String) -> Int64 {
  match self.versions.get(key) {
    Some(v) => v
    None =>
      match self.parent {
        Some(p) => p.version_of(key)
        None => 0L
      }
  }
}

///|
/// Reads `key` as a boolean; unset or non-boolean values read as `false`.
pub fn Blackboard::get_bool(self : Blackboard, key : String) -> Bool {
  match self.get(key) {
    Some(BbValue::Bool(b)) => b
    _ => false
  }
}

///|
/// Reads `key` as a 32-bit integer; returns `default` when unset or mismatched.
pub fn Blackboard::get_int(
  self : Blackboard,
  key : String,
  default~ : Int32 = 0,
) -> Int32 {
  match self.get(key) {
    Some(BbValue::Int(i)) => i
    _ => default
  }
}

///|
/// Reads `key` as a 64-bit integer; returns `default` when unset or mismatched.
pub fn Blackboard::get_int64(
  self : Blackboard,
  key : String,
  default~ : Int64 = 0L,
) -> Int64 {
  match self.get(key) {
    Some(BbValue::Int64(i)) => i
    _ => default
  }
}

///|
/// Reads `key` as a float; returns `default` when it is unset or not a float.
pub fn Blackboard::get_float(
  self : Blackboard,
  key : String,
  default~ : Double = 0.0,
) -> Double {
  match self.get(key) {
    Some(BbValue::Float(f)) => f
    _ => default
  }
}

///|
/// Reads `key` as a string; returns `default` when unset or mismatched.
pub fn Blackboard::get_str(
  self : Blackboard,
  key : String,
  default~ : String = "",
) -> String {
  match self.get(key) {
    Some(BbValue::Str(s)) => s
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
