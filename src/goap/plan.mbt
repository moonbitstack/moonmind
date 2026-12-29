// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// Forward A* GOAP planner with 64-bit bitmask fast path, binary heap open set,
// and multi-goal priority `GoapBrain`.

///|
priv struct BitNode {
  bits : UInt64
  g : Double
  f : Double
  plan : Array[Int32]
}

///|
priv struct SearchNode {
  state : WorldState
  g : Double
  f : Double
  plan : Array[Int32]
}

///|
fn collect_bit_keys(
  start : WorldState,
  actions : Array[GoapAction],
  goal : GoapGoal,
) -> Map[String, Int32]? {
  if !start.nums.is_empty() || !goal.desired.nums.is_empty() {
    return None
  }
  let idx : Map[String, Int32] = Map([])
  let add = fn(k : String) -> Bool {
    if !idx.contains(k) {
      let n = idx.length()
      if n >= 64 {
        return false
      }
      idx[k] = n
    }
    true
  }
  for e in start.flags {
    if !add(e.0) {
      return None
    }
  }
  for e in goal.desired.flags {
    if !add(e.0) {
      return None
    }
  }
  for act in actions {
    if !act.preconditions.nums.is_empty() ||
      !act.effects.nums.is_empty() ||
      act.cost_fn is Some(_) {
      return None
    }
    for e in act.preconditions.flags {
      if !add(e.0) {
        return None
      }
    }
    for e in act.effects.flags {
      if !add(e.0) {
        return None
      }
    }
  }
  Some(idx)
}

///|
fn encode_mask(ws : WorldState, idx : Map[String, Int32]) -> (UInt64, UInt64) {
  let mut mask = 0UL
  let mut vals = 0UL
  for e in ws.flags {
    if idx.get(e.0) is Some(bit) {
      let b = 1UL << bit
      mask = mask | b
      if e.1 {
        vals = vals | b
      }
    }
  }
  (mask, vals)
}

