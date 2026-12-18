///|
/// One state of a hierarchical state machine.
///
/// A state with `parent = Some(p)` inherits transitions declared on `p`: when
/// an event matches nothing on the active state, dispatch walks up the parent
/// chain until a guarded transition fires.
#derive(Eq, Debug)
pub struct StateDef {
  id : Int32
  name : String
  parent : Int32?
}

///|
/// A named, optionally guarded transition between two states.
pub struct Transition {
  from : Int32
  event : String
  to : Int32
  guard_fn : (@spec.Blackboard) -> Bool
}

///|
/// Hierarchical finite state machine with an active state, a parent tree and
/// a dispatch history.
///
/// The initial state defaults to id `0`, which is also the first state added
/// by `add_state`.
pub struct Hfsm {
  states : Array[StateDef]
  transitions : Array[Transition]
  mut current : Int32
  history : Array[Int32]
}

///|
/// Creates a state machine whose active state is `initial`.
pub fn Hfsm::new(initial~ : Int32 = 0) -> Hfsm {
  { states: [], transitions: [], current: initial, history: [initial], }
}

///|
/// Adds a state named `name` and returns its numeric id.
///
/// Pass `parent=Some(id)` to make the state inherit transitions from another
/// state. The first state added gets id `0`.
pub fn Hfsm::add_state(self : Hfsm, name : String, parent? : Int32) -> Int32 {
  let id = self.states.length()
  self.states.push({ id, name, parent, })
  id
}

///|
/// Declares a transition from state id `from` to state id `to` on `event`.
///
/// The optional `guard_fn` predicate receives the blackboard and must return
/// `true` for the transition to fire; it defaults to always allowing the move.
pub fn Hfsm::add_transition(
  self : Hfsm,
  from : Int32,
  event : String,
  to : Int32,
  guard_fn~ : (@spec.Blackboard) -> Bool = fn(_) { true },
) -> Unit {
  self.transitions.push({ from, event, to, guard_fn, })
}

///|
/// Returns the id of the currently active state.
pub fn Hfsm::current_state(self : Hfsm) -> Int32 {
  self.current
}

///|
/// Dispatches `event` from the active state, bubbling up its parent chain.
///
/// Returns `true` and updates the active state when a guarded transition fires;
/// returns `false` and leaves the machine unchanged otherwise.
pub fn Hfsm::dispatch(
  self : Hfsm,
  event : String,
  bb : @spec.Blackboard,
) -> Bool {
  let mut cursor : Int32? = Some(self.current)
  while cursor is Some(st) {
    for tr in self.transitions {
      if tr.from == st && tr.event == event && (tr.guard_fn)(bb) {
        self.current = tr.to
        self.history.push(tr.to)
        return true
      }
    }
    if st >= 0 && st < self.states.length() {
      cursor = self.states[st].parent
    } else {
      cursor = None
    }
  }
  false
}
