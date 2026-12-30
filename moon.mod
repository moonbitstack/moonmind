name = "moonbitstack/moonmind"

version = "0.3.0"

readme = "README.md"

repository = "https://github.com/moonbitstack/moonmind"

license = "Apache-2.0"

keywords = [
  "behavior-tree",
  "behavior-tree-xml",
  "hfsm",
  "hierarchical-state-machine",
  "state-machine",
  "utility-ai",
  "utility-scoring",
  "goap",
  "htn",
  "mcts",
  "alpha-beta",
  "influence-map",
  "planning",
  "decision-engine",
  "decision-making",
  "ai",
  "npc",
  "game-ai",
  "agent",
  "brain",
  "robotics",
]

description = "Per-frame low-latency decision AI: Arena behavior trees with BehaviorTree.CPP v4 XML loader, StateSmith-style HFSM, utility AI, GOAP, HTN, influence maps, MCTS/Alpha-Beta, and async Brain polling slot."

source = "src"

import {
  "moonbitstack/moonknob@0.5.1",
  "moonbitstack/moonrand@0.5.0",
  "moonbitstack/moonstl@0.8.1",
  "moonbitstack/moonxml@0.4.1",
}
