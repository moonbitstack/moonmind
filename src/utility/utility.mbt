///|
#derive(Eq, Debug)
pub(all) enum CurveKind {
  Linear
  Quadratic
  Logistic(Double)
  Inverse
}

///|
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
pub(all) struct Consideration {
  name : String
  weight : Double
  curve : CurveKind
  input_fn : (@spec.Blackboard) -> Double
}

///|
pub(all) struct UtilityAction {
  name : String
  considerations : Array[Consideration]
}

///|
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
pub struct UtilitySelector {
  actions : Array[UtilityAction]
}

///|
pub fn UtilitySelector::new(actions : Array[UtilityAction]) -> UtilitySelector {
  { actions, }
}

///|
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
pub struct AsyncDecisionSlot {
  mut pending : Bool
  mut prompt : String
  mut result : String?
}

///|
pub fn AsyncDecisionSlot::new() -> AsyncDecisionSlot {
  { pending: false, prompt: "", result: None, }
}

///|
pub fn AsyncDecisionSlot::request(
  self : AsyncDecisionSlot,
  prompt : String,
) -> Unit {
  self.pending = true
  self.prompt = prompt
  self.result = None
}

///|
pub fn AsyncDecisionSlot::resolve(
  self : AsyncDecisionSlot,
  decision : String,
) -> Unit {
  self.pending = false
  self.result = Some(decision)
}

///|
pub fn AsyncDecisionSlot::poll(self : AsyncDecisionSlot) -> @spec.Status {
  if self.pending {
    @spec.Status::Running
  } else if self.result is Some(_) {
    @spec.Status::Success
  } else {
    @spec.Status::Failure
  }
}
