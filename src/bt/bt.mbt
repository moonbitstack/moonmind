// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// Arena-backed Behavior Trees with reactive composites, timing decorators,
// reusable subtrees, and separated per-entity `BtInstance` runtime state.

///|
/// Error raised while loading an XML behavior tree.
#derive(Eq, Debug)
pub(all) suberror BtError {
  /// The XML text could not be read as a behavior tree document.
  XmlParseError(String)
  /// The document contains no `<BehaviorTree>` element or no root child.
  EmptyTree
}

///|
/// Node stored in a behavior tree's Arena pool.
///
/// Composite nodes hold Arena ids of their children. Leaves refer to functions
/// registered in an `ActionRegistry` by name.
#derive(Eq, Debug)
pub(all) enum BtNode {
  /// Runs children left to right; fails on the first non-success.
  Sequence(Array[@seq.ArenaId[BtNode]])
  /// Re-evaluates children from index 0 every tick; fails on first non-success.
  ReactiveSequence(Array[@seq.ArenaId[BtNode]])
  /// Runs children left to right; succeeds on the first non-failure.
  Selector(Array[@seq.ArenaId[BtNode]])
  /// Re-evaluates children from index 0 every tick; succeeds on first non-failure.
  ReactiveFallback(Array[@seq.ArenaId[BtNode]])
  /// Ticks every child and resolves on the success or failure threshold.
  Parallel(children~ : Array[@seq.ArenaId[BtNode]], success_threshold~ : Int32)
  /// Swaps `Success` and `Failure`, passing `Running` through.
  Inverter(@seq.ArenaId[BtNode])
  /// Repeats its child `times` times, stopping early on `Running` or failure.
  Repeat(child~ : @seq.ArenaId[BtNode], times~ : Int32)
  /// Retries its child up to `max_tries` times until it returns `Success`.
  Retry(child~ : @seq.ArenaId[BtNode], max_tries~ : Int32)
  /// Fails when the child remains `Running` beyond `secs` seconds.
  Timeout(child~ : @seq.ArenaId[BtNode], secs~ : Double)
  /// Suppresses re-running the child for `secs` seconds after completion.
  Cooldown(child~ : @seq.ArenaId[BtNode], secs~ : Double)
  /// Converts `Failure` to `Success`, passing `Running` and `Success` through.
  ForceSuccess(@seq.ArenaId[BtNode])
  /// Maps child `Success` back to `Running`, stopping only on `Failure`.
  KeepRunning(@seq.ArenaId[BtNode])
  /// Invokes a named subtree with `(sub_key, outer_key)` blackboard remapping.
  SubTree(id~ : String, remap~ : Array[(String, String)])
  /// Leaf condition; reads the named predicate from the registry.
  Condition(String)
  /// Leaf action; invokes the named handler from the registry.
  Action(String)
}

///|
/// Maps leaf names to user-supplied conditions, actions, and reusable subtrees.
pub struct ActionRegistry {
  conditions : Map[String, (@spec.Blackboard) -> Bool]
  actions : Map[String, (Double, @spec.Blackboard) -> @spec.Status]
  subtrees : Map[String, BehaviorTree]
}

///|
/// Creates an empty registry. Unknown leaves evaluate to `Failure`.
pub fn ActionRegistry::new() -> ActionRegistry {
  { conditions: Map([]), actions: Map([]), subtrees: Map([]), }
}

///|
/// Registers a boolean condition under `name`.
pub fn ActionRegistry::register_condition(
  self : ActionRegistry,
  name : String,
  f : (@spec.Blackboard) -> Bool,
) -> Unit {
  self.conditions[name] = f
}

///|
/// Registers a per-tick action under `name`. The handler receives the frame
/// delta and the blackboard and returns the leaf status.
pub fn ActionRegistry::register_action(
  self : ActionRegistry,
  name : String,
  f : (Double, @spec.Blackboard) -> @spec.Status,
) -> Unit {
  self.actions[name] = f
}

///|
/// Registers a reusable `BehaviorTree` under `id` for `SubTree` references.
pub fn ActionRegistry::register_subtree(
  self : ActionRegistry,
  id : String,
  tree : BehaviorTree,
) -> Unit {
  self.subtrees[id] = tree
}

///|
/// An immutable behavior tree whose nodes live in a compact Arena pool.
pub struct BehaviorTree {
  arena : @seq.Arena[BtNode]
  root : @seq.ArenaId[BtNode]
}

///|
/// Builds a tree over an existing Arena and root node id.
pub fn BehaviorTree::new(
  arena : @seq.Arena[BtNode],
  root : @seq.ArenaId[BtNode],
) -> BehaviorTree {
  { arena, root, }
}

