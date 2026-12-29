// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// Mutable HTN world state, task references, primitive operators, and methods.

///|
/// Mutable key-value state used during HTN planning and backtracking.
pub struct HtnState {
  flags : Map[String, Bool]
}

///|
/// Creates an empty HTN state.
pub fn HtnState::new() -> HtnState {
  { flags: Map([]), }
}

///|
/// Creates an HTN state from `(key, value)` pairs.
pub fn HtnState::from_entries(entries : Array[(String, Bool)]) -> HtnState {
  let flags : Map[String, Bool] = Map([])
  for e in entries {
    flags[e.0] = e.1
  }
  { flags, }
}

///|
/// Clones the HTN state for backtracking isolation.
pub fn HtnState::clone(self : HtnState) -> HtnState {
  let flags : Map[String, Bool] = Map([])
  for e in self.flags {
    flags[e.0] = e.1
  }
  { flags, }
}

///|
/// Sets a boolean fact.
pub fn HtnState::set(self : HtnState, key : String, val : Bool) -> Unit {
  self.flags[key] = val
}

///|
/// Reads a boolean fact (`false` when unset).
pub fn HtnState::get(self : HtnState, key : String) -> Bool {
  self.flags.get(key).unwrap_or(false)
}

///|
/// Reference to a primitive operator, compound task, or hot-swappable slot.
#derive(Eq, Debug)
pub(all) enum TaskRef {
  /// Atomic executable operator.
  Primitive(String)
  /// Decomposable compound task.
  Compound(String)
  /// Dynamic runtime slot resolved from `HtnDomain::slots`.
  Slot(String)
}

///|
/// Atomic operator with precondition check, simulated effect, and optional hook.
pub struct PrimitiveTask {
  name : String
  precondition : (HtnState) -> Bool
  effect : (HtnState) -> Unit
  execute_fn : ((Double, @spec.Blackboard) -> @spec.Status)?
}

///|
/// Constructs a `PrimitiveTask`.
pub fn PrimitiveTask::new(
  name : String,
  precondition~ : (HtnState) -> Bool = fn(_) { true },
  effect~ : (HtnState) -> Unit = fn(_) { () },
  execute_fn? : (Double, @spec.Blackboard) -> @spec.Status,
) -> PrimitiveTask {
  { name, precondition, effect, execute_fn, }
}

///|
/// One ordered decomposition method for a `CompoundTask`.
pub struct Method {
  name : String
  precondition : (HtnState) -> Bool
  subtasks : Array[TaskRef]
}

///|
/// Constructs a `Method`.
pub fn Method::new(
  name : String,
  subtasks : Array[TaskRef],
  precondition~ : (HtnState) -> Bool = fn(_) { true },
) -> Method {
  { name, precondition, subtasks, }
}

///|
/// Compound task containing ordered candidate methods.
pub struct CompoundTask {
  name : String
  methods : Array[Method]
}

///|
/// Constructs a `CompoundTask`.
pub fn CompoundTask::new(
  name : String,
  methods : Array[Method],
) -> CompoundTask {
  { name, methods, }
}
