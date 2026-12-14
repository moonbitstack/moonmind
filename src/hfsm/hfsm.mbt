///|
#derive(Eq, Debug)
pub struct StateDef {
  id : Int32
  name : String
  parent : Int32?
}

///|
pub struct Transition {
  from : Int32
  event : String
  to : Int32
  guard_fn : (@spec.Blackboard) -> Bool
}

///|
pub struct Hfsm {
  states : Array[StateDef]
  transitions : Array[Transition]
  mut current : Int32
  history : Array[Int32]
}

///|
pub fn Hfsm::new(initial~ : Int32 = 0) -> Hfsm {
  { states: [], transitions: [], current: initial, history: [initial], }
}

///|
pub fn Hfsm::add_state(
  self : Hfsm,
  name : String,
  parent~ : Int32? = None,
) -> Int32 {
  let id = self.states.length()
  self.states.push({ id, name, parent, })
  id
}

///|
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
pub fn Hfsm::current_state(self : Hfsm) -> Int32 {
  self.current
}

///|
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
