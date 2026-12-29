// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// Arena-backed Behavior Tree node definitions, action/condition/halt registry,
// and immutable shared tree handle.

///|
/// Error raised while loading or evaluating a behavior tree.
#derive(Eq, Debug)
pub(all) suberror BtError {
  /// The XML text could not be read as a behavior tree document.
  XmlParseError(String)
  /// The document contains no `<BehaviorTree>` element or no root child.
  EmptyTree
  /// Circular `<SubTree>` recursion reached the configured depth limit.
  RecursionLimit(Int32)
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
  /// Memory sequence: remembers the running child across ticks until resolved.
  SequenceStar(Array[@seq.ArenaId[BtNode]])
  /// Re-evaluates children from index 0 every tick; halts lower running branch.
  ReactiveSequence(Array[@seq.ArenaId[BtNode]])
  /// Runs children left to right; succeeds on the first non-failure.
  Selector(Array[@seq.ArenaId[BtNode]])
  /// Memory fallback: remembers the running child across ticks until resolved.
  FallbackStar(Array[@seq.ArenaId[BtNode]])
  /// Re-evaluates children from index 0 every tick; halts lower running branch.
  ReactiveFallback(Array[@seq.ArenaId[BtNode]])
  /// Evaluates condition child; runs `then_id` on success or `else_id` on failure.
  IfThenElse(
    cond~ : @seq.ArenaId[BtNode],
    then_id~ : @seq.ArenaId[BtNode],
    else_id~ : @seq.ArenaId[BtNode],
  )
  /// Re-evaluates condition every tick; halts opposite branch on switch.
  WhileDoElse(
    cond~ : @seq.ArenaId[BtNode],
    then_id~ : @seq.ArenaId[BtNode],
    else_id~ : @seq.ArenaId[BtNode],
  )
  /// Ticks every child and resolves on the success or failure threshold.
  Parallel(children~ : Array[@seq.ArenaId[BtNode]], success_threshold~ : Int32)
  /// Swaps `Success` and `Failure`, passing `Running` through.
  Inverter(@seq.ArenaId[BtNode])
  /// Repeats its child `times` times, stopping early on `Running` or failure.
  Repeat(child~ : @seq.ArenaId[BtNode], times~ : Int32)
  /// Retries its child up to `max_tries` times until it returns `Success`.
  Retry(child~ : @seq.ArenaId[BtNode], max_tries~ : Int32)
  /// Fails and halts when the child remains `Running` beyond `secs` seconds.
  Timeout(child~ : @seq.ArenaId[BtNode], secs~ : Double)
  /// Suppresses re-running the child for `secs` seconds after completion.
  Cooldown(child~ : @seq.ArenaId[BtNode], secs~ : Double)
  /// Converts `Failure` to `Success`, passing `Running` and `Success` through.
  ForceSuccess(@seq.ArenaId[BtNode])
  /// Converts `Success` to `Failure`, passing `Running` and `Failure` through.
  ForceFailure(@seq.ArenaId[BtNode])
  /// Maps child `Success` back to `Running`, stopping only on `Failure`.
  KeepRunning(@seq.ArenaId[BtNode])
  /// Runs child until it completes once, then replays its cached status.
  RunOnce(@seq.ArenaId[BtNode])
  /// Invokes a named subtree with `(sub_key, outer_key)` blackboard remapping.
  SubTree(id~ : String, remap~ : Array[(String, String)])
  /// Leaf condition; reads the named predicate from the registry.
  Condition(String)
  /// Leaf action; invokes the named handler from the registry.
  Action(String)
}

///|
/// Maps leaf names to user-supplied conditions, actions, halt hooks, and subtrees.
pub struct ActionRegistry {
  conditions : Map[String, (@spec.Blackboard) -> Bool]
  actions : Map[String, (Double, @spec.Blackboard) -> @spec.Status]
  on_halt : Map[String, (@spec.Blackboard) -> Unit]
  subtrees : Map[String, BehaviorTree]
}

///|
/// Creates an empty registry. Unknown leaves evaluate to `Failure`.
pub fn ActionRegistry::new() -> ActionRegistry {
  {
    conditions: Map([]),
    actions: Map([]),
    on_halt: Map([]),
    subtrees: Map([]),
  }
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
/// Registers a per-tick action under `name`.
pub fn ActionRegistry::register_action(
  self : ActionRegistry,
  name : String,
  f : (Double, @spec.Blackboard) -> @spec.Status,
) -> Unit {
  self.actions[name] = f
}

///|
/// Registers a per-tick action together with its `on_halt` cleanup hook.
pub fn ActionRegistry::register_action_with_halt(
  self : ActionRegistry,
  name : String,
  f : (Double, @spec.Blackboard) -> @spec.Status,
  on_halt : (@spec.Blackboard) -> Unit,
) -> Unit {
  self.actions[name] = f
  self.on_halt[name] = on_halt
}

///|
/// Registers a halt cleanup hook invoked when a running action is preempted.
pub fn ActionRegistry::register_halt(
  self : ActionRegistry,
  name : String,
  f : (@spec.Blackboard) -> Unit,
) -> Unit {
  self.on_halt[name] = f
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
/// Evaluates the tree once for this frame and returns the root status.
pub fn BehaviorTree::tick(
  self : BehaviorTree,
  dt : Double,
  bb : @spec.Blackboard,
  reg : ActionRegistry,
) -> @spec.Status {
  eval_node(self.arena, self.root, 0, dt, bb, reg, None, 0, 32) catch {
    _ => @spec.Status::Failure
  }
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
  eval_node(self.arena, self.root, 0, dt, bb, reg, Some(inst), 0, 32) catch {
    _ => @spec.Status::Failure
  }
}

///|
/// Evaluates the tree with an explicit `SubTree` recursion guard, raising
/// `BtError::RecursionLimit` if exceeded.
pub fn BehaviorTree::tick_instance_limited(
  self : BehaviorTree,
  inst : BtInstance,
  dt : Double,
  bb : @spec.Blackboard,
  reg : ActionRegistry,
  max_recursion~ : Int32 = 32,
) -> @spec.Status raise BtError {
  eval_node(self.arena, self.root, 0, dt, bb, reg, Some(inst), 0, max_recursion)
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