///|
/// Per-entity mutable execution state separated from the shared read-only
/// `BehaviorTree` topology so thousands of agents can share one static tree.
pub struct BtInstance {
  timers : Map[Int32, Double]
  running_child : Map[Int32, Int32]
  mut active_leaf : String
}

///|
/// Creates an isolated runtime state instance for one entity.
pub fn BtInstance::new() -> BtInstance {
  { timers: Map([]), running_child: Map([]), active_leaf: "", }
}

///|
/// Resets all active timers and cursors on this entity instance.
pub fn BtInstance::reset(self : BtInstance) -> Unit {
  self.timers.clear()
  self.running_child.clear()
  self.active_leaf = ""
}

///|
/// Returns the last leaf name ticked by this instance.
pub fn BtInstance::last_leaf(self : BtInstance) -> String {
  self.active_leaf
}

///|
fn eval_node(
  arena : @seq.Arena[BtNode],
  id : @seq.ArenaId[BtNode],
  key : Int32,
  dt : Double,
  bb : @spec.Blackboard,
  reg : ActionRegistry,
  inst : BtInstance?,
) -> @spec.Status {
  match arena.at(id) {
    Sequence(children) => {
      let start = match inst {
        Some(st) => st.running_child.get(key).unwrap_or(0)
        None => 0
      }
      for i in start..<children.length() {
        let st_out = eval_node(
          arena,
          children[i],
          key * 31 + i + 1,
          dt,
          bb,
          reg,
          inst,
        )
        match st_out {
          @spec.Status::Success => ()
          @spec.Status::Running => {
            if inst is Some(st) {
              st.running_child[key] = i
            }
            return @spec.Status::Running
          }
          @spec.Status::Failure => {
            if inst is Some(st) {
              st.running_child.remove(key)
            }
            return @spec.Status::Failure
          }
        }
      }
      if inst is Some(st) {
        st.running_child.remove(key)
      }
      @spec.Status::Success
    }
    ReactiveSequence(children) => {
      for i in 0..<children.length() {
        match
          eval_node(arena, children[i], key * 31 + i + 1, dt, bb, reg, inst) {
          @spec.Status::Success => ()
          other => {
            if inst is Some(st) {
              st.running_child.remove(key)
            }
            return other
          }
        }
      }
      @spec.Status::Success
    }
    Selector(children) => {
      let start = match inst {
        Some(st) => st.running_child.get(key).unwrap_or(0)
        None => 0
      }
      for i in start..<children.length() {
        match
          eval_node(arena, children[i], key * 31 + i + 1, dt, bb, reg, inst) {
          @spec.Status::Failure => ()
          @spec.Status::Running => {
            if inst is Some(st) {
              st.running_child[key] = i
            }
            return @spec.Status::Running
          }
          @spec.Status::Success => {
            if inst is Some(st) {
              st.running_child.remove(key)
            }
            return @spec.Status::Success
          }
        }
      }
      if inst is Some(st) {
        st.running_child.remove(key)
      }
      @spec.Status::Failure
    }
    ReactiveFallback(children) => {
      for i in 0..<children.length() {
        match
          eval_node(arena, children[i], key * 31 + i + 1, dt, bb, reg, inst) {
          @spec.Status::Failure => ()
          other => {
            if inst is Some(st) {
              st.running_child.remove(key)
            }
            return other
          }
        }
      }
      @spec.Status::Failure
    }
    Parallel(children~, success_threshold~) => {
      let mut ok = 0
      let mut fail = 0
      let need_fail = children.length() - success_threshold + 1
      for i in 0..<children.length() {
        match
          eval_node(arena, children[i], key * 31 + i + 1, dt, bb, reg, inst) {
          @spec.Status::Success => ok = ok + 1
          @spec.Status::Failure => fail = fail + 1
          @spec.Status::Running => ()
        }
      }
      if ok >= success_threshold {
        @spec.Status::Success
      } else if fail >= need_fail {
        @spec.Status::Failure
      } else {
        @spec.Status::Running
      }
    }
    Inverter(child) =>
      match eval_node(arena, child, key * 31 + 1, dt, bb, reg, inst) {
        @spec.Status::Success => @spec.Status::Failure
        @spec.Status::Failure => @spec.Status::Success
        @spec.Status::Running => @spec.Status::Running
      }
    Repeat(child~, times~) => {
      for _i = 0; _i < times; _i = _i + 1 {
        match eval_node(arena, child, key * 31 + 1, dt, bb, reg, inst) {
          @spec.Status::Success => ()
          other => return other
        }
      }
      @spec.Status::Success
    }
    Retry(child~, max_tries~) => {
      for _i = 0; _i < max_tries; _i = _i + 1 {
        match eval_node(arena, child, key * 31 + 1, dt, bb, reg, inst) {
          @spec.Status::Failure => ()
          other => return other
        }
      }
      @spec.Status::Failure
    }
    Timeout(child~, secs~) => {
      let elapsed = match inst {
        Some(st) => st.timers.get(key).unwrap_or(0.0) + dt
        None => dt
      }
      if elapsed >= secs {
        if inst is Some(st) {
          st.timers.remove(key)
        }
        return @spec.Status::Failure
      }
      match eval_node(arena, child, key * 31 + 1, dt, bb, reg, inst) {
        @spec.Status::Running => {
          if inst is Some(st) {
            st.timers[key] = elapsed
          }
          @spec.Status::Running
        }
        other => {
          if inst is Some(st) {
            st.timers.remove(key)
          }
          other
        }
      }
    }
    Cooldown(child~, secs~) => {
      match inst {
        Some(st) => {
          let rem = st.timers.get(key).unwrap_or(0.0)
          if rem > 0.0 {
            let next_rem = rem - dt
            if next_rem > 0.0 {
              st.timers[key] = next_rem
              return @spec.Status::Failure
            } else {
              st.timers.remove(key)
            }
          }
        }
        None => ()
      }
      let out = eval_node(arena, child, key * 31 + 1, dt, bb, reg, inst)
      if out != @spec.Status::Running && inst is Some(st) {
        st.timers[key] = secs
      }
      out
    }
    ForceSuccess(child) =>
      match eval_node(arena, child, key * 31 + 1, dt, bb, reg, inst) {
        @spec.Status::Running => @spec.Status::Running
        _ => @spec.Status::Success
      }
    KeepRunning(child) =>
      match eval_node(arena, child, key * 31 + 1, dt, bb, reg, inst) {
        @spec.Status::Failure => @spec.Status::Failure
        _ => @spec.Status::Running
      }
    SubTree(id~, remap~) =>
      match reg.subtrees.get(id) {
        Some(sub) => {
          let sub_bb = if remap.is_empty() {
            bb
          } else {
            let local_bb = @spec.Blackboard::new()
            for pair in remap {
              if bb.get(pair.1) is Some(v) {
                local_bb.set(pair.0, v)
              }
            }
            local_bb
          }
          let out = eval_node(
            sub.arena,
            sub.root,
            key * 37 + 3,
            dt,
            sub_bb,
            reg,
            inst,
          )
          if !remap.is_empty() {
            for pair in remap {
              if sub_bb.get(pair.0) is Some(v) {
                bb.set(pair.1, v)
              }
            }
          }
          out
        }
        None => @spec.Status::Failure
      }
    Condition(name) => {
      if inst is Some(st) {
        st.active_leaf = name
      }
      match reg.conditions.get(name) {
        Some(f) =>
          if f(bb) {
            @spec.Status::Success
          } else {
            @spec.Status::Failure
          }
        None => @spec.Status::Failure
      }
    }
    Action(name) => {
      if inst is Some(st) {
        st.active_leaf = name
      }
      match reg.actions.get(name) {
        Some(f) => f(dt, bb)
        None => @spec.Status::Failure
      }
    }
  }
}

