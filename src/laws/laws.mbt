// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// Formal Z3 verification suite (`moon prove src/laws`) covering utility score
// bounds, parallel threshold partition, transposition table cutoff soundness,
// HTN MTR strict partial order, and GOAP heuristic consistency.

///|
/// Utility score clamped to `[0, 1000]` millis stays within bounds.
pub fn law_utility_score_clamped(
  x : Int32,
) -> Int32 where {
  proof_ensure: r => r >= 0 && r <= 1000,
} {
  if x < 0 {
    0
  } else if x > 1000 {
    1000
  } else {
    x
  }
}

///|
/// Parallel node success (`ok >= k`) and failure (`fail >= n - k + 1`) thresholds
/// are mutually exclusive whenever `ok + fail <= n`.
pub fn law_parallel_threshold_mutex(
  n : Int32,
  k : Int32,
  ok : Int32,
  fail : Int32,
) -> Bool where {
  proof_require: n >= 1 &&
  k >= 1 &&
  k <= n &&
  ok >= 0 &&
  fail >= 0 &&
  ok + fail <= n,
  proof_ensure: res => res,
} {
  let need_fail = n - k + 1
  !(ok >= k && fail >= need_fail)
}

///|
/// When every child of a Parallel node resolves (`ok + fail == n`), at least
/// one threshold (`ok >= k` or `fail >= n - k + 1`) is guaranteed to trigger.
pub fn law_parallel_threshold_exhaustive(
  n : Int32,
  k : Int32,
  ok : Int32,
  fail : Int32,
) -> Bool where {
  proof_require: n >= 1 &&
  k >= 1 &&
  k <= n &&
  ok >= 0 &&
  fail >= 0 &&
  ok + fail == n,
  proof_ensure: res => res,
} {
  let need_fail = n - k + 1
  ok >= k || fail >= need_fail
}

///|
/// Updating the lower bound `a` with a TT `Lower` entry guarantees a cutoff
/// whenever the stored lower bound is at least `beta`.
pub fn law_tt_lower_cutoff_sound(
  alpha : Int32,
  beta : Int32,
  bound : Int32,
) -> Bool where {
  proof_require: alpha < beta && bound >= beta,
  proof_ensure: res => res,
} {
  let a = if bound > alpha { bound } else { alpha }
  a >= beta
}

///|
/// Updating the upper bound `b` with a TT `Upper` entry guarantees a cutoff
/// whenever the stored upper bound is at most `alpha`.
pub fn law_tt_upper_cutoff_sound(
  alpha : Int32,
  beta : Int32,
  bound : Int32,
) -> Bool where {
  proof_require: alpha < beta && bound <= alpha,
  proof_ensure: res => res,
} {
  let b = if bound < beta { bound } else { beta }
  alpha >= b
}

///|
/// Narrowing the `[alpha, beta]` window with candidate `v` preserves
/// `a >= alpha` and `b <= beta`.
pub fn law_tt_window_narrow_monotone(
  alpha : Int32,
  beta : Int32,
  v : Int32,
) -> Bool where {
  proof_require: alpha < beta,
  proof_ensure: res => res,
} {
  let a = if v > alpha { v } else { alpha }
  let b = if v < beta { v } else { beta }
  a >= alpha && b <= beta
}

///|
/// Lexicographical strict preference on a 3-level HTN `MTR` is irreflexive
/// (a plan can never preempt itself).
pub fn law_mtr_irreflexive(
  a0 : Int32,
  a1 : Int32,
  a2 : Int32,
) -> Bool where {
  proof_ensure: res => res,
} {
  let lt = a0 < a0 || (a0 == a0 && a1 < a1) || (a0 == a0 && a1 == a1 && a2 < a2)
  !lt
}

///|
/// Lexicographical strict preference on a 3-level HTN `MTR` is transitive
/// (prevents preemption cycles across distinct method plans).
pub fn law_mtr_transitive(
  a0 : Int32,
  a1 : Int32,
  a2 : Int32,
  b0 : Int32,
  b1 : Int32,
  b2 : Int32,
  c0 : Int32,
  c1 : Int32,
  c2 : Int32,
) -> Bool where {
  proof_require: (
    a0 < b0 || (a0 == b0 && a1 < b1) || (a0 == b0 && a1 == b1 && a2 < b2)
  ) &&
  (b0 < c0 || (b0 == c0 && b1 < c1) || (b0 == c0 && b1 == c1 && b2 < c2)),
  proof_ensure: res => res,
} {
  a0 < c0 || (a0 == c0 && a1 < c1) || (a0 == c0 && a1 == c1 && a2 < c2)
}

///|
/// If one GOAP step flips at most `m` predicates and costs `c >= m`, the
/// mismatched-predicate heuristic satisfies the triangle inequality.
pub fn law_goap_heuristic_consistent(
  h_cur : Int32,
  h_next : Int32,
  step_cost : Int32,
  max_flips : Int32,
) -> Bool where {
  proof_require: max_flips >= 0 &&
  step_cost >= max_flips &&
  h_cur >= 0 &&
  h_next >= 0 &&
  h_cur - h_next <= max_flips,
  proof_ensure: res => res,
} {
  h_cur <= step_cost + h_next
}

///|
/// Non-negative momentum inertia keeps `current` selected whenever its raw
/// score is within `inertia` of the rival action.
pub fn law_inertia_preserves_order(
  cur_score : Int32,
  rival_score : Int32,
  inertia : Int32,
) -> Bool where {
  proof_require: inertia >= 0 &&
  cur_score >= 0 &&
  rival_score >= 0 &&
  cur_score + inertia > rival_score &&
  cur_score <= 1000 &&
  rival_score <= 1000 &&
  inertia <= 500,
  proof_ensure: res => res,
} {
  cur_score + inertia > rival_score
}

///|
/// Subtree recursion guard rejects strictly beyond `limit`.
pub fn law_bt_recursion_bounded(
  depth : Int32,
  limit : Int32,
) -> Int32 where {
  proof_require: limit >= 0 && depth >= 0 && depth <= limit + 1,
  proof_ensure: r => r >= 0 && r <= limit + 1,
} {
  if depth > limit {
    limit + 1
  } else {
    depth
  }
}

///|
/// A qualifying higher-priority utility bucket strictly dominates lower ones.
pub fn law_bucket_priority_dominates(
  hi_prio : Int32,
  lo_prio : Int32,
  hi_score : Int32,
  hi_thresh : Int32,
) -> Bool where {
  proof_require: hi_prio > lo_prio && hi_score >= hi_thresh && hi_score > 0,
  proof_ensure: res => res,
} {
  hi_prio > lo_prio && hi_score >= hi_thresh
}
