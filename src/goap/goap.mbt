// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// Goal-Oriented Action Planning (GOAP) using A* search over symbolic world
// states. Single canonical engine shared by games, robotics, and moonkoog/plan.

///|
/// Symbolic key-value world state used by GOAP preconditions, effects, and goals.
pub struct WorldState {
  flags : Map[String, Bool]
}

///|
/// Creates an empty world state.
pub fn WorldState::new() -> WorldState {
  { flags: Map([]), }
}

///|
/// Creates a world state populated from `(key, value)` pairs.
pub fn WorldState::from_entries(entries : Array[(String, Bool)]) -> WorldState {
  let flags : Map[String, Bool] = Map([])
  for entry in entries {
    flags[entry.0] = entry.1
  }
  { flags, }
}

///|
/// Returns a copy of this world state.
pub fn WorldState::clone(self : WorldState) -> WorldState {
  let flags : Map[String, Bool] = Map([])
  for entry in self.flags {
    flags[entry.0] = entry.1
  }
  { flags, }
}

///|
/// Sets a boolean predicate `key` to `val`.
pub fn WorldState::set(self : WorldState, key : String, val : Bool) -> Unit {
  self.flags[key] = val
}

///|
/// Reads predicate `key` (`false` when unset).
pub fn WorldState::get(self : WorldState, key : String) -> Bool {
  self.flags.get(key).unwrap_or(false)
}

///|
/// Checks whether all predicates in `required` match this state.
pub fn WorldState::satisfies(self : WorldState, required : WorldState) -> Bool {
  for entry in required.flags {
    if self.get(entry.0) != entry.1 {
      return false
    }
  }
  true
}

///|
/// Applies all predicate updates in `effects` to a cloned world state.
pub fn WorldState::apply(self : WorldState, effects : WorldState) -> WorldState {
  let next = self.clone()
  for entry in effects.flags {
    next.set(entry.0, entry.1)
  }
  next
}

///|
/// Counts how many predicates in `goal` differ from this state (admissible
/// heuristic when every action flips at least one needed predicate).
pub fn WorldState::distance_to(self : WorldState, goal : WorldState) -> Int32 {
  let mut diff = 0
  for entry in goal.flags {
    if self.get(entry.0) != entry.1 {
      diff = diff + 1
    }
  }
  diff
}

///|
/// Canonical sorted key string for deduplicating visited states during search.
fn WorldState::signature(self : WorldState) -> String {
  let keys : Array[String] = []
  for entry in self.flags {
    keys.push(entry.0)
  }
  keys.sort()
  let buf = StringBuilder()
  for k in keys {
    if self.flags.get(k).unwrap_or(false) {
      buf.write_string(k)
      buf.write_string("=1;")
    } else {
      buf.write_string(k)
      buf.write_string("=0;")
    }
  }
  buf.to_string()
}

///|
/// One GOAP action with preconditions, effects, cost, and optional execution hook.
pub struct GoapAction {
  name : String
  cost : Double
  preconditions : WorldState
  effects : WorldState
  execute_fn : ((Double, @spec.Blackboard) -> @spec.Status)?
}

