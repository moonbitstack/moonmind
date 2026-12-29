// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// Infinite Axis Utility System response curves (Dave Mark) with zero-veto
// early-exit compensation scoring.

///|
/// Response curve mapping a normalised consideration input to `[0.0, 1.0]`.
#derive(Eq, Debug)
pub(all) enum CurveKind {
  /// Identity curve `y = x`.
  Linear
  /// Ease-in curve `y = x^2`.
  Quadratic
  /// Four-parameter polynomial `y = m * (x - c)^k + b`, clamped to `[0, 1]`.
  Polynomial(Double, Double, Double, Double)
  /// Logistic S-curve centred at `0.5`; payload is steepness.
  Logistic(Double)
  /// Logit inverse-sigmoid curve centred at `0.5`; payload is steepness.
  Logit(Double)
  /// Raised sine S-curve; payload is frequency multiplier.
  Sine(Double)
  /// Hard threshold step (`1.0` when `x >= threshold`, else `0.0`).
  Step(Double)
  /// Piecewise linear interpolation over `(x, y)` knots sorted by `x`.
  Piecewise(Array[(Double, Double)])
  /// Inverted curve `y = 1 - x`, useful for cost or fatigue inputs.
  Inverse
}

///|
fn clamp01(v : Double) -> Double {
  if v < 0.0 {
    0.0
  } else if v > 1.0 {
    1.0
  } else {
    v
  }
}

///|
/// Applies a response curve to `x` after clamping it to `[0.0, 1.0]`.
pub fn eval_curve(kind : CurveKind, x : Double) -> Double {
  let c = clamp01(x)
  match kind {
    Linear => c
    Quadratic => c * c
    Polynomial(m, k, b, off) => {
      let d = c - off
      let base = if d < 0.0 { 0.0 } else { d }
      clamp01(m * @math.pow(base, k) + b)
    }
    Logistic(k) => clamp01(1.0 / (1.0 + @math.exp(-k * (c - 0.5))))
    Logit(k) => {
      let eps = 1.0e-6
      let p = if c < eps { eps } else if c > 1.0 - eps { 1.0 - eps } else { c }
      let scale = if k > 0.0 { k } else { 1.0 }
      clamp01(0.5 + @math.ln(p / (1.0 - p)) / (2.0 * scale))
    }
    Sine(freq) => {
      let pi = 3.141592653589793
      clamp01(0.5 - 0.5 * @math.cos(pi * c * freq))
    }
    Step(threshold) => if c >= threshold { 1.0 } else { 0.0 }
    Piecewise(knots) => {
      if knots.is_empty() {
        return c
      }
      if c <= knots[0].0 {
        return clamp01(knots[0].1)
      }
      for i in 1..<knots.length() {
        let (x0, y0) = knots[i - 1]
        let (x1, y1) = knots[i]
        if c <= x1 {
          let span = x1 - x0
          if span <= 0.0 {
            return clamp01(y1)
          }
          let t = (c - x0) / span
          return clamp01(y0 + (y1 - y0) * t)
        }
      }
      clamp01(knots[knots.length() - 1].1)
    }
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
/// Returns `0.0` immediately when any consideration evaluates to `0.0`.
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
    if v <= 0.0 {
      return 0.0
    }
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
/// Short-circuits immediately on the first zero consideration (veto).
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
    if v <= 0.0 {
      return 0.0
    }
    prod = prod * v
  }
  let mod_factor = 1.0 - 1.0 / n.to_double()
  let make_up = (1.0 - prod) * mod_factor
  clamp01(prod + make_up * prod)
}
