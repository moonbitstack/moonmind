// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// Hierarchical Finite State Machine (HFSM) with LCA exact on_exit/on_enter
// hook ordering, shallow/deep history restoration, and embedded `Brain` states.

///|
/// One state of a hierarchical state machine.
#derive(Eq, Debug)
pub struct StateDef {
  id : Int32
  name : String
  parent : Int32?
}

///|
/// A named, optionally guarded transition between two states.
pub struct Transition {
  from : Int32
  event : String
  to : Int32
  guard_fn : (@spec.Blackboard) -> Bool
}

///|
/// Hierarchical finite state machine with LCA hook chaining, history tracking,
/// and optional per-state embedded `Brain` sub-controllers.
pub struct Hfsm {
  states : Array[StateDef]
  transitions : Array[Transition]
  on_enter : Map[Int32, (@spec.Blackboard) -> Unit]
  on_exit : Map[Int32, (@spec.Blackboard) -> Unit]
  on_tick : Map[Int32, (Double, @spec.Blackboard) -> @spec.Status]
  brains : Map[Int32, &@spec.Brain]
  last_child : Map[Int32, Int32]
  last_leaf : Map[Int32, Int32]
  mut current : Int32
  history : Array[Int32]
}

///|
/// Creates a state machine whose active state is `initial`.
pub fn Hfsm::new(initial~ : Int32 = 0) -> Hfsm {
  {
    states: [],
    transitions: [],
    on_enter: Map([]),
    on_exit: Map([]),
    on_tick: Map([]),
    brains: Map([]),
    last_child: Map([]),
    last_leaf: Map([]),
    current: initial,
    history: [initial],
  }
}

///|
/// Adds a state named `name` and returns its numeric id.
pub fn Hfsm::add_state(self : Hfsm, name : String, parent? : Int32) -> Int32 {
  let id = self.states.length()
  self.states.push({ id, name, parent, })
  id
}

///|
/// Registers lifecycle hooks (`on_enter`, `on_exit`, `on_tick`) for `state_id`.
pub fn Hfsm::set_hooks(
  self : Hfsm,
  state_id : Int32,
  on_enter? : (@spec.Blackboard) -> Unit,
  on_exit? : (@spec.Blackboard) -> Unit,
  on_tick? : (Double, @spec.Blackboard) -> @spec.Status,
) -> Unit {
  if on_enter is Some(f) {
    self.on_enter[state_id] = f
  }
  if on_exit is Some(f) {
    self.on_exit[state_id] = f
  }
  if on_tick is Some(f) {
    self.on_tick[state_id] = f
  }
}

///|
/// Embeds any `@spec.Brain` (e.g. a BehaviorTree or GoapBrain) inside `state_id`.
pub fn Hfsm::attach_brain(
  self : Hfsm,
  state_id : Int32,
  brain : &@spec.Brain,
) -> Unit {
  self.brains[state_id] = brain
}

///|
/// Declares a transition from state id `from` to state id `to` on `event`.
pub fn Hfsm::add_transition(
  self : Hfsm,
  from : Int32,
  event : String,
  to : Int32,
  guard_fn~ : (@spec.Blackboard) -> Bool = fn(_) { true },
) -> Unit {
  self.transitions.push({ from, event, to, guard_fn, })
}

///|
/// Returns the id of the currently active state.
pub fn Hfsm::current_state(self : Hfsm) -> Int32 {
  self.current
}

///|
/// Builds ancestor chain from `state` up to the root (`[state, parent, ...]`).
fn Hfsm::ancestors(self : Hfsm, state : Int32) -> Array[Int32] {
  let chain : Array[Int32] = []
  let mut cursor : Int32? = Some(state)
  let mut guard_cnt = 0
  while cursor is Some(st) && guard_cnt < 128 {
    chain.push(st)
    if st >= 0 && st < self.states.length() {
      cursor = self.states[st].parent
    } else {
      cursor = None
    }
    guard_cnt = guard_cnt + 1
  }
  chain
}

