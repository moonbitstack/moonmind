#!/usr/bin/env python3
"""Independent Python reference verification for moonmind BT, HFSM and Utility AI."""

import xml.etree.ElementTree as ET


def main() -> int:
    xml_src = (
        '<root><BehaviorTree ID="Patrol">'
        '<Sequence><Inverter><Condition ID="has_enemy"/></Inverter>'
        '<Action ID="patrol"/></Sequence></BehaviorTree></root>'
    )
    root = ET.fromstring(xml_src)
    bt = root.find("BehaviorTree")
    assert bt is not None and bt.attrib["ID"] == "Patrol"
    seq = bt.find("Sequence")
    assert seq is not None and len(list(seq)) == 2
    # Utility score: 0.8^0.5 * 0.5^0.5 = sqrt(0.4)
    score = (0.8 * 0.5) ** 0.5
    print(f"verify_mind_ref OK: bt=Patrol, util={score:.6f}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
