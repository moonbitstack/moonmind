///|
/// Behavior tree node Arena index stays within [0, node_count - 1].
pub fn law_bt_node_index_valid(
  idx : Int32,
  n : Int32,
) -> Bool where {
  proof_require: n >= 1 && idx >= 0 && idx < n,
  proof_ensure: res => res,
} {
  idx >= 0 && idx < n
}

///|
/// Parallel node success threshold lies within [1, child_count].
pub fn law_parallel_threshold(
  k : Int32,
  children : Int32,
) -> Bool where {
  proof_require: children >= 1 && k >= 1 && k <= children,
  proof_ensure: res => res,
} {
  k >= 1 && k <= children
}

///|
/// Utility score clamped to [0, 1000] millis stays bounded.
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
/// HFSM active state id stays within [0, state_count - 1].
pub fn law_hfsm_state_valid(
  state : Int32,
  n_states : Int32,
) -> Bool where {
  proof_require: n_states >= 1 && state >= 0 && state < n_states,
  proof_ensure: res => res,
} {
  state >= 0 && state < n_states
}

///|
/// Tick delta time in microseconds is non-negative.
pub fn law_tick_dt_nonneg(
  dt_us : Int32,
) -> Bool where {
  proof_require: dt_us >= 0,
  proof_ensure: res => res,
} {
  dt_us >= 0
}