///|
fn plan_bitmask(
  start : WorldState,
  actions : Array[GoapAction],
  goal : GoapGoal,
  idx : Map[String, Int32],
  max_expansions : Int32,
) -> Array[String]? {
  let (_, start_bits) = encode_mask(start, idx)
  let (goal_mask, goal_vals) = encode_mask(goal.desired, idx)
  if (start_bits & goal_mask) == goal_vals {
    return Some([])
  }
  let pre_m : Array[UInt64] = []
  let pre_v : Array[UInt64] = []
  let eff_m : Array[UInt64] = []
  let eff_v : Array[UInt64] = []
  for act in actions {
    let (pm, pv) = encode_mask(act.preconditions, idx)
    let (em, ev) = encode_mask(act.effects, idx)
    pre_m.push(pm)
    pre_v.push(pv)
    eff_m.push(em)
    eff_v.push(ev)
  }
  let cmp = fn(a : BitNode, b : BitNode) -> Int32 { a.f.compare(b.f) }
  let open : @heap.DaryHeap[BitNode] = @heap.DaryHeap::new_by(cmp~, arity=2) catch {
    _ => return None
  }
  let h0 = ((start_bits ^ goal_vals) & goal_mask).popcnt().to_double()
  open.push({ bits: start_bits, g: 0.0, f: h0, plan: [], })
  let visited : Map[UInt64, Double] = Map([])
  visited[start_bits] = 0.0
  let mut expansions = 0
  while !open.is_empty() && expansions < max_expansions {
    let cur = match open.pop() {
      Some(n) => n
      None => break
    }
    expansions = expansions + 1
    if (cur.bits & goal_mask) == goal_vals {
      let names : Array[String] = []
      for ai in cur.plan {
        names.push(actions[ai].name)
      }
      return Some(names)
    }
    for ai in 0..<actions.length() {
      if (cur.bits & pre_m[ai]) == pre_v[ai] {
        let next_bits = (cur.bits & eff_m[ai].lnot()) | eff_v[ai]
        let ng = cur.g + actions[ai].cost
        let known = visited.get(next_bits)
        if known is None || ng < known.unwrap() {
          visited[next_bits] = ng
          let np = cur.plan.copy()
          np.push(ai)
          let h = ((next_bits ^ goal_vals) & goal_mask).popcnt().to_double()
          open.push({ bits: next_bits, g: ng, f: ng + h, plan: np, })
        }
      }
    }
  }
  None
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
/// Searches for the minimum-cost action sequence reaching `goal.desired`.
pub fn GoapPlanner::plan(
  self : GoapPlanner,
  start : WorldState,
  actions : Array[GoapAction],
  goal : GoapGoal,
) -> Array[String]? {
  if start.satisfies(goal.desired) {
    return Some([])
  }
  if collect_bit_keys(start, actions, goal) is Some(idx) {
    return plan_bitmask(start, actions, goal, idx, self.max_expansions)
  }
  let cmp = fn(a : SearchNode, b : SearchNode) -> Int32 { a.f.compare(b.f) }
  let open : @heap.DaryHeap[SearchNode] = @heap.DaryHeap::new_by(cmp~, arity=2) catch {
    _ => return None
  }
  open.push({
    state: start.clone(),
    g: 0.0,
    f: start.distance_to(goal.desired).to_double(),
    plan: [],
  })
  let visited : Map[String, Double] = Map([])
  visited[start.signature()] = 0.0
  let mut expansions = 0
  while !open.is_empty() && expansions < self.max_expansions {
    let cur = match open.pop() {
      Some(n) => n
      None => break
    }
    expansions = expansions + 1
    if cur.state.satisfies(goal.desired) {
      let names : Array[String] = []
      for i in cur.plan {
        names.push(actions[i].name)
      }
      return Some(names)
    }
    for ai in 0..<actions.length() {
      let act = actions[ai]
      if cur.state.satisfies(act.preconditions) {
        let next_state = cur.state.apply(act.effects)
        let sig = next_state.signature()
        let ng = cur.g + act.cost_in(cur.state)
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
/// Stateful `Brain` wrapper executing a GOAP plan with automatic replanning
/// and multi-goal priority selection.
pub struct GoapBrain {
  planner : GoapPlanner
  actions : Array[GoapAction]
  goals : Array[GoapGoal]
  sense_fn : (@spec.Blackboard) -> WorldState
  mut active_goal : Int32
  mut active_plan : Array[String]
  mut step_idx : Int32
  mut replans : Int32
}

///|
/// Creates a single-goal `GoapBrain`.
pub fn GoapBrain::new(
  planner : GoapPlanner,
  actions : Array[GoapAction],
  goal : GoapGoal,
  sense_fn : (@spec.Blackboard) -> WorldState,
) -> GoapBrain {
  GoapBrain::with_goals(planner, actions, [goal], sense_fn)
}

///|
/// Creates a multi-goal `GoapBrain` choosing the highest-priority unsatisfied
/// reachable goal.
pub fn GoapBrain::with_goals(
  planner : GoapPlanner,
  actions : Array[GoapAction],
  goals : Array[GoapGoal],
  sense_fn : (@spec.Blackboard) -> WorldState,
) -> GoapBrain {
  let ordered = goals.copy()
  ordered.sort_by(fn(a, b) { b.priority.compare(a.priority) })
  {
    planner,
    actions,
    goals: ordered,
    sense_fn,
    active_goal: -1,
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
  let mut target_idx : Int32 = -1
  for gi in 0..<self.goals.length() {
    if !world.satisfies(self.goals[gi].desired) {
      target_idx = gi
      break
    }
  }
  if target_idx < 0 {
    self.active_goal = -1
    self.active_plan = []
    self.step_idx = 0
    return @spec.Status::Success
  }
  let need_replan = target_idx != self.active_goal ||
    self.step_idx >= self.active_plan.length() ||
    (match self.find_action(self.active_plan[self.step_idx]) {
      Some(act) => !world.satisfies(act.preconditions)
      None => true
    })
  if need_replan {
    let mut planned = false
    for gi in target_idx..<self.goals.length() {
      if world.satisfies(self.goals[gi].desired) {
        continue
      }
      match self.planner.plan(world, self.actions, self.goals[gi]) {
        Some(p) => {
          self.active_goal = gi
          self.active_plan = p
          self.step_idx = 0
          self.replans = self.replans + 1
          planned = true
          break
        }
        None => ()
      }
    }
    if !planned {
      return @spec.Status::Failure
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
