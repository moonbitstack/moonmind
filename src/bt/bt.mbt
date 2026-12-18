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
  /// Runs children left to right; succeeds on the first non-failure.
  Selector(Array[@seq.ArenaId[BtNode]])
  /// Ticks every child and resolves on the success or failure threshold.
  Parallel(children~ : Array[@seq.ArenaId[BtNode]], success_threshold~ : Int32)
  /// Swaps `Success` and `Failure`, passing `Running` through.
  Inverter(@seq.ArenaId[BtNode])
  /// Repeats its child `times` times, stopping early on `Running` or failure.
  Repeat(child~ : @seq.ArenaId[BtNode], times~ : Int32)
  /// Leaf condition; reads the named predicate from the registry.
  Condition(String)
  /// Leaf action; invokes the named handler from the registry.
  Action(String)
}

///|
/// Maps leaf names to user-supplied conditions and actions.
pub struct ActionRegistry {
  conditions : Map[String, (@spec.Blackboard) -> Bool]
  actions : Map[String, (Double, @spec.Blackboard) -> @spec.Status]
}

///|
/// Creates an empty registry. Unknown leaves evaluate to `Failure`.
pub fn ActionRegistry::new() -> ActionRegistry {
  { conditions: Map([]), actions: Map([]), }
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
/// An immutable behavior tree whose nodes live in a compact Arena pool.
pub struct BehaviorTree {
  arena : @seq.Arena[BtNode]
  root : @seq.ArenaId[BtNode]
}

///|
/// Builds a tree over an existing Arena and root node id.
///
/// Most callers obtain a tree from `parse_bt_xml`; this constructor is for
/// hand-built trees that assemble `BtNode` values directly in an Arena.
pub fn BehaviorTree::new(
  arena : @seq.Arena[BtNode],
  root : @seq.ArenaId[BtNode],
) -> BehaviorTree {
  { arena, root, }
}

///|
fn eval_node(
  arena : @seq.Arena[BtNode],
  id : @seq.ArenaId[BtNode],
  dt : Double,
  bb : @spec.Blackboard,
  reg : ActionRegistry,
) -> @spec.Status {
  match arena.at(id) {
    Sequence(children) => {
      for c in children {
        match eval_node(arena, c, dt, bb, reg) {
          @spec.Status::Success => ()
          other => return other
        }
      }
      @spec.Status::Success
    }
    Selector(children) => {
      for c in children {
        match eval_node(arena, c, dt, bb, reg) {
          @spec.Status::Failure => ()
          other => return other
        }
      }
      @spec.Status::Failure
    }
    Parallel(children~, success_threshold~) => {
      let mut ok = 0
      let mut fail = 0
      let need_fail = children.length() - success_threshold + 1
      for c in children {
        match eval_node(arena, c, dt, bb, reg) {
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
      match eval_node(arena, child, dt, bb, reg) {
        @spec.Status::Success => @spec.Status::Failure
        @spec.Status::Failure => @spec.Status::Success
        @spec.Status::Running => @spec.Status::Running
      }
    Repeat(child~, times~) => {
      for _i = 0; _i < times; _i = _i + 1 {
        match eval_node(arena, child, dt, bb, reg) {
          @spec.Status::Success => ()
          other => return other
        }
      }
      @spec.Status::Success
    }
    Condition(name) =>
      match reg.conditions.get(name) {
        Some(f) =>
          if f(bb) {
            @spec.Status::Success
          } else {
            @spec.Status::Failure
          }
        None => @spec.Status::Failure
      }
    Action(name) =>
      match reg.actions.get(name) {
        Some(f) => f(dt, bb)
        None => @spec.Status::Failure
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
  eval_node(self.arena, self.root, dt, bb, reg)
}

///|
/// Ready-made `Brain` adapter that ticks a `BehaviorTree` with a registry.
pub struct BtBrain {
  tree : BehaviorTree
  registry : ActionRegistry
}

///|
/// Wraps a tree and its registry into a `Brain` value.
pub fn BtBrain::new(tree : BehaviorTree, registry : ActionRegistry) -> BtBrain {
  { tree, registry, }
}

///|
/// Ticks the wrapped tree; equivalent to `tree.tick(dt, bb, registry)`.
pub fn BtBrain::tick(
  self : BtBrain,
  dt : Double,
  bb : @spec.Blackboard,
) -> @spec.Status {
  self.tree.tick(dt, bb, self.registry)
}

///|
/// Implements the shared `Brain` contract by forwarding to `BtBrain::tick`.
pub impl @spec.Brain for BtBrain with fn tick(self, dt, bb) {
  self.tick(dt, bb)
}

///|
fn build_xml_node(
  arena : @seq.Arena[BtNode],
  el : @moonxml.Element,
) -> @seq.ArenaId[BtNode] raise BtError {
  let kids = el.child_elements()
  match el.name {
    "Sequence" => {
      let cs : Array[@seq.ArenaId[BtNode]] = []
      for k in kids {
        cs.push(build_xml_node(arena, k))
      }
      arena.alloc(BtNode::Sequence(cs))
    }
    "Selector" | "Fallback" => {
      let cs : Array[@seq.ArenaId[BtNode]] = []
      for k in kids {
        cs.push(build_xml_node(arena, k))
      }
      arena.alloc(BtNode::Selector(cs))
    }
    "Inverter" => {
      if kids.length() == 0 {
        raise EmptyTree
      }
      let c = build_xml_node(arena, kids[0])
      arena.alloc(BtNode::Inverter(c))
    }
    "Condition" => {
      let id = el.attr("ID").unwrap_or(el.attr("name").unwrap_or("cond"))
      arena.alloc(BtNode::Condition(id))
    }
    "Action" => {
      let id = el.attr("ID").unwrap_or(el.attr("name").unwrap_or("act"))
      arena.alloc(BtNode::Action(id))
    }
    _ => arena.alloc(BtNode::Action(el.name))
  }
}

///|
fn find_bt_element(el : @moonxml.Element) -> @moonxml.Element? {
  if el.name == "BehaviorTree" {
    return Some(el)
  }
  for c in el.child_elements() {
    match find_bt_element(c) {
      Some(found) => return Some(found)
      None => ()
    }
  }
  None
}

///|
/// Loads the first `<BehaviorTree>` element found anywhere in `xml_src`.
///
/// Supports `Sequence`, `Selector` (alias `Fallback`), `Inverter`, `Condition`
/// and `Action` elements. Leaves take their name from `ID`, then `name`, then
/// a package default. Raises `XmlParseError` for malformed XML and
/// `EmptyTree` when the document has no tree root.
pub fn parse_bt_xml(xml_src : String) -> BehaviorTree raise BtError {
  let doc = @xml.loads(xml_src) catch {
    _ => raise XmlParseError("invalid BehaviorTree XML")
  }
  let bt_el = match find_bt_element(doc.root) {
    Some(el) => el
    None => raise EmptyTree
  }
  let kids = bt_el.child_elements()
  if kids.length() == 0 {
    raise EmptyTree
  }
  let arena = @seq.Arena::new()
  let root = build_xml_node(arena, kids[0])
  { arena, root, }
}
