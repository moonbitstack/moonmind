///|
#derive(Eq, Debug)
pub(all) enum Status {
  Running
  Success
  Failure
}

///|
#derive(Eq, Debug)
pub(all) enum BbValue {
  Bool(Bool)
  Int(Int32)
  Float(Double)
  Str(String)
}

///|
pub struct Blackboard {
  entries : Map[String, BbValue]
}

///|
pub fn Blackboard::new() -> Blackboard {
  { entries: Map([]), }
}

///|
pub fn Blackboard::set(self : Blackboard, key : String, val : BbValue) -> Unit {
  self.entries[key] = val
}

///|
pub fn Blackboard::get(self : Blackboard, key : String) -> BbValue? {
  self.entries.get(key)
}

///|
pub fn Blackboard::get_bool(self : Blackboard, key : String) -> Bool {
  match self.entries.get(key) {
    Some(BbValue::Bool(b)) => b
    _ => false
  }
}

///|
pub fn Blackboard::get_float(
  self : Blackboard,
  key : String,
  default~ : Double = 0.0,
) -> Double {
  match self.entries.get(key) {
    Some(BbValue::Float(f)) => f
    _ => default
  }
}

///|
pub(open) trait Brain {
  fn tick(Self, Double, Blackboard) -> Status
}
