// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// Infinite Axis Utility System with Dave Mark compensation factor, momentum
// inertia anti-thrashing, deterministic Top-K softmax sampling, and async slot.

///|
/// Response curve mapping a normalised consideration input to `[0.0, 1.0]`.
#derive(Eq, Debug)
pub(all) enum CurveKind {
  /// Identity curve `y = x`.
  Linear
  /// Ease-in curve `y = x²`.
  Quadratic
  /// Logistic S-curve centred at `0.5`; the payload is the steepness.
  Logistic(Double)
  /// Inverted curve `y = 1 - x`, useful for cost or fatigue inputs.
  Inverse
}

///|
/// Applies a response curve to `x` after clamping it to `[0.0, 1.0]`.
pub fn eval_curve(kind : CurveKind, x : Double) -> Double {
  let c = if x < 0.0 { 0.0 } else if x > 1.0 { 1.0 } else { x }
  match kind {
    Linear => c
    Quadratic => c * c
    Logistic(k) => 1.0 / (1.0 + @math.exp(-k * (c - 0.5)))
    Inverse => 1.0 - c
  }
}

///|
/// One weighted input to a utility action.
pub(all) struct Consideration {
  name : String
  weight : Double
  curve : CurveKind
  input_fn : (@spec.Blackboard) -> Double
}

///|
/// A candidate action scored by its list of considerations.
pub(all) struct UtilityAction {
  name : String
  considerations : Array[Consideration]
}

///|
/// Scores the action with a weighted power mean of its considerations.
pub fn UtilityAction::score(
  self : UtilityAction,
  bb : @spec.Blackboard,
) -> Double {
  if self.considerations.length() == 0 {
    return 0.0
  }
  let mut w_sum = 0.0
  let mut prod = 1.0
  for con in self.considerations {
    let v = eval_curve(con.curve, (con.input_fn)(bb))
    let w = if con.weight > 0.0 { con.weight } else { 1.0 }
    prod = prod * @math.pow(v, w)
    w_sum = w_sum + w
  }
  if w_sum > 0.0 {
    @math.pow(prod, 1.0 / w_sum)
  } else {
    0.0
  }
}

///|
/// Scores the action using Dave Mark's Infinite Axis modification factor to
/// prevent many high considerations from collapsing below fewer weak ones.
pub fn UtilityAction::score_compensated(
  self : UtilityAction,
  bb : @spec.Blackboard,
) -> Double {
  let n = self.considerations.length()
  if n == 0 {
    return 0.0
  }
  let mut prod = 1.0
  for con in self.considerations {
    let v = eval_curve(con.curve, (con.input_fn)(bb))
    prod = prod * v
    if prod == 0.0 {
      return 0.0
    }
  }
  let mod_factor = 1.0 - 1.0 / n.to_double()
  let make_up = (1.0 - prod) * mod_factor
  prod + make_up * prod
}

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
