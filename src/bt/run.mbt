// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// Behavior tree evaluator with reactive preemption, subtree port remapping,
// recursion depth guard, and `BtBrain` adapter.

///|
fn eval_seq(
  arena : @seq.Arena[BtNode],
  cs : Array[@seq.ArenaId[BtNode]],
  k : UInt64,
  site : Int32,
  dt : Double,
  bb : @spec.Blackboard,
  reg : ActionRegistry,
  inst : BtInstance?,
  depth : Int32,
  max_depth : Int32,
) -> @spec.Status raise BtError {
  let start = match inst {
    Some(st) => st.running_child.get(k).unwrap_or(0)
    None => 0
  }
  for i in start..<cs.length() {
    match eval_node(arena, cs[i], site, dt, bb, reg, inst, depth, max_depth) {
      @spec.Status::Success => ()
      @spec.Status::Running => {
        if inst is Some(st) {
          st.running_child[k] = i
        }
        return @spec.Status::Running
      }
      @spec.Status::Failure => {
        if inst is Some(st) {
          st.running_child.remove(k)
        }
        return @spec.Status::Failure
      }
    }
  }
  if inst is Some(st) {
    st.running_child.remove(k)
  }
  @spec.Status::Success
}

///|
fn eval_sel(
  arena : @seq.Arena[BtNode],
  cs : Array[@seq.ArenaId[BtNode]],
  k : UInt64,
  site : Int32,
  dt : Double,
  bb : @spec.Blackboard,
  reg : ActionRegistry,
  inst : BtInstance?,
  depth : Int32,
  max_depth : Int32,
) -> @spec.Status raise BtError {
  let start = match inst {
    Some(st) => st.running_child.get(k).unwrap_or(0)
    None => 0
  }
  for i in start..<cs.length() {
    match eval_node(arena, cs[i], site, dt, bb, reg, inst, depth, max_depth) {
      @spec.Status::Failure => ()
      @spec.Status::Running => {
        if inst is Some(st) {
          st.running_child[k] = i
        }
        return @spec.Status::Running
      }
      @spec.Status::Success => {
        if inst is Some(st) {
          st.running_child.remove(k)
        }
        return @spec.Status::Success
      }
    }
  }
  if inst is Some(st) {
    st.running_child.remove(k)
  }
  @spec.Status::Failure
}

