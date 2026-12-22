// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// Hierarchical Task Network (HTN) planner with sandbox world-state snapshots
// and full backtracking across ordered decomposition methods.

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
/// Reference to either a primitive operator or a compound task.
#derive(Eq, Debug)
pub(all) enum TaskRef {
  /// Atomic executable operator.
  Primitive(String)
  /// Decomposable compound task.
  Compound(String)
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

///|
/// Complete HTN domain holding primitive operators and compound tasks.
pub struct HtnDomain {
  primitives : Map[String, PrimitiveTask]
  compounds : Map[String, CompoundTask]
}

///|
/// Creates an empty HTN domain.
pub fn HtnDomain::new() -> HtnDomain {
  { primitives: Map([]), compounds: Map([]), }
}

///|
/// Registers a primitive operator.
pub fn HtnDomain::add_primitive(self : HtnDomain, task : PrimitiveTask) -> Unit {
  self.primitives[task.name] = task
}

///|
/// Registers a compound task.
pub fn HtnDomain::add_compound(self : HtnDomain, task : CompoundTask) -> Unit {
  self.compounds[task.name] = task
}

///|
/// Resulting flat sequence of primitive operator names produced by planning.
#derive(Eq, Debug)
pub struct HtnPlan {
  steps : Array[String]
}

///|
/// Returns the planned operator step names.
pub fn HtnPlan::steps(self : HtnPlan) -> Array[String] {
  self.steps.copy()
}

///|
fn HtnDomain::decompose(
  self : HtnDomain,
  pending : Array[TaskRef],
  state : HtnState,
  acc : Array[String],
  depth : Int32,
  max_depth : Int32,
) -> Array[String]? {
  if depth > max_depth {
    return None
  }
  if pending.is_empty() {
    return Some(acc)
  }
  let head = pending[0]
  let tail : Array[TaskRef] = []
  for i in 1..<pending.length() {
    tail.push(pending[i])
  }
  match head {
    Primitive(name) =>
      match self.primitives.get(name) {
        Some(op) =>
          if (op.precondition)(state) {
            let next_state = state.clone()
            (op.effect)(next_state)
            let next_acc = acc.copy()
            next_acc.push(name)
            self.decompose(tail, next_state, next_acc, depth + 1, max_depth)
          } else {
            None
          }
        None => None
      }
    Compound(name) =>
      match self.compounds.get(name) {
        Some(ct) => {
          for m in ct.methods {
            if (m.precondition)(state) {
              let next_pending : Array[TaskRef] = []
              for sub in m.subtasks {
                next_pending.push(sub)
              }
              for rest in tail {
                next_pending.push(rest)
              }
              // Sandbox snapshot guarantees full rollback on deep branch failure.
              let snapshot = state.clone()
              match
                self.decompose(
                  next_pending,
                  snapshot,
                  acc.copy(),
                  depth + 1,
                  max_depth,
                ) {
                Some(ok) => return Some(ok)
                None => ()
              }
            }
          }
          None
        }
        None => None
      }
  }
}

///|
/// Plans a flat primitive action sequence to accomplish `root` from `start`
/// using backtracking decomposition.
pub fn HtnDomain::plan(
  self : HtnDomain,
  start : HtnState,
  root : TaskRef,
  max_depth~ : Int32 = 64,
) -> HtnPlan? {
  match self.decompose([root], start.clone(), [], 0, max_depth) {
    Some(steps) => Some({ steps, })
    None => None
  }
}

///|
/// Stateful `Brain` executing an HTN plan and replanning when invalidated.
pub struct HtnBrain {
  domain : HtnDomain
  root : TaskRef
  sense_fn : (@spec.Blackboard) -> HtnState
  mut plan : Array[String]
  mut cursor : Int32
}

///|
/// Creates an `HtnBrain`.
pub fn HtnBrain::new(
  domain : HtnDomain,
  root : TaskRef,
  sense_fn : (@spec.Blackboard) -> HtnState,
) -> HtnBrain {
  { domain, root, sense_fn, plan: [], cursor: 0, }
}

///|
/// Implements the shared `Brain` contract by decomposing and executing HTN tasks.
pub impl @spec.Brain for HtnBrain with fn tick(self, dt, bb) {
  if self.cursor >= self.plan.length() {
    let world = (self.sense_fn)(bb)
    match self.domain.plan(world, self.root) {
      Some(p) => {
        self.plan = p.steps
        self.cursor = 0
      }
      None => return @spec.Status::Failure
    }
  }
  if self.cursor >= self.plan.length() {
    return @spec.Status::Success
  }
  let name = self.plan[self.cursor]
  match self.domain.primitives.get(name) {
    Some(op) => {
      let st = match op.execute_fn {
        Some(f) => f(dt, bb)
        None => @spec.Status::Success
      }
      match st {
        @spec.Status::Success => {
          self.cursor = self.cursor + 1
          if self.cursor >= self.plan.length() {
            @spec.Status::Success
          } else {
            @spec.Status::Running
          }
        }
        @spec.Status::Failure => {
          self.plan = []
          self.cursor = 0
          @spec.Status::Failure
        }
        @spec.Status::Running => @spec.Status::Running
      }
    }
    None => @spec.Status::Failure
  }
}
