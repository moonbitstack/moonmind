// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// Unified @moonknob configuration merging (Preset < Config < Flat) and bounded
// execution limits for preventing frame spikes and circular subtree overflows.

///|
/// Structured error classification for decision engine guards and limits.
#derive(Eq, Debug)
pub(all) suberror MindError {
  /// Operation refused due to invalid structure or cycle guard.
  Refused(String)
  /// Search or recursion budget exhausted.
  Exceeded(String)
}

///|
/// Bounded execution budgets across planners, trees, and telemetry.
#derive(Eq, Debug)
pub(all) struct MindLimits {
  max_expansions : Int32
  max_htn_depth : Int32
  max_bt_recursion : Int32
  max_ab_depth : Int32
  mcts_iterations : Int32
  trace_capacity : Int32
}

///|
/// Default safe execution limits.
pub fn MindLimits::preset() -> MindLimits {
  {
    max_expansions: 1024,
    max_htn_depth: 64,
    max_bt_recursion: 32,
    max_ab_depth: 8,
    mcts_iterations: 200,
    trace_capacity: 4096,
  }
}

///|
/// Implements `@moonknob.Mergeable` so limit structs merge cleanly by layer.
pub impl @moonknob.Mergeable for MindLimits with fn merge_into(
  self,
  extra,
  m,
  prefix,
) {
  {
    max_expansions: m.pick(
      @moonknob.Merge::scoped_name(prefix, "max_expansions"),
      self.max_expansions,
      Some(extra.max_expansions),
    ),
    max_htn_depth: m.pick(
      @moonknob.Merge::scoped_name(prefix, "max_htn_depth"),
      self.max_htn_depth,
      Some(extra.max_htn_depth),
    ),
    max_bt_recursion: m.pick(
      @moonknob.Merge::scoped_name(prefix, "max_bt_recursion"),
      self.max_bt_recursion,
      Some(extra.max_bt_recursion),
    ),
    max_ab_depth: m.pick(
      @moonknob.Merge::scoped_name(prefix, "max_ab_depth"),
      self.max_ab_depth,
      Some(extra.max_ab_depth),
    ),
    mcts_iterations: m.pick(
      @moonknob.Merge::scoped_name(prefix, "mcts_iterations"),
      self.mcts_iterations,
      Some(extra.mcts_iterations),
    ),
    trace_capacity: m.pick(
      @moonknob.Merge::scoped_name(prefix, "trace_capacity"),
      self.trace_capacity,
      Some(extra.trace_capacity),
    ),
  }
}

///|
/// Top-level decision engine configuration resolved via `@moonknob`.
#derive(Eq, Debug)
pub(all) struct MindConfig {
  limits : MindLimits
  c_uct : Double
  inertia : Double
  temperature : Double
}

///|
/// Default configuration preset.
pub fn MindConfig::preset() -> MindConfig {
  {
    limits: MindLimits::preset(),
    c_uct: 1.4142135623730951,
    inertia: 0.05,
    temperature: 0.25,
  }
}

///|
/// Merges `Preset < config < flat` overrides through `@moonknob.Merge`.
pub fn MindConfig::resolve(
  config? : MindConfig,
  max_expansions? : Int32,
  max_htn_depth? : Int32,
  max_bt_recursion? : Int32,
  max_ab_depth? : Int32,
  mcts_iterations? : Int32,
  trace_capacity? : Int32,
  c_uct? : Double,
  inertia? : Double,
  temperature? : Double,
) -> MindConfig {
  let m = @moonknob.Merge::new(@moonknob.Wins::Extra)
  let preset = MindConfig::preset()
  let merged = match config {
    Some(cfg) => m.combine(preset, cfg, prefix="mind")
    None => preset
  }
  let lim = merged.limits
  {
    limits: {
      max_expansions: m.pick(
        "mind.max_expansions",
        lim.max_expansions,
        max_expansions,
      ),
      max_htn_depth: m.pick(
        "mind.max_htn_depth",
        lim.max_htn_depth,
        max_htn_depth,
      ),
      max_bt_recursion: m.pick(
        "mind.max_bt_recursion",
        lim.max_bt_recursion,
        max_bt_recursion,
      ),
      max_ab_depth: m.pick("mind.max_ab_depth", lim.max_ab_depth, max_ab_depth),
      mcts_iterations: m.pick(
        "mind.mcts_iterations",
        lim.mcts_iterations,
        mcts_iterations,
      ),
      trace_capacity: m.pick(
        "mind.trace_capacity",
        lim.trace_capacity,
        trace_capacity,
      ),
    },
    c_uct: m.pick("mind.c_uct", merged.c_uct, c_uct),
    inertia: m.pick("mind.inertia", merged.inertia, inertia),
    temperature: m.pick("mind.temperature", merged.temperature, temperature),
  }
}

///|
/// Implements `@moonknob.Mergeable` for `MindConfig`.
pub impl @moonknob.Mergeable for MindConfig with fn merge_into(
  self,
  extra,
  m,
  prefix,
) {
  {
    limits: m.combine(self.limits, extra.limits, prefix~),
    c_uct: m.pick(
      @moonknob.Merge::scoped_name(prefix, "c_uct"),
      self.c_uct,
      Some(extra.c_uct),
    ),
    inertia: m.pick(
      @moonknob.Merge::scoped_name(prefix, "inertia"),
      self.inertia,
      Some(extra.inertia),
    ),
    temperature: m.pick(
      @moonknob.Merge::scoped_name(prefix, "temperature"),
      self.temperature,
      Some(extra.temperature),
    ),
  }
}

///|
/// Verifies that `depth` has not reached `limit`, raising `MindError::Refused`.
pub fn check_recursion_limit(
  depth : Int32,
  limit : Int32,
) -> Unit raise MindError {
  if depth > limit {
    raise MindError::Refused("recursion depth exceeded limit")
  }
}

///|
/// Verifies that `used` expansions stay within `limit`, raising `Exceeded`.
pub fn check_budget(used : Int32, limit : Int32) -> Unit raise MindError {
  if used >= limit {
    raise MindError::Exceeded("search expansion budget exhausted")
  }
}
