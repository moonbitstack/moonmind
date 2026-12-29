// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// Monte Carlo Tree Search: classic UCT with deterministic rollouts and
// AlphaZero-style PUCT accepting an external `StateEvaluator[S]` policy/value
// hook (e.g. from moondl/mooninfer or a domain heuristic).

///|
/// Policy/value evaluation hook injecting action priors and leaf evaluations
/// into PUCT MCTS without coupling `moonmind` to tensor runtimes.
pub(all) struct StateEvaluator[S] {
  /// Returns leaf value from player `0`'s perspective (`> 0` favours player 0).
  evaluate : (S) -> Double
  /// Returns prior probabilities aligned with `moves` (need not sum to 1).
  priors : (S, Array[Int32]) -> Array[Double]
}

///|
priv struct MctsNode[S] {
  state : S
  parent : Int32
  mv : Int32
  prior : Double
  untried : Array[Int32]
  children : Array[Int32]
  mut visits : Int32
  mut value_sum : Double
}

///|
/// UCT / PUCT Monte Carlo Tree Search planner.
pub struct Mcts {
  c_uct : Double
  iterations : Int32
  rollout_limit : Int32
}

///|
/// Creates an `Mcts` planner.
pub fn Mcts::new(
  c_uct~ : Double = 1.4142135623730951,
  iterations~ : Int32 = 200,
  rollout_limit~ : Int32 = 32,
) -> Mcts {
  { c_uct, iterations, rollout_limit, }
}

///|
/// Runs UCT MCTS from `root` using explicit RNG `rng` for deterministic
/// rollouts and returns the most-visited root move (or `None` at terminal).
pub fn[S : GameState, R : @contract.Rng] Mcts::search(
  self : Mcts,
  root : S,
  rng : R,
) -> Int32? {
  let root_moves = root.legal_moves()
  if root.is_terminal() || root_moves.is_empty() {
    return None
  }
  let nodes : Array[MctsNode[S]] = [
    {
      state: root,
      parent: -1,
      mv: -1,
      prior: 1.0,
      untried: root_moves,
      children: [],
      visits: 0,
      value_sum: 0.0,
    },
  ]
  for _it in 0..<self.iterations {
    let mut idx = 0
    while nodes[idx].untried.is_empty() && !nodes[idx].children.is_empty() {
      let pv = nodes[idx].visits.to_double()
      let log_n = @math.ln(if pv < 1.0 { 1.0 } else { pv })
      let is_max = nodes[idx].state.turn() == 0
      let mut best_child = nodes[idx].children[0]
      let mut best_score = -1.0e30
      for ci in nodes[idx].children {
        let ch = nodes[ci]
        let v = ch.visits.to_double()
        let exploit = if v > 0.0 {
          let mean = ch.value_sum / v
          if is_max {
            mean
          } else {
            -mean
          }
        } else {
          0.0
        }
        let explore = if v > 0.0 {
          self.c_uct * (log_n / v).sqrt()
        } else {
          1.0e12
        }
        let s = exploit + explore
        if s > best_score {
          best_score = s
          best_child = ci
        }
      }
      idx = best_child
    }
    if !nodes[idx].untried.is_empty() && !nodes[idx].state.is_terminal() {
      let pick_i = (@moonrand.random(rng) *
      nodes[idx].untried.length().to_double()).to_int()
      let safe_i = if pick_i >= nodes[idx].untried.length() {
        nodes[idx].untried.length() - 1
      } else {
        pick_i
      }
      let mv = nodes[idx].untried.remove(safe_i)
      let child_state = nodes[idx].state.apply_move(mv)
      let child_idx = nodes.length()
      nodes.push({
        state: child_state,
        parent: idx,
        mv,
        prior: 1.0,
        untried: if child_state.is_terminal() {
          []
        } else {
          child_state.legal_moves()
        },
        children: [],
        visits: 0,
        value_sum: 0.0,
      })
      nodes[idx].children.push(child_idx)
      idx = child_idx
    }
    let mut sim = nodes[idx].state
    let mut steps = 0
    while !sim.is_terminal() && steps < self.rollout_limit {
      let ms = sim.legal_moves()
      if ms.is_empty() {
        break
      }
      let r = (@moonrand.random(rng) * ms.length().to_double()).to_int()
      let si = if r >= ms.length() { ms.length() - 1 } else { r }
      sim = sim.apply_move(ms[si])
      steps = steps + 1
    }
    let reward = sim.evaluate()
    let mut cur = idx
    while cur >= 0 {
      nodes[cur].visits = nodes[cur].visits + 1
      nodes[cur].value_sum = nodes[cur].value_sum + reward
      cur = nodes[cur].parent
    }
  }
  let mut best_mv = nodes[0].children[0]
  let mut best_v = nodes[best_mv].visits
  for ci in nodes[0].children {
    if nodes[ci].visits > best_v {
      best_v = nodes[ci].visits
      best_mv = ci
    }
  }
  Some(nodes[best_mv].mv)
}

