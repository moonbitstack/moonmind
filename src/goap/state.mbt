// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// Symbolic GOAP world states (boolean flags + integer counters), actions with
// static or state-dependent costs, and prioritized goals.

///|
/// Symbolic key-value world state with boolean flags and integer counters.
pub struct WorldState {
  flags : Map[String, Bool]
  nums : Map[String, Int32]
}

///|
/// Creates an empty world state.
pub fn WorldState::new() -> WorldState {
  { flags: Map([]), nums: Map([]), }
}

///|
/// Creates a world state populated from `(key, value)` boolean pairs.
pub fn WorldState::from_entries(entries : Array[(String, Bool)]) -> WorldState {
  let flags : Map[String, Bool] = Map([])
  for entry in entries {
    flags[entry.0] = entry.1
  }
  { flags, nums: Map([]), }
}

///|
/// Returns a copy of this world state.
pub fn WorldState::clone(self : WorldState) -> WorldState {
  let flags : Map[String, Bool] = Map([])
  for entry in self.flags {
    flags[entry.0] = entry.1
  }
  let nums : Map[String, Int32] = Map([])
  for entry in self.nums {
    nums[entry.0] = entry.1
  }
  { flags, nums, }
}

///|
/// Sets a boolean predicate `key` to `val`.
pub fn WorldState::set(self : WorldState, key : String, val : Bool) -> Unit {
  self.flags[key] = val
}

///|
/// Reads boolean predicate `key` (`false` when unset).
pub fn WorldState::get(self : WorldState, key : String) -> Bool {
  self.flags.get(key).unwrap_or(false)
}

///|
/// Sets an integer predicate `key` to `val`.
pub fn WorldState::set_num(
  self : WorldState,
  key : String,
  val : Int32,
) -> Unit {
  self.nums[key] = val
}

///|
/// Reads integer predicate `key` (`0` when unset).
pub fn WorldState::get_num(self : WorldState, key : String) -> Int32 {
  self.nums.get(key).unwrap_or(0)
}

///|
/// Checks whether all predicates in `required` match (`nums` require `>=`).
pub fn WorldState::satisfies(self : WorldState, required : WorldState) -> Bool {
  for entry in required.flags {
    if self.get(entry.0) != entry.1 {
      return false
    }
  }
  for entry in required.nums {
    if self.get_num(entry.0) < entry.1 {
      return false
    }
  }
  true
}

///|
/// Applies boolean replacements and additive integer deltas from `effects`.
pub fn WorldState::apply(self : WorldState, effects : WorldState) -> WorldState {
  let next = self.clone()
  for entry in effects.flags {
    next.set(entry.0, entry.1)
  }
  for entry in effects.nums {
    next.set_num(entry.0, next.get_num(entry.0) + entry.1)
  }
  next
}

///|
/// Counts mismatched goal predicates (admissible when each step closes at most 1).
pub fn WorldState::distance_to(self : WorldState, goal : WorldState) -> Int32 {
  let mut diff = 0
  for entry in goal.flags {
    if self.get(entry.0) != entry.1 {
      diff = diff + 1
    }
  }
  for entry in goal.nums {
    if self.get_num(entry.0) < entry.1 {
      diff = diff + 1
    }
  }
  diff
}

///|
fn WorldState::signature(self : WorldState) -> String {
  let fkeys : Array[String] = []
  for entry in self.flags {
    fkeys.push(entry.0)
  }
  fkeys.sort()
  let buf = StringBuilder()
  for k in fkeys {
    buf.write_string(k)
    buf.write_string(
      if self.flags.get(k).unwrap_or(false) {
        "=1;"
      } else {
        "=0;"
      },
    )
  }
  if !self.nums.is_empty() {
    let nkeys : Array[String] = []
    for entry in self.nums {
      nkeys.push(entry.0)
    }
    nkeys.sort()
    for k in nkeys {
      buf.write_string("#")
      buf.write_string(k)
      buf.write_string("=")
      buf.write_string(self.nums.get(k).unwrap_or(0).to_string())
      buf.write_string(";")
    }
  }
  buf.to_string()
}

///|
/// One GOAP action with preconditions, effects, static/dynamic cost, and hook.
pub struct GoapAction {
  name : String
  cost : Double
  cost_fn : ((WorldState) -> Double)?
  preconditions : WorldState
  effects : WorldState
  execute_fn : ((Double, @spec.Blackboard) -> @spec.Status)?
}

///|
/// Constructs a `GoapAction`.
pub fn GoapAction::new(
  name : String,
  cost~ : Double = 1.0,
  cost_fn? : (WorldState) -> Double,
  preconditions~ : WorldState = WorldState::new(),
  effects~ : WorldState = WorldState::new(),
  execute_fn? : (Double, @spec.Blackboard) -> @spec.Status,
) -> GoapAction {
  {
    name,
    cost: if cost < 0.0 {
      0.0
    } else {
      cost
    },
    cost_fn,
    preconditions,
    effects,
    execute_fn,
  }
}

///|
/// Returns the action name.
pub fn GoapAction::name(self : GoapAction) -> String {
  self.name
}

///|
/// Returns the static action cost.
pub fn GoapAction::cost(self : GoapAction) -> Double {
  self.cost
}

///|
/// Evaluates the action cost in `state` (uses `cost_fn` when present).
pub fn GoapAction::cost_in(self : GoapAction, state : WorldState) -> Double {
  let c = match self.cost_fn {
    Some(f) => f(state)
    None => self.cost
  }
  if c < 0.0 {
    0.0
  } else {
    c
  }
}

///|
/// Named GOAP goal with priority and desired world predicates.
pub struct GoapGoal {
  name : String
  priority : Double
  desired : WorldState
}

///|
/// Constructs a `GoapGoal`.
pub fn GoapGoal::new(
  name : String,
  desired : WorldState,
  priority~ : Double = 1.0,
) -> GoapGoal {
  { name, priority, desired, }
}
