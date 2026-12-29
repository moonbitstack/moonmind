// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// Declarative multi-layer tactical spatial query (EQS-style) combining
// influence maps, engagement distance bands, and optional line-of-sight tests.

///|
/// One weighted `InfluenceMap` layer contributing to a `TacticalQuery`.
pub(all) struct TacticalLayer {
  map : InfluenceMap
  weight : Double
}

///|
/// Spatial environment query scanning unblocked cells across weighted influence
/// layers, distance preference bands, and optional line-of-sight predicates.
pub struct TacticalQuery {
  width : Int32
  height : Int32
  layers : Array[TacticalLayer]
  mut origin : (Int32, Int32)?
  mut max_dist : Double
  mut ideal_dist : Double
  mut dist_weight : Double
  mut target : (Int32, Int32)?
  mut los_fn : ((Int32, Int32) -> Bool)?
  mut require_los : Bool
}

///|
/// Creates an empty tactical query covering a `width * height` grid.
pub fn TacticalQuery::new(width : Int32, height : Int32) -> TacticalQuery {
  {
    width,
    height,
    layers: [],
    origin: None,
    max_dist: 1.0e9,
    ideal_dist: 0.0,
    dist_weight: 0.0,
    target: None,
    los_fn: None,
    require_los: false,
  }
}

///|
/// Adds a weighted `InfluenceMap` layer to the query score.
pub fn TacticalQuery::add_layer(
  self : TacticalQuery,
  map : InfluenceMap,
  weight : Double,
) -> Unit {
  self.layers.push({ map, weight, })
}

///|
/// Constrains candidate cells within `max_dist` (Euclidean) of `(ox, oy)`.
pub fn TacticalQuery::within_range(
  self : TacticalQuery,
  ox : Int32,
  oy : Int32,
  max_dist : Double,
) -> Unit {
  self.origin = Some((ox, oy))
  self.max_dist = max_dist
}

///|
/// Scores candidates closer to `ideal_dist` from `(tx, ty)` higher.
pub fn TacticalQuery::prefer_distance(
  self : TacticalQuery,
  tx : Int32,
  ty : Int32,
  ideal_dist : Double,
  weight~ : Double = 1.0,
) -> Unit {
  self.target = Some((tx, ty))
  self.ideal_dist = ideal_dist
  self.dist_weight = weight
}

///|
/// Attaches a line-of-sight predicate. When `require` is `true`, cells failing
/// `los_fn(x, y)` are filtered out.
pub fn TacticalQuery::with_los(
  self : TacticalQuery,
  los_fn : (Int32, Int32) -> Bool,
  require~ : Bool = true,
) -> Unit {
  self.los_fn = Some(los_fn)
  self.require_los = require
}

///|
/// Evaluates all valid unblocked cells in a single pass and returns the Top-K
/// `(x, y, score)` cells sorted descending by score.
pub fn TacticalQuery::evaluate(
  self : TacticalQuery,
  top_k~ : Int32 = 5,
) -> Array[(Int32, Int32, Double)] {
  if top_k <= 0 {
    return []
  }
  let scored : Array[(Int32, Int32, Double)] = []
  let max_d2 = self.max_dist * self.max_dist
  for y in 0..<self.height {
    for x in 0..<self.width {
      let mut blocked = false
      for layer in self.layers {
        if x < layer.map.width && y < layer.map.height {
          if layer.map.blocked[layer.map.idx(x, y)] {
            blocked = true
            break
          }
        }
      }
      if blocked {
        continue
      }
      if self.origin is Some((ox, oy)) {
        let dx = (x - ox).to_double()
        let dy = (y - oy).to_double()
        if dx * dx + dy * dy > max_d2 {
          continue
        }
      }
      if self.require_los && self.los_fn is Some(f) && !f(x, y) {
        continue
      }
      let mut s = 0.0
      for layer in self.layers {
        s = s + layer.weight * layer.map.get(x, y)
      }
      if self.target is Some((tx, ty)) && self.dist_weight != 0.0 {
        let dx = (x - tx).to_double()
        let dy = (y - ty).to_double()
        let dist = (dx * dx + dy * dy).sqrt()
        let err = (dist - self.ideal_dist).abs()
        s = s - self.dist_weight * err
      }
      scored.push((x, y, s))
    }
  }
  scored.sort_by(fn(a, b) { b.2.compare(a.2) })
  if scored.length() <= top_k {
    scored
  } else {
    let out : Array[(Int32, Int32, Double)] = []
    for i in 0..<top_k {
      out.push(scored[i])
    }
    out
  }
}