///|
/// Constructs a `GoapAction`.
pub fn GoapAction::new(
  name : String,
  cost~ : Double = 1.0,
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
/// Returns the action cost.
pub fn GoapAction::cost(self : GoapAction) -> Double {
  self.cost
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

///|
priv struct SearchNode {
  state : WorldState
  g : Double
  f : Double
  plan : Array[Int32]
}

///|
/// Optimal forward A* GOAP planner.
pub struct GoapPlanner {
  max_expansions : Int32
}

///|
/// Creates a `GoapPlanner` bounded by `max_expansions`.
pub fn GoapPlanner::new(max_expansions~ : Int32 = 1024) -> GoapPlanner {
  { max_expansions, }
}

///|
/// Searches for the minimum-cost sequence of action names transforming `start`
/// into a state satisfying `goal.desired`. Returns `None` if unreachable within
/// `max_expansions`.
pub fn GoapPlanner::plan(
  self : GoapPlanner,
  start : WorldState,
  actions : Array[GoapAction],
  goal : GoapGoal,
) -> Array[String]? {
  if start.satisfies(goal.desired) {
    return Some([])
  }
  let open : Array[SearchNode] = [
    {
      state: start.clone(),
      g: 0.0,
      f: start.distance_to(goal.desired).to_double(),
      plan: [],
    },
  ]
  let visited : Map[String, Double] = Map([])
  visited[start.signature()] = 0.0
  let mut expansions = 0
  while !open.is_empty() && expansions < self.max_expansions {
    // Select open node with lowest f-score.
    let mut best_idx = 0
    let mut best_f = open[0].f
    for i in 1..<open.length() {
      if open[i].f < best_f {
        best_f = open[i].f
        best_idx = i
      }
    }
    let cur = open.remove(best_idx)
    expansions = expansions + 1
    if cur.state.satisfies(goal.desired) {
      let names : Array[String] = []
      for idx in cur.plan {
        names.push(actions[idx].name)
      }
      return Some(names)
    }
    for ai in 0..<actions.length() {
      let act = actions[ai]
      if cur.state.satisfies(act.preconditions) {
        let next_state = cur.state.apply(act.effects)
        let sig = next_state.signature()
        let ng = cur.g + act.cost
        let known = visited.get(sig)
        if known is None || ng < known.unwrap() {
          visited[sig] = ng
          let np = cur.plan.copy()
          np.push(ai)
          let h = next_state.distance_to(goal.desired).to_double()
          open.push({ state: next_state, g: ng, f: ng + h, plan: np, })
        }
      }
    }
  }
  None
}

///|
/// Stateful `Brain` wrapper executing a GOAP plan and automatically replanning
/// whenever the current world state invalidates the next action's preconditions.
pub struct GoapBrain {
  planner : GoapPlanner
  actions : Array[GoapAction]
  goal : GoapGoal
  sense_fn : (@spec.Blackboard) -> WorldState
  mut active_plan : Array[String]
  mut step_idx : Int32
  mut replans : Int32
}

///|
/// Creates a `GoapBrain`.
pub fn GoapBrain::new(
  planner : GoapPlanner,
  actions : Array[GoapAction],
  goal : GoapGoal,
  sense_fn : (@spec.Blackboard) -> WorldState,
) -> GoapBrain {
  {
    planner,
    actions,
    goal,
    sense_fn,
    active_plan: [],
    step_idx: 0,
    replans: 0,
  }
}

///|
/// Returns the currently active plan step names.
pub fn GoapBrain::current_plan(self : GoapBrain) -> Array[String] {
  self.active_plan.copy()
}

///|
/// Returns how many times the brain triggered planning/replanning.
pub fn GoapBrain::replan_count(self : GoapBrain) -> Int32 {
  self.replans
}

///|
fn GoapBrain::find_action(self : GoapBrain, name : String) -> GoapAction? {
  for a in self.actions {
    if a.name == name {
      return Some(a)
    }
  }
  None
}

///|
/// Implements the shared `Brain` contract by planning and stepping through actions.
pub impl @spec.Brain for GoapBrain with fn tick(self, dt, bb) {
  let world = (self.sense_fn)(bb)
  if world.satisfies(self.goal.desired) {
    self.active_plan = []
    self.step_idx = 0
    return @spec.Status::Success
  }
  let need_replan = self.step_idx >= self.active_plan.length() ||
    (match self.find_action(self.active_plan[self.step_idx]) {
      Some(act) => !world.satisfies(act.preconditions)
      None => true
    })
  if need_replan {
    match self.planner.plan(world, self.actions, self.goal) {
      Some(p) => {
        self.active_plan = p
        self.step_idx = 0
        self.replans = self.replans + 1
      }
      None => return @spec.Status::Failure
    }
  }
  if self.step_idx >= self.active_plan.length() {
    return @spec.Status::Failure
  }
  match self.find_action(self.active_plan[self.step_idx]) {
    Some(act) => {
      let status = match act.execute_fn {
        Some(f) => f(dt, bb)
        None => @spec.Status::Success
      }
      match status {
        @spec.Status::Success => {
          self.step_idx = self.step_idx + 1
          if self.step_idx >= self.active_plan.length() {
            @spec.Status::Success
          } else {
            @spec.Status::Running
          }
        }
        @spec.Status::Failure => {
          self.active_plan = []
          self.step_idx = 0
          @spec.Status::Failure
        }
        @spec.Status::Running => @spec.Status::Running
      }
    }
    None => @spec.Status::Failure
  }
}
