// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// Adversarial and single-agent game tree search: open `GameState` contract,
// iterative-deepening Alpha-Beta pruning with transposition table, and UCT MCTS
// with explicit deterministic RNG injection.

///|
/// Open contract for deterministic turn-based game or planning states.
pub(open) trait GameState {
  /// Returns legal action identifiers from this state.
  fn legal_moves(Self) -> Array[Int32]
  /// Applies `mv` and returns the successor state.
  fn apply_move(Self, Int32) -> Self
  /// Returns `true` when the game has ended.
  fn is_terminal(Self) -> Bool
  /// Evaluates the state from the perspective of player `0` (`> 0` favours player 0).
  fn evaluate(Self) -> Double
  /// Returns the active player index (`0` maximizing, `1` minimizing).
  fn turn(Self) -> Int32
  /// Returns a compact cache key identifying this state.
  fn state_key(Self) -> UInt64
}

///|
priv struct TtEntry {
  depth : Int32
  score : Double
}

///|
/// Searches the game tree using iterative-deepening Alpha-Beta pruning with a
/// transposition table, returning `(best_move, best_score)`.
pub fn[S : GameState] alpha_beta(
  root : S,
  max_depth~ : Int32 = 6,
) -> (Int32?, Double) {
  let tt : Map[UInt64, TtEntry] = Map([])
  fn search(s : S, depth : Int32, alpha : Double, beta : Double) -> Double {
    if depth <= 0 || s.is_terminal() {
      return s.evaluate()
    }
    let key = s.state_key()
    match tt.get(key) {
      Some(hit) => if hit.depth >= depth { return hit.score }
      None => ()
    }
    let moves = s.legal_moves()
    if moves.is_empty() {
      return s.evaluate()
    }
    let mut a = alpha
    let mut b = beta
    let is_max = s.turn() == 0
    let mut best = if is_max { -1.0e30 } else { 1.0e30 }
    for mv in moves {
      let child = s.apply_move(mv)
      let val = search(child, depth - 1, a, b)
      if is_max {
        if val > best {
          best = val
        }
        if best > a {
          a = best
        }
      } else {
        if val < best {
          best = val
        }
        if best < b {
          b = best
        }
      }
      if a >= b {
        break
      }
    }
    tt[key] = { depth, score: best, }
    best
  }

  let moves = root.legal_moves()
  if moves.is_empty() || root.is_terminal() {
    return (None, root.evaluate())
  }
  let is_max = root.turn() == 0
  let mut best_mv = moves[0]
  let mut best_val = root.evaluate()
  for d in 1..<=max_depth {
    let mut cur_mv = moves[0]
    let mut cur_val = if is_max { -1.0e30 } else { 1.0e30 }
    for mv in moves {
      let child = root.apply_move(mv)
      let v = search(child, d - 1, -1.0e30, 1.0e30)
      if (is_max && v > cur_val) || (!is_max && v < cur_val) {
        cur_val = v
        cur_mv = mv
      }
    }
    best_mv = cur_mv
    best_val = cur_val
  }
  (Some(best_mv), best_val)
}

///|
priv struct MctsNode[S] {
  state : S
  parent : Int32
  mv : Int32
  untried : Array[Int32]
  children : Array[Int32]
  mut visits : Int32
  mut value_sum : Double
}

///|
/// UCT Monte Carlo Tree Search planner with configurable exploration constant.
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
      untried: root_moves,
      children: [],
      visits: 0,
      value_sum: 0.0,
    },
  ]
  for _it in 0..<self.iterations {
    // 1. Selection
    let mut idx = 0
    while nodes[idx].untried.is_empty() && !nodes[idx].children.is_empty() {
      let parent_visits = nodes[idx].visits.to_double()
      let log_n = @math.ln(
        if parent_visits < 1.0 {
          1.0
        } else {
          parent_visits
        },
      )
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
    // 2. Expansion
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
    // 3. Rollout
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
    // 4. Backpropagation
    let mut cur = idx
    while cur >= 0 {
      nodes[cur].visits = nodes[cur].visits + 1
      nodes[cur].value_sum = nodes[cur].value_sum + reward
      cur = nodes[cur].parent
    }
  }
  // Return child with highest visit count.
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
