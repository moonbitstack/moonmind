///|
/// Minimal JSON string and number helpers for the browser glue. The module
/// intentionally keeps its payloads tiny: each export returns one JSON object
/// that the page parses and renders.

///|
fn json_escape(s : String) -> String {
  let buf = StringBuilder()
  for c in s.to_array() {
    match c {
      '"' => buf.write_string("\\\"")
      '\\' => buf.write_string("\\\\")
      '\n' => buf.write_string("\\n")
      '\r' => buf.write_string("\\r")
      '\t' => buf.write_string("\\t")
      _ => buf.write_char(c)
    }
  }
  buf.to_string()
}

///|
fn json_str(s : String) -> String {
  "\"" + json_escape(s) + "\""
}

///|
fn json_num(x : Double) -> String {
  let rounded = (x * 1000000.0).round() / 1000000.0
  rounded.to_string()
}

///|
fn clamp01(x : Double) -> Double {
  if x < 0.0 {
    0.0
  } else if x > 1.0 {
    1.0
  } else {
    x
  }
}

///|
fn json_number_array(values : Array[Double]) -> String {
  let parts : Array[String] = []
  for v in values {
    parts.push(json_num(v))
  }
  "[" + parts.join(",") + "]"
}

///|
fn json_string_array(values : Array[String]) -> String {
  let parts : Array[String] = []
  for v in values {
    parts.push(json_str(v))
  }
  "[" + parts.join(",") + "]"
}