///|
fn eval_node(
  arena : @seq.Arena[BtNode],
  id : @seq.ArenaId[BtNode],
  site : Int32,
  dt : Double,
  bb : @spec.Blackboard,
  reg : ActionRegistry,
  inst : BtInstance?,
  depth : Int32,
  max_depth : Int32,
) -> @spec.Status raise BtError {
  if depth > max_depth {
    raise BtError::RecursionLimit(max_depth)
  }
  let k = node_key(site, id)
  let halt_from = fn(cs : Array[@seq.ArenaId[BtNode]], from : Int32) {
    if inst is Some(st) {
      for j in from..<cs.length() {
        halt_node(arena, cs[j], site, bb, reg, st, depth + 1, max_depth)
      }
    }
  }
  match arena.at(id) {
    Sequence(cs) | SequenceStar(cs) =>
      eval_seq(arena, cs, k, site, dt, bb, reg, inst, depth, max_depth)
    ReactiveSequence(cs) => {
      for i in 0..<cs.length() {
        match
          eval_node(arena, cs[i], site, dt, bb, reg, inst, depth, max_depth) {
          @spec.Status::Success => ()
          other => {
            halt_from(cs, i + 1)
            return other
          }
        }
      }
      @spec.Status::Success
    }
    Selector(cs) | FallbackStar(cs) =>
      eval_sel(arena, cs, k, site, dt, bb, reg, inst, depth, max_depth)
    ReactiveFallback(cs) => {
      for i in 0..<cs.length() {
        match
          eval_node(arena, cs[i], site, dt, bb, reg, inst, depth, max_depth) {
          @spec.Status::Failure => ()
          other => {
            halt_from(cs, i + 1)
            return other
          }
        }
      }
      @spec.Status::Failure
    }
    IfThenElse(cond~, then_id~, else_id~) => {
      let active = match (inst, inst.bind(fn(st) { st.branch_state.get(k) })) {
        (_, Some(0)) => then_id
        (_, Some(_)) => else_id
        _ =>
          match
            eval_node(arena, cond, site, dt, bb, reg, inst, depth, max_depth) {
            @spec.Status::Success => {
              if inst is Some(st) {
                st.branch_state[k] = 0
              }
              then_id
            }
            @spec.Status::Failure => {
              if inst is Some(st) {
                st.branch_state[k] = 1
              }
              else_id
            }
            @spec.Status::Running => return @spec.Status::Running
          }
      }
      let out = eval_node(
        arena, active, site, dt, bb, reg, inst, depth, max_depth,
      )
      if out != @spec.Status::Running && inst is Some(st) {
        st.branch_state.remove(k)
      }
      out
    }
    WhileDoElse(cond~, then_id~, else_id~) =>
      match eval_node(arena, cond, site, dt, bb, reg, inst, depth, max_depth) {
        @spec.Status::Running => @spec.Status::Running
        @spec.Status::Success => {
          if inst is Some(st) {
            halt_node(arena, else_id, site, bb, reg, st, depth + 1, max_depth)
          }
          eval_node(arena, then_id, site, dt, bb, reg, inst, depth, max_depth)
        }
        @spec.Status::Failure => {
          if inst is Some(st) {
            halt_node(arena, then_id, site, bb, reg, st, depth + 1, max_depth)
          }
          eval_node(arena, else_id, site, dt, bb, reg, inst, depth, max_depth)
        }
      }
    Parallel(children~, success_threshold~) => {
      let mut ok = 0
      let mut fail = 0
      let need_fail = children.length() - success_threshold + 1
      for c in children {
        match eval_node(arena, c, site, dt, bb, reg, inst, depth, max_depth) {
          @spec.Status::Success => ok = ok + 1
          @spec.Status::Failure => fail = fail + 1
          @spec.Status::Running => ()
        }
      }
      if ok >= success_threshold {
        halt_from(children, 0)
        @spec.Status::Success
      } else if fail >= need_fail {
        halt_from(children, 0)
        @spec.Status::Failure
      } else {
        @spec.Status::Running
      }
    }
    Inverter(c) =>
      match eval_node(arena, c, site, dt, bb, reg, inst, depth, max_depth) {
        @spec.Status::Success => @spec.Status::Failure
        @spec.Status::Failure => @spec.Status::Success
        @spec.Status::Running => @spec.Status::Running
      }
    Repeat(child~, times~) => {
      for _i = 0; _i < times; _i = _i + 1 {
        match
          eval_node(arena, child, site, dt, bb, reg, inst, depth, max_depth) {
          @spec.Status::Success => ()
          other => return other
        }
      }
      @spec.Status::Success
    }
    Retry(child~, max_tries~) => {
      for _i = 0; _i < max_tries; _i = _i + 1 {
        match
          eval_node(arena, child, site, dt, bb, reg, inst, depth, max_depth) {
          @spec.Status::Failure => ()
          other => return other
        }
      }
      @spec.Status::Failure
    }
    Timeout(child~, secs~) => {
      let elapsed = match inst {
        Some(st) => st.timers.get(k).unwrap_or(0.0) + dt
        None => dt
      }
      if elapsed >= secs {
        if inst is Some(st) {
          st.timers.remove(k)
          halt_node(arena, child, site, bb, reg, st, depth + 1, max_depth)
        }
        return @spec.Status::Failure
      }
      match eval_node(arena, child, site, dt, bb, reg, inst, depth, max_depth) {
        @spec.Status::Running => {
          if inst is Some(st) {
            st.timers[k] = elapsed
          }
          @spec.Status::Running
        }
        other => {
          if inst is Some(st) {
            st.timers.remove(k)
          }
          other
        }
      }
    }
    Cooldown(child~, secs~) => {
      if inst is Some(st) {
        let rem = st.timers.get(k).unwrap_or(0.0)
        if rem > 0.0 {
          if rem - dt > 0.0 {
            st.timers[k] = rem - dt
            return @spec.Status::Failure
          }
          st.timers.remove(k)
        }
      }
      let out = eval_node(
        arena, child, site, dt, bb, reg, inst, depth, max_depth,
      )
      if out != @spec.Status::Running && inst is Some(st) {
        st.timers[k] = secs
      }
      out
    }
    ForceSuccess(c) =>
      match eval_node(arena, c, site, dt, bb, reg, inst, depth, max_depth) {
        @spec.Status::Running => @spec.Status::Running
        _ => @spec.Status::Success
      }
    ForceFailure(c) =>
      match eval_node(arena, c, site, dt, bb, reg, inst, depth, max_depth) {
        @spec.Status::Running => @spec.Status::Running
        _ => @spec.Status::Failure
      }
    KeepRunning(c) =>
      match eval_node(arena, c, site, dt, bb, reg, inst, depth, max_depth) {
        @spec.Status::Failure => @spec.Status::Failure
        _ => @spec.Status::Running
      }
    RunOnce(c) => {
      if inst is Some(st) && st.run_once.get(k) is Some(cached) {
        return cached
      }
      let out = eval_node(arena, c, site, dt, bb, reg, inst, depth, max_depth)
      if out != @spec.Status::Running && inst is Some(st) {
        st.run_once[k] = out
      }
      out
    }
    SubTree(id=sub_id, remap~) =>
      match reg.subtrees.get(sub_id) {
        Some(sub) => {
          let sub_bb = if remap.is_empty() {
            bb
          } else {
            let local_bb = @spec.Blackboard::with_parent(bb)
            for pair in remap {
              if bb.get(pair.1) is Some(v) {
                local_bb.set(pair.0, v)
              }
            }
            local_bb
          }
          let sub_site = match inst {
            Some(st) => st.site_for(k)
            None => site + 1
          }
          let out = eval_node(
            sub.arena,
            sub.root,
            sub_site,
            dt,
            sub_bb,
            reg,
            inst,
            depth + 1,
            max_depth,
          )
          if !remap.is_empty() {
            for pair in remap {
              if sub_bb.entries.get(pair.0) is Some(v) {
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
      let out = match reg.actions.get(name) {
        Some(f) => f(dt, bb)
        None => @spec.Status::Failure
      }
      if inst is Some(st) {
        match out {
          @spec.Status::Running => st.running_leaves[k] = name
          _ => st.running_leaves.remove(k)
        }
      }
      out
    }
  }
}
