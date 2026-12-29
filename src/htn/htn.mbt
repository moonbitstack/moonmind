// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// HTN domain decomposition with sandbox backtracking, Fluid-HTN Method
// Traversal Record (MTR) preemption, and dynamic Slot mounting.

///|
/// Complete HTN domain holding primitive operators, compound tasks, and slots.
pub struct HtnDomain {
  primitives : Map[String, PrimitiveTask]
  compounds : Map[String, CompoundTask]
  slots : Map[String, TaskRef]
}

///|
/// Creates an empty HTN domain.
pub fn HtnDomain::new() -> HtnDomain {
  { primitives: Map([]), compounds: Map([]), slots: Map([]), }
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
/// Mounts or replaces a dynamic task target at `slot_name`.
pub fn HtnDomain::mount_slot(
  self : HtnDomain,
  slot_name : String,
  target : TaskRef,
) -> Unit {
  self.slots[slot_name] = target
}

///|
/// Resulting flat sequence of primitive operator names and its Method Traversal
/// Record (`mtr`) used for strict priority preemption comparison.
#derive(Eq, Debug)
pub struct HtnPlan {
  steps : Array[String]
  mtr : Array[Int32]
}

///|
/// Returns the planned operator step names.
pub fn HtnPlan::steps(self : HtnPlan) -> Array[String] {
  self.steps.copy()
}

///|
/// Returns the Method Traversal Record (`mtr`) of method indices chosen.
pub fn HtnPlan::mtr(self : HtnPlan) -> Array[Int32] {
  self.mtr.copy()
}

///|
/// Lexicographically compares two Method Traversal Records.
/// Returns `-1` when `a` has strictly higher priority than `b`, `0` when equal,
/// and `1` when `a` has lower priority.
pub fn compare_mtr(a : Array[Int32], b : Array[Int32]) -> Int32 {
  let n = if a.length() < b.length() { a.length() } else { b.length() }
  for i in 0..<n {
    if a[i] < b[i] {
      return -1
    }
    if a[i] > b[i] {
      return 1
    }
  }
  a.length().compare(b.length())
}

///|
fn HtnDomain::decompose(
  self : HtnDomain,
  pending : Array[TaskRef],
  state : HtnState,
  acc : Array[String],
  mtr : Array[Int32],
  depth : Int32,
  max_depth : Int32,
) -> (Array[String], Array[Int32])? {
  if depth > max_depth {
    return None
  }
  if pending.is_empty() {
    return Some((acc, mtr))
  }
  let head = pending[0]
  let tail : Array[TaskRef] = []
  for i in 1..<pending.length() {
    tail.push(pending[i])
  }
  match head {
    Slot(slot_name) =>
      match self.slots.get(slot_name) {
        Some(target) => {
          let next_pending : Array[TaskRef] = [target]
          for rest in tail {
            next_pending.push(rest)
          }
          self.decompose(next_pending, state, acc, mtr, depth + 1, max_depth)
        }
        None => None
      }
    Primitive(name) =>
      match self.primitives.get(name) {
        Some(op) =>
          if (op.precondition)(state) {
            let next_state = state.clone()
            (op.effect)(next_state)
            let next_acc = acc.copy()
            next_acc.push(name)
            self.decompose(
              tail,
              next_state,
              next_acc,
              mtr,
              depth + 1,
              max_depth,
            )
          } else {
            None
          }
        None => None
      }
    Compound(name) =>
      match self.compounds.get(name) {
        Some(ct) => {
          for mi in 0..<ct.methods.length() {
            let m = ct.methods[mi]
            if (m.precondition)(state) {
              let next_pending : Array[TaskRef] = []
              for sub in m.subtasks {
                next_pending.push(sub)
              }
              for rest in tail {
                next_pending.push(rest)
              }
              let next_mtr = mtr.copy()
              next_mtr.push(mi)
              let snapshot = state.clone()
              match
                self.decompose(
                  next_pending,
                  snapshot,
                  acc.copy(),
                  next_mtr,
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
/// Plans a flat primitive action sequence and its MTR from `start` for `root`.
pub fn HtnDomain::plan(
  self : HtnDomain,
  start : HtnState,
  root : TaskRef,
  max_depth~ : Int32 = 64,
) -> HtnPlan? {
  match self.decompose([root], start.clone(), [], [], 0, max_depth) {
    Some((steps, mtr)) => Some({ steps, mtr, })
    None => None
  }
}

///|
/// Stateful `Brain` executing an HTN plan with `MTR` priority preemption.
pub struct HtnBrain {
  domain : HtnDomain
  root : TaskRef
  sense_fn : (@spec.Blackboard) -> HtnState
  mut plan : Array[String]
  mut last_mtr : Array[Int32]
  mut cursor : Int32
  mut preempt_count : Int32
}

///|
/// Creates an `HtnBrain`.
pub fn HtnBrain::new(
  domain : HtnDomain,
  root : TaskRef,
  sense_fn : (@spec.Blackboard) -> HtnState,
) -> HtnBrain {
  {
    domain,
    root,
    sense_fn,
    plan: [],
    last_mtr: [],
    cursor: 0,
    preempt_count: 0,
  }
}

///|
/// Returns the active plan's Method Traversal Record.
pub fn HtnBrain::last_mtr(self : HtnBrain) -> Array[Int32] {
  self.last_mtr.copy()
}

///|
/// Returns how many times a strictly higher-priority MTR preempted execution.
pub fn HtnBrain::preempt_count(self : HtnBrain) -> Int32 {
  self.preempt_count
}

///|
/// Re-evaluates the domain and preempts the active plan only when the new plan
/// achieves a strictly lower lexicographical `MTR`. Returns `true` if preempted.
pub fn HtnBrain::reevaluate(self : HtnBrain, bb : @spec.Blackboard) -> Bool {
  let world = (self.sense_fn)(bb)
  match self.domain.plan(world, self.root) {
    Some(cand) =>
      if self.plan.is_empty() || compare_mtr(cand.mtr, self.last_mtr) < 0 {
        let was_running = self.cursor < self.plan.length() &&
          !self.plan.is_empty()
        self.plan = cand.steps
        self.last_mtr = cand.mtr
        self.cursor = 0
        if was_running {
          self.preempt_count = self.preempt_count + 1
          return true
        }
      }
    None => ()
  }
  false
}

///|
/// Implements the shared `Brain` contract by decomposing and executing HTN tasks.
pub impl @spec.Brain for HtnBrain with fn tick(self, dt, bb) {
  let world = (self.sense_fn)(bb)
  if self.cursor >= self.plan.length() {
    match self.domain.plan(world, self.root) {
      Some(p) => {
        self.plan = p.steps
        self.last_mtr = p.mtr
        self.cursor = 0
      }
      None => return @spec.Status::Failure
    }
  } else {
    let _ = self.reevaluate(bb)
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
          self.last_mtr = []
          self.cursor = 0
          @spec.Status::Failure
        }
        @spec.Status::Running => @spec.Status::Running
      }
    }
    None => @spec.Status::Failure
  }
}