///|
/// Evaluates the tree once for this frame and returns the root status.
pub fn BehaviorTree::tick(
  self : BehaviorTree,
  dt : Double,
  bb : @spec.Blackboard,
  reg : ActionRegistry,
) -> @spec.Status {
  eval_node(self.arena, self.root, 1, dt, bb, reg, None)
}

///|
/// Evaluates the shared read-only tree using an isolated per-entity `BtInstance`.
pub fn BehaviorTree::tick_instance(
  self : BehaviorTree,
  inst : BtInstance,
  dt : Double,
  bb : @spec.Blackboard,
  reg : ActionRegistry,
) -> @spec.Status {
  eval_node(self.arena, self.root, 1, dt, bb, reg, Some(inst))
}

///|
/// Ready-made `Brain` adapter that ticks a `BehaviorTree` with a registry and
/// isolated runtime `BtInstance`.
pub struct BtBrain {
  tree : BehaviorTree
  registry : ActionRegistry
  instance : BtInstance
}

///|
/// Wraps a tree and its registry into a `Brain` value.
pub fn BtBrain::new(tree : BehaviorTree, registry : ActionRegistry) -> BtBrain {
  { tree, registry, instance: BtInstance::new(), }
}

///|
/// Ticks the wrapped tree with its entity runtime instance.
pub fn BtBrain::tick(
  self : BtBrain,
  dt : Double,
  bb : @spec.Blackboard,
) -> @spec.Status {
  self.tree.tick_instance(self.instance, dt, bb, self.registry)
}

///|
/// Implements the shared `Brain` contract by forwarding to `BtBrain::tick`.
pub impl @spec.Brain for BtBrain with fn tick(self, dt, bb) {
  self.tick(dt, bb)
}