///|
/// Runs AlphaZero-style PUCT MCTS using an external `StateEvaluator[S]` for
/// action priors and leaf evaluations (no random rollouts).
pub fn[S : GameState] Mcts::search_puct(
  self : Mcts,
  root : S,
  evaluator : StateEvaluator[S],
  c_puct~ : Double = 1.4,
) -> Int32? {
  let root_moves = root.legal_moves()
  if root.is_terminal() || root_moves.is_empty() {
    return None
  }
  let nodes : Array[MctsNode[S]] = [
    {
      state: root,
      parent: -1,
      mv: -1,
      prior: 1.0,
      untried: root_moves,
      children: [],
      visits: 0,
      value_sum: 0.0,
    },
  ]
  for _it in 0..<self.iterations {
    let mut idx = 0
    while !nodes[idx].children.is_empty() {
      let sqrt_n = (nodes[idx].visits.to_double() + 1.0).sqrt()
      let is_max = nodes[idx].state.turn() == 0
      let mut best_child = nodes[idx].children[0]
      let mut best_score = -1.0e30
      for ci in nodes[idx].children {
        let ch = nodes[ci]
        let v = ch.visits.to_double()
        let q = if v > 0.0 {
          let mean = ch.value_sum / v
          if is_max {
            mean
          } else {
            -mean
          }
        } else {
          0.0
        }
        let u = c_puct * ch.prior * sqrt_n / (1.0 + v)
        if q + u > best_score {
          best_score = q + u
          best_child = ci
        }
      }
      idx = best_child
    }
    let leaf_val = if nodes[idx].state.is_terminal() {
      nodes[idx].state.evaluate()
    } else {
      let ms = nodes[idx].state.legal_moves()
      if ms.is_empty() {
        nodes[idx].state.evaluate()
      } else {
        let raw_p = (evaluator.priors)(nodes[idx].state, ms)
        let mut psum = 0.0
        for p in raw_p {
          psum = psum + (if p > 0.0 { p } else { 0.0 })
        }
        for mi in 0..<ms.length() {
          let mv = ms[mi]
          let p = if psum > 0.0 && mi < raw_p.length() && raw_p[mi] > 0.0 {
            raw_p[mi] / psum
          } else {
            1.0 / ms.length().to_double()
          }
          let child_state = nodes[idx].state.apply_move(mv)
          let child_idx = nodes.length()
          nodes.push({
            state: child_state,
            parent: idx,
            mv,
            prior: p,
            untried: [],
            children: [],
            visits: 0,
            value_sum: 0.0,
          })
          nodes[idx].children.push(child_idx)
        }
        (evaluator.evaluate)(nodes[idx].state)
      }
    }
    let mut cur = idx
    while cur >= 0 {
      nodes[cur].visits = nodes[cur].visits + 1
      nodes[cur].value_sum = nodes[cur].value_sum + leaf_val
      cur = nodes[cur].parent
    }
  }
  let mut best_mv = nodes[0].children[0]
  let mut best_v = nodes[best_mv].visits
  for ci in nodes[0].children {
    if nodes[ci].visits > best_v {
      best_v = nodes[ci].visits
      best_mv = ci
    }
  }
  Some(nodes[best_mv].mv)
}
