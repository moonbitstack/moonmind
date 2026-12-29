// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// Collision-free per-entity `BtInstance` state and recursive `halt_node` cleanup
// invoked on reactive preemption, branch switch, parallel resolution, or timeout.

///|
/// Exact collision-free 64-bit key combining 32-bit call site and 32-bit Arena id.
fn node_key(site : Int32, id : @seq.ArenaId[BtNode]) -> UInt64 {
  ((site.to_int64() << 32) | (id.index().to_int64() & 0xffffffffL)).reinterpret_as_uint64()
}

///|
/// Per-entity mutable execution state separated from the shared read-only
/// `BehaviorTree` topology so thousands of agents can share one static tree.
pub struct BtInstance {
  timers : Map[UInt64, Double]
  running_child : Map[UInt64, Int32]
  run_once : Map[UInt64, @spec.Status]
  branch_state : Map[UInt64, Int32]
  running_leaves : Map[UInt64, String]
  mut next_site : Int32
  subtree_sites : Map[UInt64, Int32]
  mut active_leaf : String
  mut halt_count : Int32
}

///|
/// Creates an isolated runtime state instance for one entity.
pub fn BtInstance::new() -> BtInstance {
  {
    timers: Map([]),
    running_child: Map([]),
    run_once: Map([]),
    branch_state: Map([]),
    running_leaves: Map([]),
    next_site: 1,
    subtree_sites: Map([]),
    active_leaf: "",
    halt_count: 0,
  }
}

///|
/// Resets all active timers, cursors, cached statuses, and site tables.
pub fn BtInstance::reset(self : BtInstance) -> Unit {
  self.timers.clear()
  self.running_child.clear()
  self.run_once.clear()
  self.branch_state.clear()
  self.running_leaves.clear()
  self.subtree_sites.clear()
  self.next_site = 1
  self.active_leaf = ""
  self.halt_count = 0
}

///|
/// Returns the last leaf name ticked by this instance.
pub fn BtInstance::last_leaf(self : BtInstance) -> String {
  self.active_leaf
}

///|
/// Returns how many running leaf actions were halted by preemption or timeout.
pub fn BtInstance::halt_count(self : BtInstance) -> Int32 {
  self.halt_count
}

///|
fn BtInstance::site_for(self : BtInstance, call_key : UInt64) -> Int32 {
  match self.subtree_sites.get(call_key) {
    Some(s) => s
    None => {
      let s = self.next_site
      self.next_site = self.next_site + 1
      self.subtree_sites[call_key] = s
      s
    }
  }
}

///|
fn halt_node(
  arena : @seq.Arena[BtNode],
  id : @seq.ArenaId[BtNode],
  site : Int32,
  bb : @spec.Blackboard,
  reg : ActionRegistry,
  inst : BtInstance,
  depth : Int32,
  max_depth : Int32,
) -> Unit {
  if depth > max_depth {
    return
  }
  let k = node_key(site, id)
  inst.timers.remove(k)
  inst.running_child.remove(k)
  inst.branch_state.remove(k)
  match arena.at(id) {
    Sequence(cs)
    | SequenceStar(cs)
    | ReactiveSequence(cs)
    | Selector(cs)
    | FallbackStar(cs)
    | ReactiveFallback(cs)
    | Parallel(children=cs, ..) =>
      for c in cs {
        halt_node(arena, c, site, bb, reg, inst, depth + 1, max_depth)
      }
    IfThenElse(cond~, then_id~, else_id~)
    | WhileDoElse(cond~, then_id~, else_id~) => {
      halt_node(arena, cond, site, bb, reg, inst, depth + 1, max_depth)
      halt_node(arena, then_id, site, bb, reg, inst, depth + 1, max_depth)
      halt_node(arena, else_id, site, bb, reg, inst, depth + 1, max_depth)
    }
    Inverter(c)
    | Repeat(child=c, ..)
    | Retry(child=c, ..)
    | Timeout(child=c, ..)
    | Cooldown(child=c, ..)
    | ForceSuccess(c)
    | ForceFailure(c)
    | KeepRunning(c)
    | RunOnce(c) =>
      halt_node(arena, c, site, bb, reg, inst, depth + 1, max_depth)
    SubTree(id=sub_id, ..) =>
      if reg.subtrees.get(sub_id) is Some(sub) &&
        inst.subtree_sites.get(k) is Some(sub_site) {
        halt_node(
          sub.arena,
          sub.root,
          sub_site,
          bb,
          reg,
          inst,
          depth + 1,
          max_depth,
        )
      }
    Action(_) =>
      if inst.running_leaves.get(k) is Some(leaf_name) {
        inst.running_leaves.remove(k)
        inst.halt_count = inst.halt_count + 1
        if reg.on_halt.get(leaf_name) is Some(f) {
          f(bb)
        }
      }
    Condition(_) => ()
  }
}
