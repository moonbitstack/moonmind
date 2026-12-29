// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// Dual-utility priority buckets, momentum inertia selection, deterministic
// Top-K softmax sampling, executable `UtilityBrain`, and async polling slot.

///|
/// Picks the highest-scoring action from a list of candidates.
pub struct UtilitySelector {
  actions : Array[UtilityAction]
}

///|
/// Creates a selector over `actions`; the first action wins ties.
pub fn UtilitySelector::new(actions : Array[UtilityAction]) -> UtilitySelector {
  { actions, }
}

///|
/// Returns `(action_name, score)` for the highest-scoring action.
pub fn UtilitySelector::select(
  self : UtilitySelector,
  bb : @spec.Blackboard,
) -> (String, Double)? {
  let mut best : (String, Double)? = None
  for act in self.actions {
    let s = act.score(bb)
    match best {
      Some((_, bs)) => if s > bs { best = Some((act.name, s)) }
      None => best = Some((act.name, s))
    }
  }
  best
}

///|
/// Picks the highest compensated-score action while adding `inertia` momentum
/// bonus to `current_action` to avoid rapid oscillating switches.
pub fn UtilitySelector::select_with_inertia(
  self : UtilitySelector,
  bb : @spec.Blackboard,
  current_action : String,
  inertia~ : Double = 0.05,
) -> (String, Double)? {
  let mut best : (String, Double)? = None
  for act in self.actions {
    let base = act.score_compensated(bb)
    let s = if act.name == current_action { base + inertia } else { base }
    match best {
      Some((_, bs)) => if s > bs { best = Some((act.name, s)) }
      None => best = Some((act.name, s))
    }
  }
  best
}

///|
/// Samples one action from the top `k` compensated scores using softmax with
/// `temperature` and explicit deterministic `rng`.
pub fn[R : @contract.Rng] UtilitySelector::sample_topk(
  self : UtilitySelector,
  bb : @spec.Blackboard,
  rng : R,
  k~ : Int32 = 3,
  temperature~ : Double = 0.25,
) -> (String, Double)? {
  if self.actions.is_empty() {
    return None
  }
  let scored : Array[(String, Double)] = []
  for act in self.actions {
    scored.push((act.name, act.score_compensated(bb)))
  }
  scored.sort_by(fn(a, b) { b.1.compare(a.1) })
  let limit = if k > 0 && k < scored.length() { k } else { scored.length() }
  if temperature <= 0.0 || limit == 1 {
    return Some(scored[0])
  }
  let max_s = scored[0].1
  let weights : Array[Double] = []
  let mut sum = 0.0
  for i in 0..<limit {
    let w = @math.exp((scored[i].1 - max_s) / temperature)
    weights.push(w)
    sum = sum + w
  }
  let r = @moonrand.random(rng) * sum
  let mut cum = 0.0
  for i in 0..<limit {
    cum = cum + weights[i]
    if r <= cum {
      return Some(scored[i])
    }
  }
  Some(scored[limit - 1])
}

///|
/// Priority tier grouping utility actions of comparable urgency.
/// Higher `priority` buckets block lower buckets when their best score meets
/// `threshold`.
pub(all) struct UtilityBucket {
  name : String
  priority : Int32
  threshold : Double
  actions : Array[UtilityAction]
}

///|
/// Selects the winning `(bucket_name, action_name, score)` across ordered
/// priority buckets using compensated scores and momentum inertia.
pub fn select_bucketed(
  buckets : Array[UtilityBucket],
  bb : @spec.Blackboard,
  current_action~ : String = "",
  inertia~ : Double = 0.05,
) -> (String, String, Double)? {
  let ordered = buckets.copy()
  ordered.sort_by(fn(a, b) { b.priority.compare(a.priority) })
  for bucket in ordered {
    let sel = UtilitySelector::new(bucket.actions)
    match sel.select_with_inertia(bb, current_action, inertia~) {
      Some((act_name, s)) =>
        if s >= bucket.threshold && s > 0.0 {
          return Some((bucket.name, act_name, s))
        }
      None => ()
    }
  }
  None
}

///|
/// Executable `Brain` wrapping priority utility buckets with bound sub-brains.
pub struct UtilityBrain {
  buckets : Array[UtilityBucket]
  executors : Map[String, &@spec.Brain]
  inertia : Double
  mut active_action : String
  mut active_bucket : String
}

///|
/// Creates a `UtilityBrain` over `buckets`.
pub fn UtilityBrain::new(
  buckets : Array[UtilityBucket],
  inertia~ : Double = 0.05,
) -> UtilityBrain {
  {
    buckets,
    executors: Map([]),
    inertia,
    active_action: "",
    active_bucket: "",
  }
}

///|
/// Binds an action name to any `@spec.Brain` executor.
pub fn UtilityBrain::bind(
  self : UtilityBrain,
  action_name : String,
  brain : &@spec.Brain,
) -> Unit {
  self.executors[action_name] = brain
}

///|
/// Returns the currently selected action name.
pub fn UtilityBrain::current_action(self : UtilityBrain) -> String {
  self.active_action
}

///|
/// Returns the currently selected bucket name.
pub fn UtilityBrain::current_bucket(self : UtilityBrain) -> String {
  self.active_bucket
}

///|
/// Implements the shared `Brain` contract by scoring buckets and ticking the
/// winning action's bound brain.
pub impl @spec.Brain for UtilityBrain with fn tick(self, dt, bb) {
  match
    select_bucketed(
      self.buckets,
      bb,
      current_action=self.active_action,
      inertia=self.inertia,
    ) {
    Some((bname, aname, _)) => {
      self.active_bucket = bname
      self.active_action = aname
      match self.executors.get(aname) {
        Some(brain) => brain.tick(dt, bb)
        None => @spec.Status::Success
      }
    }
    None => {
      self.active_bucket = ""
      self.active_action = ""
      @spec.Status::Failure
    }
  }
}

///|
/// One-frame polling slot for decisions computed outside the tick loop, such
/// as a slow language-model or planning call.
pub struct AsyncDecisionSlot {
  mut pending : Bool
  mut prompt : String
  mut result : String?
}

///|
/// Creates an idle slot with no pending request.
pub fn AsyncDecisionSlot::new() -> AsyncDecisionSlot {
  { pending: false, prompt: "", result: None, }
}

///|
/// Marks the slot busy with a new `prompt`, clearing any earlier result.
pub fn AsyncDecisionSlot::request(
  self : AsyncDecisionSlot,
  prompt : String,
) -> Unit {
  self.pending = true
  self.prompt = prompt
  self.result = None
}

///|
/// Stores the answer to the pending request and marks the slot idle.
pub fn AsyncDecisionSlot::resolve(
  self : AsyncDecisionSlot,
  decision : String,
) -> Unit {
  self.pending = false
  self.result = Some(decision)
}

///|
/// Consumes and clears the resolved decision when ready.
pub fn AsyncDecisionSlot::take_result(self : AsyncDecisionSlot) -> String? {
  let out = self.result
  self.result = None
  out
}

///|
/// Polls the slot without blocking: `Running` while a request is pending,
/// `Success` when a result is ready, `Failure` when it is idle with no result.
pub fn AsyncDecisionSlot::poll(self : AsyncDecisionSlot) -> @spec.Status {
  if self.pending {
    @spec.Status::Running
  } else if self.result is Some(_) {
    @spec.Status::Success
  } else {
    @spec.Status::Failure
  }
}