///|
/// Transitions to `target` executing exact LCA bottom-up `on_exit` then
/// top-down `on_enter` hooks without invoking hooks on shared ancestors.
fn Hfsm::transition_to(
  self : Hfsm,
  target : Int32,
  bb : @spec.Blackboard,
) -> Unit {
  let from_chain = self.ancestors(self.current)
  let to_chain = self.ancestors(target)
  let mut lca : Int32? = None
  for s in from_chain {
    if to_chain.contains(s) {
      lca = Some(s)
      break
    }
  }
  // Record shallow & deep history on exited ancestors.
  for i in 0..<from_chain.length() {
    let s = from_chain[i]
    if lca is Some(a) && s == a {
      break
    }
    if i > 0 {
      self.last_child[s] = from_chain[i - 1]
    }
    self.last_leaf[s] = self.current
    if self.on_exit.get(s) is Some(f) {
      f(bb)
    }
  }
  // Enter new states top-down below LCA.
  let enter_seq : Array[Int32] = []
  for s in to_chain {
    if lca is Some(a) && s == a {
      break
    }
    enter_seq.push(s)
  }
  let mut idx = enter_seq.length() - 1
  while idx >= 0 {
    let s = enter_seq[idx]
    if self.on_enter.get(s) is Some(f) {
      f(bb)
    }
    idx = idx - 1
  }
  self.current = target
  self.history.push(target)
}

///|
/// Dispatches `event` from the active state, bubbling up its parent chain.
pub fn Hfsm::dispatch(
  self : Hfsm,
  event : String,
  bb : @spec.Blackboard,
) -> Bool {
  let mut cursor : Int32? = Some(self.current)
  while cursor is Some(st) {
    for tr in self.transitions {
      if tr.from == st && tr.event == event && (tr.guard_fn)(bb) {
        self.transition_to(tr.to, bb)
        return true
      }
    }
    if st >= 0 && st < self.states.length() {
      cursor = self.states[st].parent
    } else {
      cursor = None
    }
  }
  false
}

///|
/// Restores the last direct child of `parent` (shallow history) when known.
pub fn Hfsm::restore_shallow(
  self : Hfsm,
  parent : Int32,
  bb : @spec.Blackboard,
) -> Bool {
  match self.last_child.get(parent) {
    Some(ch) => {
      self.transition_to(ch, bb)
      true
    }
    None => false
  }
}

///|
/// Restores the last active leaf descendant of `parent` (deep history).
pub fn Hfsm::restore_deep(
  self : Hfsm,
  parent : Int32,
  bb : @spec.Blackboard,
) -> Bool {
  match self.last_leaf.get(parent) {
    Some(leaf) => {
      self.transition_to(leaf, bb)
      true
    }
    None => false
  }
}

///|
/// Ticks the active state's embedded `Brain` or `on_tick` hook.
pub fn Hfsm::tick(
  self : Hfsm,
  dt : Double,
  bb : @spec.Blackboard,
) -> @spec.Status {
  match self.brains.get(self.current) {
    Some(b) => b.tick(dt, bb)
    None =>
      match self.on_tick.get(self.current) {
        Some(f) => f(dt, bb)
        None => @spec.Status::Running
      }
  }
}

///|
/// Ready-made `Brain` adapter wrapping an `Hfsm`.
pub struct HfsmBrain {
  machine : Hfsm
}

///|
/// Wraps an `Hfsm` into a `@spec.Brain`.
pub fn HfsmBrain::new(machine : Hfsm) -> HfsmBrain {
  { machine, }
}

///|
/// Implements the shared `Brain` contract by forwarding to `Hfsm::tick`.
pub impl @spec.Brain for HfsmBrain with fn tick(self, dt, bb) {
  self.machine.tick(dt, bb)
}
