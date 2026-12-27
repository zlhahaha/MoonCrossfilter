// Accumulate as a negative integer, since abs(Int64::min_value) does not
// fit in a signed Int64. Reject excess precision instead of rounding.

///|
fn parse_units(raw : String, scale : Int32) -> Int64? {
  if raw.is_empty() {
    return None
  }
  let negative = raw[0] == '-'
  let mut i = if negative { 1 } else { 0 }
  let mut fraction = false
  let mut decimals = 0
  let mut whole = 0
  let mut result = 0L
  let limit = if negative {
    -9223372036854775808L
  } else {
    -9223372036854775807L
  }
  fn digit(d : Int64) -> Bool {
    if result < limit / 10L {
      return false
    }
    let next = result * 10L
    if next < limit + d {
      return false
    }
    result = next - d
    true
  }
  while i < raw.length() {
    let ch = raw[i]
    i += 1
    if ch == '.' && !fraction {
      fraction = true
      continue
    }
    if ch < '0' || ch > '9' {
      return None
    }
    if fraction {
      decimals += 1
      if decimals > scale {
        return None
      }
    } else {
      whole += 1
    }
    if !digit((ch.to_int() - 48).to_int64()) {
      return None
    }
  }
  if whole == 0 || (fraction && decimals == 0) {
    return None
  }
  for _ in decimals..<scale {
    if !digit(0L) {
      return None
    }
  }
  Some(if negative { result } else { -result })
}

///|
/// Render an exact integer measure as decimal text with its declared scale.
/// No conversion to a floating-point representation occurs.
fn format_units(value : Int64, scale : Int32) -> String {
  let text = value.to_string()
  if scale == 0 {
    return text
  }
  let sign = if value < 0L { "-" } else { "" }
  let digits = text[sign.length():].to_owned()
  let split = digits.length() - scale
  if split > 0 {
    sign + digits[:split].to_owned() + "." + digits[split:].to_owned()
  } else {
    let zeros = String::make(-split, '0')
    sign + "0." + zeros + digits
  }
}
