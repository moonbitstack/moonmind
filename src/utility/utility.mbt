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
///
/// `input_fn` reads a raw value from the blackboard; the response curve is
/// applied first and the weight becomes the exponent in the weighted power
/// mean computed by `UtilityAction::score`.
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
///
/// Each consideration contributes `v(x)^w` and the product is raised to
/// `1 / sum(w)`. Non-positive weights fall back to `1.0`. An action without
/// considerations scores `0.0`.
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
/// Returns `(action_name, score)` for the highest-scoring action, or `None`
/// when the selector has no actions.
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
