// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// Behavior-tree XML loader and serializer supporting reactive composites,
// timing decorators, retries, and named subtrees.

///|
fn parse_double_attr(
  el : @moonxml.Element,
  key : String,
  fallback : Double,
) -> Double {
  match el.attr(key) {
    Some(s) => @string.parse_double(s) catch { _ => fallback }
    None => fallback
  }
}

///|
fn parse_int_attr(
  el : @moonxml.Element,
  key : String,
  fallback : Int32,
) -> Int32 {
  match el.attr(key) {
    Some(s) => @string.parse_int(s) catch { _ => fallback }
    None => fallback
  }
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
    "SequenceStar" | "SequenceWithMemory" => {
      let cs : Array[@seq.ArenaId[BtNode]] = []
      for k in kids {
        cs.push(build_xml_node(arena, k))
      }
      arena.alloc(BtNode::SequenceStar(cs))
    }
    "ReactiveSequence" => {
      let cs : Array[@seq.ArenaId[BtNode]] = []
      for k in kids {
        cs.push(build_xml_node(arena, k))
      }
      arena.alloc(BtNode::ReactiveSequence(cs))
    }
    "Selector" | "Fallback" => {
      let cs : Array[@seq.ArenaId[BtNode]] = []
      for k in kids {
        cs.push(build_xml_node(arena, k))
      }
      arena.alloc(BtNode::Selector(cs))
    }
    "FallbackStar" | "FallbackWithMemory" => {
      let cs : Array[@seq.ArenaId[BtNode]] = []
      for k in kids {
        cs.push(build_xml_node(arena, k))
      }
      arena.alloc(BtNode::FallbackStar(cs))
    }
    "ReactiveFallback" => {
      let cs : Array[@seq.ArenaId[BtNode]] = []
      for k in kids {
        cs.push(build_xml_node(arena, k))
      }
      arena.alloc(BtNode::ReactiveFallback(cs))
    }
    "Parallel" => {
      let cs : Array[@seq.ArenaId[BtNode]] = []
      for k in kids {
        cs.push(build_xml_node(arena, k))
      }
      let th = parse_int_attr(el, "success_count", cs.length())
      arena.alloc(BtNode::Parallel(children=cs, success_threshold=th))
    }
    "Inverter" => {
      if kids.length() == 0 {
        raise EmptyTree
      }
      arena.alloc(BtNode::Inverter(build_xml_node(arena, kids[0])))
    }
    "Repeat" => {
      if kids.length() == 0 {
        raise EmptyTree
      }
      let times = parse_int_attr(el, "num_cycles", 1)
      arena.alloc(BtNode::Repeat(child=build_xml_node(arena, kids[0]), times~))
    }
    "Retry" | "RetryUntilSuccessful" => {
      if kids.length() == 0 {
        raise EmptyTree
      }
      let max_tries = parse_int_attr(el, "num_attempts", 2)
      arena.alloc(
        BtNode::Retry(child=build_xml_node(arena, kids[0]), max_tries~),
      )
    }
    "Timeout" => {
      if kids.length() == 0 {
        raise EmptyTree
      }
      let secs = parse_double_attr(el, "sec", 1.0)
      arena.alloc(BtNode::Timeout(child=build_xml_node(arena, kids[0]), secs~))
    }
    "Cooldown" => {
      if kids.length() == 0 {
        raise EmptyTree
      }
      let secs = parse_double_attr(el, "sec", 1.0)
      arena.alloc(BtNode::Cooldown(child=build_xml_node(arena, kids[0]), secs~))
    }
    "IfThenElse" => {
      if kids.length() < 3 {
        raise EmptyTree
      }
      arena.alloc(
        BtNode::IfThenElse(
          cond=build_xml_node(arena, kids[0]),
          then_id=build_xml_node(arena, kids[1]),
          else_id=build_xml_node(arena, kids[2]),
        ),
      )
    }
    "WhileDoElse" => {
      if kids.length() < 3 {
        raise EmptyTree
      }
      arena.alloc(
        BtNode::WhileDoElse(
          cond=build_xml_node(arena, kids[0]),
          then_id=build_xml_node(arena, kids[1]),
          else_id=build_xml_node(arena, kids[2]),
        ),
      )
    }
    "ForceFailure" => {
      if kids.length() == 0 {
        raise EmptyTree
      }
      arena.alloc(BtNode::ForceFailure(build_xml_node(arena, kids[0])))
    }
    "RunOnce" => {
      if kids.length() == 0 {
        raise EmptyTree
      }
      arena.alloc(BtNode::RunOnce(build_xml_node(arena, kids[0])))
    }
    "ForceSuccess" => {
      if kids.length() == 0 {
        raise EmptyTree
      }
      arena.alloc(BtNode::ForceSuccess(build_xml_node(arena, kids[0])))
    }
    "KeepRunningUntilFailure" => {
      if kids.length() == 0 {
        raise EmptyTree
      }
      arena.alloc(BtNode::KeepRunning(build_xml_node(arena, kids[0])))
    }
    "SubTree" => {
      let id = el.attr("ID").unwrap_or("sub")
      let remap : Array[(String, String)] = []
      for attr in el.attrs {
        if attr.0 != "ID" {
          remap.push((attr.0, attr.1))
        }
      }
      arena.alloc(BtNode::SubTree(id~, remap~))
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
/// Supports `Sequence`, `ReactiveSequence`, `Selector`/`Fallback`,
/// `ReactiveFallback`, `Parallel`, `Inverter`, `Repeat`, `Retry`, `Timeout`,
/// `Cooldown`, `ForceSuccess`, `KeepRunningUntilFailure`, `SubTree`,
/// `Condition` and `Action` elements. Raises `XmlParseError` for malformed XML
/// and `EmptyTree` when the document has no tree root.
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

///|
fn write_xml_node(
  buf : StringBuilder,
  arena : @seq.Arena[BtNode],
  id : @seq.ArenaId[BtNode],
) -> Unit {
  match arena.at(id) {
    Sequence(cs) => {
      buf.write_string("<Sequence>")
      for c in cs {
        write_xml_node(buf, arena, c)
      }
      buf.write_string("</Sequence>")
    }
    SequenceStar(cs) => {
      buf.write_string("<SequenceStar>")
      for c in cs {
        write_xml_node(buf, arena, c)
      }
      buf.write_string("</SequenceStar>")
    }
    ReactiveSequence(cs) => {
      buf.write_string("<ReactiveSequence>")
      for c in cs {
        write_xml_node(buf, arena, c)
      }
      buf.write_string("</ReactiveSequence>")
    }
    Selector(cs) => {
      buf.write_string("<Selector>")
      for c in cs {
        write_xml_node(buf, arena, c)
      }
      buf.write_string("</Selector>")
    }
    FallbackStar(cs) => {
      buf.write_string("<FallbackStar>")
      for c in cs {
        write_xml_node(buf, arena, c)
      }
      buf.write_string("</FallbackStar>")
    }
    ReactiveFallback(cs) => {
      buf.write_string("<ReactiveFallback>")
      for c in cs {
        write_xml_node(buf, arena, c)
      }
      buf.write_string("</ReactiveFallback>")
    }
    Parallel(children~, success_threshold~) => {
      buf.write_string("<Parallel success_count=\"")
      buf.write_string(success_threshold.to_string())
      buf.write_string("\">")
      for c in children {
        write_xml_node(buf, arena, c)
      }
      buf.write_string("</Parallel>")
    }
    Inverter(c) => {
      buf.write_string("<Inverter>")
      write_xml_node(buf, arena, c)
      buf.write_string("</Inverter>")
    }
    Repeat(child~, times~) => {
      buf.write_string("<Repeat num_cycles=\"")
      buf.write_string(times.to_string())
      buf.write_string("\">")
      write_xml_node(buf, arena, child)
      buf.write_string("</Repeat>")
    }
    Retry(child~, max_tries~) => {
      buf.write_string("<Retry num_attempts=\"")
      buf.write_string(max_tries.to_string())
      buf.write_string("\">")
      write_xml_node(buf, arena, child)
      buf.write_string("</Retry>")
    }
    Timeout(child~, secs~) => {
      buf.write_string("<Timeout sec=\"")
      buf.write_string(secs.to_string())
      buf.write_string("\">")
      write_xml_node(buf, arena, child)
      buf.write_string("</Timeout>")
    }
    Cooldown(child~, secs~) => {
      buf.write_string("<Cooldown sec=\"")
      buf.write_string(secs.to_string())
      buf.write_string("\">")
      write_xml_node(buf, arena, child)
      buf.write_string("</Cooldown>")
    }
    IfThenElse(cond~, then_id~, else_id~) => {
      buf.write_string("<IfThenElse>")
      write_xml_node(buf, arena, cond)
      write_xml_node(buf, arena, then_id)
      write_xml_node(buf, arena, else_id)
      buf.write_string("</IfThenElse>")
    }
    WhileDoElse(cond~, then_id~, else_id~) => {
      buf.write_string("<WhileDoElse>")
      write_xml_node(buf, arena, cond)
      write_xml_node(buf, arena, then_id)
      write_xml_node(buf, arena, else_id)
      buf.write_string("</WhileDoElse>")
    }
    ForceFailure(c) => {
      buf.write_string("<ForceFailure>")
      write_xml_node(buf, arena, c)
      buf.write_string("</ForceFailure>")
    }
    RunOnce(c) => {
      buf.write_string("<RunOnce>")
      write_xml_node(buf, arena, c)
      buf.write_string("</RunOnce>")
    }
    ForceSuccess(c) => {
      buf.write_string("<ForceSuccess>")
      write_xml_node(buf, arena, c)
      buf.write_string("</ForceSuccess>")
    }
    KeepRunning(c) => {
      buf.write_string("<KeepRunningUntilFailure>")
      write_xml_node(buf, arena, c)
      buf.write_string("</KeepRunningUntilFailure>")
    }
    SubTree(id~, remap~) => {
      buf.write_string("<SubTree ID=\"")
      buf.write_string(id)
      buf.write_string("\"")
      for pair in remap {
        buf.write_string(" ")
        buf.write_string(pair.0)
        buf.write_string("=\"")
        buf.write_string(pair.1)
        buf.write_string("\"")
      }
      buf.write_string("/>")
    }
    Condition(name) => {
      buf.write_string("<Condition ID=\"")
      buf.write_string(name)
      buf.write_string("\"/>")
    }
    Action(name) => {
      buf.write_string("<Action ID=\"")
      buf.write_string(name)
      buf.write_string("\"/>")
    }
  }
}

///|
/// Serializes a `BehaviorTree` to behavior-tree XML format.
pub fn to_bt_xml(tree : BehaviorTree, id~ : String = "Main") -> String {
  let buf = StringBuilder()
  buf.write_string("<root><BehaviorTree ID=\"")
  buf.write_string(id)
  buf.write_string("\">")
  write_xml_node(buf, tree.arena, tree.root)
  buf.write_string("</BehaviorTree></root>")
  buf.to_string()
}
