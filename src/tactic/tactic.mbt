// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// 2D spatial tactical InfluenceMap with multi-source splatting, momentum decay
// propagation, obstacle blocking, bilinear sampling, and linear layer blending.

///|
/// 2D tactical grid storing scalar influence (threat, cover, visibility, value).
pub struct InfluenceMap {
  width : Int32
  height : Int32
  cells : Array[Double]
  blocked : Array[Bool]
}

///|
/// Creates a zero-initialized `InfluenceMap` of size `width * height`.
pub fn InfluenceMap::new(width : Int32, height : Int32) -> InfluenceMap {
  let n = width * height
  { width, height, cells: Array::make(n, 0.0), blocked: Array::make(n, false), }
}

///|
fn InfluenceMap::idx(self : InfluenceMap, x : Int32, y : Int32) -> Int32 {
  y * self.width + x
}

///|
/// Returns the grid width.
pub fn InfluenceMap::width(self : InfluenceMap) -> Int32 {
  self.width
}

///|
/// Returns the grid height.
pub fn InfluenceMap::height(self : InfluenceMap) -> Int32 {
  self.height
}

///|
/// Sets obstacle blocking flag for cell `(x, y)` (blocked cells stop diffusion).
pub fn InfluenceMap::set_blocked(
  self : InfluenceMap,
  x : Int32,
  y : Int32,
  is_blocked : Bool,
) -> Unit {
  if x >= 0 && x < self.width && y >= 0 && y < self.height {
    self.blocked[self.idx(x, y)] = is_blocked
  }
}

///|
/// Adds `amount` directly to cell `(x, y)`.
pub fn InfluenceMap::splat(
  self : InfluenceMap,
  x : Int32,
  y : Int32,
  amount : Double,
) -> Unit {
  if x >= 0 && x < self.width && y >= 0 && y < self.height {
    let i = self.idx(x, y)
    self.cells[i] = self.cells[i] + amount
  }
}

///|
/// Reads the scalar value at cell `(x, y)` (`0.0` outside bounds).
pub fn InfluenceMap::get(self : InfluenceMap, x : Int32, y : Int32) -> Double {
  if x >= 0 && x < self.width && y >= 0 && y < self.height {
    self.cells[self.idx(x, y)]
  } else {
    0.0
  }
}

///|
/// Resets all influence values to `0.0` while preserving obstacles.
pub fn InfluenceMap::clear(self : InfluenceMap) -> Unit {
  for i in 0..<self.cells.length() {
    self.cells[i] = 0.0
  }
}

///|
/// Propagates influence outward for `steps` iterations with spatial `decay`
/// in `(0, 1]` and temporal blend `momentum` in `[0, 1]`. Blocked cells act as
/// walls that attenuate propagation.
pub fn InfluenceMap::propagate(
  self : InfluenceMap,
  steps~ : Int32 = 4,
  decay~ : Double = 0.75,
  momentum~ : Double = 0.5,
) -> Unit {
  let dirs = [(1, 0), (-1, 0), (0, 1), (0, -1)]
  let n = self.cells.length()
  let next = Array::make(n, 0.0)
  for _s in 0..<steps {
    for y in 0..<self.height {
      for x in 0..<self.width {
        let i = self.idx(x, y)
        if self.blocked[i] {
          next[i] = 0.0
          continue
        }
        let mut best_neighbor = 0.0
        for d in dirs {
          let nx = x + d.0
          let ny = y + d.1
          if nx >= 0 && nx < self.width && ny >= 0 && ny < self.height {
            let ni = self.idx(nx, ny)
            if !self.blocked[ni] {
              let cand = self.cells[ni] * decay
              if cand.abs() > best_neighbor.abs() {
                best_neighbor = cand
              }
            }
          }
        }
        let cur = self.cells[i]
        let target = if best_neighbor.abs() > cur.abs() {
          best_neighbor
        } else {
          cur
        }
        next[i] = cur * momentum + target * (1.0 - momentum)
      }
    }
    for i in 0..<n {
      self.cells[i] = next[i]
    }
  }
}

///|
/// Computes a linear combination `w_a * a + w_b * b` of two same-sized maps.
pub fn InfluenceMap::combine(
  self : InfluenceMap,
  w_a : Double,
  other : InfluenceMap,
  w_b : Double,
) -> InfluenceMap {
  let out = InfluenceMap::new(self.width, self.height)
  for i in 0..<out.cells.length() {
    out.blocked[i] = self.blocked[i] || other.blocked[i]
    out.cells[i] = w_a * self.cells[i] + w_b * other.cells[i]
  }
  out
}

///|
/// Bilinearly samples influence at continuous grid coordinates `(x, y)`.
pub fn InfluenceMap::sample_bilinear(
  self : InfluenceMap,
  x : Double,
  y : Double,
) -> Double {
  let x0 = x.floor().to_int()
  let y0 = y.floor().to_int()
  let tx = x - x0.to_double()
  let ty = y - y0.to_double()
  let v00 = self.get(x0, y0)
  let v10 = self.get(x0 + 1, y0)
  let v01 = self.get(x0, y0 + 1)
  let v11 = self.get(x0 + 1, y0 + 1)
  let top = v00 * (1.0 - tx) + v10 * tx
  let bot = v01 * (1.0 - tx) + v11 * tx
  top * (1.0 - ty) + bot * ty
}

///|
/// Returns the unblocked cell `(x, y, score)` with maximum influence score.
pub fn InfluenceMap::best_cell(self : InfluenceMap) -> (Int32, Int32, Double)? {
  let mut best : (Int32, Int32, Double)? = None
  for y in 0..<self.height {
    for x in 0..<self.width {
      let i = self.idx(x, y)
      if self.blocked[i] {
        continue
      }
      let v = self.cells[i]
      match best {
        Some((_, _, bv)) => if v > bv { best = Some((x, y, v)) }
        None => best = Some((x, y, v))
      }
    }
  }
  best
}
