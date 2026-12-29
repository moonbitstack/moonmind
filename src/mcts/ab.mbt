// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// Adversarial game tree search: open `GameState` contract, exact 3-state bound
// transposition table (`Exact`/`Lower`/`Upper`), iterative-deepening Alpha-Beta,
// and Principal Variation Search (PVS) with killer move ordering.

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
/// Transposition table bound classification preventing cutoff score corruption.
#derive(Eq, Debug)
pub(all) enum BoundKind {
  /// Exact minimax value within `[alpha, beta]`.
  Exact
  /// Lower bound (`>= beta` cutoff).
  Lower
  /// Upper bound (`<= alpha` cutoff).
  Upper
}

///|
priv struct TtEntry {
  depth : Int32
  score : Double
  bound : BoundKind
  best_mv : Int32?
}

///|
/// Searches the game tree using iterative-deepening Alpha-Beta pruning with a
/// sound three-bound transposition table, returning `(best_move, best_score)`.
pub fn[S : GameState] alpha_beta(
  root : S,
  max_depth~ : Int32 = 6,
) -> (Int32?, Double) {
  let (mv, score, _) = pvs_alpha_beta(root, max_depth~, max_nodes=1000000)
  (mv, score)
}

///|
/// Principal Variation Search (PVS) with zero-window scout searches, sound
/// `Exact`/`Lower`/`Upper` transposition bounds, killer move ordering, and a
/// hard `max_nodes` budget. Returns `(best_move, best_score, nodes_searched)`.
pub fn[S : GameState] pvs_alpha_beta(
  root : S,
  max_depth~ : Int32 = 6,
  max_nodes~ : Int32 = 250000,
) -> (Int32?, Double, Int32) {
  let tt : Map[UInt64, TtEntry] = Map([])
  let killers : Map[Int32, Int32] = Map([])
  let mut nodes = 0
  fn search(s : S, depth : Int32, alpha : Double, beta : Double) -> Double {
    nodes = nodes + 1
    if depth <= 0 || s.is_terminal() || nodes >= max_nodes {
      return s.evaluate()
    }
    let orig_alpha = alpha
    let orig_beta = beta
    let mut a = alpha
    let mut b = beta
    let key = s.state_key()
    let mut tt_move : Int32? = None
    match tt.get(key) {
      Some(hit) => {
        tt_move = hit.best_mv
        if hit.depth >= depth {
          match hit.bound {
            BoundKind::Exact => return hit.score
            BoundKind::Lower => if hit.score > a { a = hit.score }
            BoundKind::Upper => if hit.score < b { b = hit.score }
          }
          if a >= b {
            return hit.score
          }
        }
      }
      None => ()
    }
    let moves = s.legal_moves()
    if moves.is_empty() {
      return s.evaluate()
    }
    // Order TT move first, then killer move at this depth.
    let ordered = moves.copy()
    let killer = killers.get(depth)
    if killer is Some(km) {
      for i in 1..<ordered.length() {
        if ordered[i] == km {
          let tmp = ordered[0]
          ordered[0] = ordered[i]
          ordered[i] = tmp
          break
        }
      }
    }
    if tt_move is Some(tm) {
      for i in 1..<ordered.length() {
        if ordered[i] == tm {
          let tmp = ordered[0]
          ordered[0] = ordered[i]
          ordered[i] = tmp
          break
        }
      }
    }
    let is_max = s.turn() == 0
    let mut best = if is_max { -1.0e30 } else { 1.0e30 }
    let mut best_mv : Int32? = Some(ordered[0])
    for mi in 0..<ordered.length() {
      let mv = ordered[mi]
      let child = s.apply_move(mv)
      let val = if mi == 0 {
        search(child, depth - 1, a, b)
      } else if is_max {
        let scout = search(child, depth - 1, a, a + 1.0e-9)
        if scout > a && scout < b {
          search(child, depth - 1, scout, b)
        } else {
          scout
        }
      } else {
        let scout = search(child, depth - 1, b - 1.0e-9, b)
        if scout < b && scout > a {
          search(child, depth - 1, a, scout)
        } else {
          scout
        }
      }
      if is_max {
        if val > best {
          best = val
          best_mv = Some(mv)
        }
        if best > a {
          a = best
        }
      } else {
        if val < best {
          best = val
          best_mv = Some(mv)
        }
        if best < b {
          b = best
        }
      }
      if a >= b {
        killers[depth] = mv
        break
      }
    }
    let bound = if best <= orig_alpha {
      BoundKind::Upper
    } else if best >= orig_beta {
      BoundKind::Lower
    } else {
      BoundKind::Exact
    }
    tt[key] = { depth, score: best, bound, best_mv, }
    best
  }

  let moves = root.legal_moves()
  if moves.is_empty() || root.is_terminal() {
    return (None, root.evaluate(), 0)
  }
  let is_max = root.turn() == 0
  let mut best_mv = moves[0]
  let mut best_val = root.evaluate()
  for d in 1..<=max_depth {
    if nodes >= max_nodes {
      break
    }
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
  (Some(best_mv), best_val, nodes)
}
