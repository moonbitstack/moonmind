///|
#derive(Eq, Debug)
pub(all) suberror BtError {
  XmlParseError(String)
  EmptyTree
}

///|
#derive(Eq, Debug)
pub(all) enum BtNode {
  Sequence(Array[@seq.ArenaId[BtNode]])
  Selector(Array[@seq.ArenaId[BtNode]])
  Parallel(children~ : Array[@seq.ArenaId[BtNode]], success_threshold~ : Int32)
  Inverter(@seq.ArenaId[BtNode])
  Repeat(child~ : @seq.ArenaId[BtNode], times~ : Int32)
  Condition(String)
  Action(String)
}

///|
pub struct ActionRegistry {
  conditions : Map[String, (@spec.Blackboard) -> Bool]
  actions : Map[String, (Double, @spec.Blackboard) -> @spec.Status]
}

///|
pub fn ActionRegistry::new() -> ActionRegistry {
  { conditions: Map([]), actions: Map([]), }
}

///|
pub fn ActionRegistry::register_condition(
  self : ActionRegistry,
  name : String,
  f : (@spec.Blackboard) -> Bool,
) -> Unit {
  self.conditions[name] = f
}

///|
pub fn ActionRegistry::register_action(
  self : ActionRegistry,
  name : String,
  f : (Double, @spec.Blackboard) -> @spec.Status,
) -> Unit {
  self.actions[name] = f
}

///|
pub struct BehaviorTree {
  arena : @seq.Arena[BtNode]
  root : @seq.ArenaId[BtNode]
}

///|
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
pub fn BehaviorTree::tick(
  self : BehaviorTree,
  dt : Double,
  bb : @spec.Blackboard,
  reg : ActionRegistry,
) -> @spec.Status {
  eval_node(self.arena, self.root, dt, bb, reg)
}

///|
pub struct BtBrain {
  tree : BehaviorTree
  registry : ActionRegistry
}

///|
pub fn BtBrain::new(tree : BehaviorTree, registry : ActionRegistry) -> BtBrain {
  { tree, registry, }
}

///|
pub fn BtBrain::tick(
  self : BtBrain,
  dt : Double,
  bb : @spec.Blackboard,
) -> @spec.Status {
  self.tree.tick(dt, bb, self.registry)
}

///|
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
