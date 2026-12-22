// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// Zero-overhead decision trace recorder capturing frame events, node paths,
// state transitions, GOAP planning steps, and blackboard deltas.

///|
/// One recorded decision telemetry event within a frame.
#derive(Eq, Debug)
pub(all) enum TraceEvent {
  /// Activation of a behavior tree node with its outcome.
  Node(path~ : String, status~ : Status)
  /// Hierarchical state machine transition.
  Transition(from~ : Int32, event~ : String, to~ : Int32)
  /// Goal-oriented or hierarchical planner result summary.
  Plan(goal~ : String, steps~ : Array[String])
  /// Blackboard key value update observed during tracing.
  Delta(key~ : String, value~ : BbValue)
}

///|
/// Buffered per-frame decision trace recorder. Disabled by default for zero
/// allocation overhead on hot game or robotics loops.
pub struct DecisionTrace {
  mut enabled : Bool
  mut frame : Int64
  events : Array[(Int64, TraceEvent)]
}

///|
/// Creates a trace recorder (`enabled=false` by default).
pub fn DecisionTrace::new(enabled~ : Bool = false) -> DecisionTrace {
  { enabled, frame: 0L, events: [], }
}

///|
/// Enables or disables event recording.
pub fn DecisionTrace::set_enabled(self : DecisionTrace, on : Bool) -> Unit {
  self.enabled = on
}

///|
/// Returns whether recording is currently active.
pub fn DecisionTrace::is_enabled(self : DecisionTrace) -> Bool {
  self.enabled
}

///|
/// Advances the logical frame counter when recording is enabled.
pub fn DecisionTrace::next_frame(self : DecisionTrace) -> Unit {
  if self.enabled {
    self.frame = self.frame + 1L
  }
}

///|
/// Records an event on the current frame if tracing is enabled.
pub fn DecisionTrace::record(self : DecisionTrace, ev : TraceEvent) -> Unit {
  if self.enabled {
    self.events.push((self.frame, ev))
  }
}

///|
/// Records a blackboard delta and updates the underlying blackboard.
pub fn DecisionTrace::set_tracked(
  self : DecisionTrace,
  bb : Blackboard,
  key : String,
  val : BbValue,
) -> Unit {
  bb.set(key, val)
  if self.enabled {
    self.events.push((self.frame, TraceEvent::Delta(key~, value=val)))
  }
}

///|
/// Total number of recorded events.
pub fn DecisionTrace::len(self : DecisionTrace) -> Int32 {
  self.events.length()
}

///|
/// Returns all recorded events belonging to `frame`.
pub fn DecisionTrace::frame_events(
  self : DecisionTrace,
  frame : Int64,
) -> Array[TraceEvent] {
  let out : Array[TraceEvent] = []
  for entry in self.events {
    if entry.0 == frame {
      out.push(entry.1)
    }
  }
  out
}

///|
/// Clears all buffered events without disabling the recorder.
pub fn DecisionTrace::clear(self : DecisionTrace) -> Unit {
  self.events.clear()
}
