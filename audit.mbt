///|
/// All quantities are non-negative whole-unit decimal strings on the wire.
#derive(FromJson, ToJson, Eq)
pub(all) struct Opening {
  sku : String
  location : String
  quantity : String
  threshold : String
  target : String
}

///|
#derive(FromJson, ToJson, Eq, Hash)
pub(all) struct Movement {
  id : String
  day : Int32
  sequence : Int32
  sku : String
  kind : String
  from : String
  to : String
  quantity : String
}

///|
#derive(FromJson, ToJson)
pub(all) struct Input {
  opening : Array[Opening]
  movements : Array[Movement]
  as_of : Int32
}

///|
#derive(ToJson)
pub(all) struct Balance {
  sku : String
  location : String
  quantity : String
  threshold : String
  target : String
  reorder : String
}

///|
#derive(ToJson)
pub(all) struct EventResult {
  id : String
  day : Int32
  sequence : Int32
  status : String
  detail : String
}

///|
#derive(ToJson)
pub(all) struct CountVariance {
  id : String
  sku : String
  location : String
  expected : String
  observed : String
  variance : String
}

///|
#derive(ToJson)
pub(all) struct Report {
  as_of : Int32
  fatal : Array[String]
  balances : Array[Balance]
  events : Array[EventResult]
  counts : Array[CountVariance]
  applied : Int32
  duplicate_rows : Int32
  future_rows : Int32
}

///|
let limit : Int64 = 9223372036854775807L

///|
fn quantity(s : String) -> Int64? {
  if s.length() == 0 || s.length() > 19 {
    return None
  }
  for c in s {
    if c < '0' || c > '9' {
      return None
    }
  }
  Some(@string.parse_int64(s[:])) catch {
    _ => None
  }
}

///|
fn valid_day(d : Int32) -> Bool {
  let y = d / 10000
  let m = d / 100 % 100
  let day = d % 100
  if y < 1900 || y > 9999 || m < 1 || m > 12 || day < 1 {
    return false
  }
  let max = match m {
    2 => if y % 400 == 0 || (y % 4 == 0 && y % 100 != 0) { 29 } else { 28 }
    4 | 6 | 9 | 11 => 30
    _ => 31
  }
  day <= max
}

///|
fn valid_key(s : String) -> Bool {
  s.length() > 0 && s.trim().length() == s.length() && s.length() <= 128
}

///|
fn movement_order(a : Movement, b : Movement) -> Int32 {
  if a.day != b.day {
    a.day.compare(b.day)
  } else if a.sequence != b.sequence {
    a.sequence.compare(b.sequence)
  } else {
    a.id.compare(b.id)
  }
}

///|
fn outcome(m : Movement, status : String, detail : String) -> EventResult {
  { id: m.id, day: m.day, sequence: m.sequence, status, detail, }
}

///|
fn blank(as_of : Int32, fatal : Array[String]) -> Report {
  {
    as_of,
    fatal,
    balances: [],
    events: [],
    counts: [],
    applied: 0,
    duplicate_rows: 0,
    future_rows: 0,
  }
}

///|
pub fn audit(input : Input) -> Report {
  let fatal : Array[String] = []
  if !valid_day(input.as_of) {
    fatal.push("Invalid as_of calendar day")
  }
  let stock : Map[(String, String), Int64] = Map([])
  let rules : Map[(String, String), (Int64, Int64)] = Map([])
  for o in input.opening {
    let key = (o.sku, o.location)
    if !valid_key(o.sku) || !valid_key(o.location) {
      fatal.push("Invalid opening SKU/location")
      continue
    }
    if stock.get(key) is Some(_) {
      fatal.push("Duplicate opening: " + o.sku + " / " + o.location)
      continue
    }
    match (quantity(o.quantity), quantity(o.threshold), quantity(o.target)) {
      (Some(n), Some(low), Some(high)) if high >= low => {
        stock.set(key, n)
        rules.set(key, (low, high))
      }
      _ =>
        fatal.push(
          "Invalid opening quantity or reorder rule: " +
          o.sku +
          " / " +
          o.location,
        )
    }
  }
  if !fatal.is_empty() {
    return blank(input.as_of, fatal)
  }
  let ordered : Array[Movement] = []
  let events : Array[EventResult] = []
  let counts : Array[CountVariance] = []
  let first : Map[String, Movement] = Map([])
  let conflict : Map[String, Bool] = Map([])
  let seen : Map[Movement, Bool] = Map([])
  let mut future_rows = 0
  let mut duplicate_rows = 0
  let mut applied = 0
  for m in input.movements {
    if !valid_day(m.day) || m.sequence < 0 || !valid_key(m.id) {
      events.push(outcome(m, "rejected", "Invalid day, sequence or ID"))
      continue
    }
    if m.day > input.as_of {
      future_rows += 1
      continue
    }
    if seen.get_or_default(m, false) {
      duplicate_rows += 1
      continue
    }
    seen.set(m, true)
    match first.get(m.id) {
      None => first.set(m.id, m)
      Some(old) => {
        conflict.set(m.id, true)
        // Select a stable timestamp for the rejection record.
        if movement_order(m, old) < 0 {
          first.set(m.id, m)
        }
      }
    }
  }
  for _, movement in first {
    ordered.push(movement)
  }
  ordered.sort_by(movement_order)
  for m in ordered {
    if conflict.get_or_default(m.id, false) {
      events.push(
        outcome(
          m, "rejected", "Conflicting payloads for ID; no movement applied",
        ),
      )
      continue
    }
    if !valid_key(m.sku) {
      events.push(outcome(m, "rejected", "Invalid SKU"))
      continue
    }
    let q = match quantity(m.quantity) {
      Some(n) => n
      None => {
        events.push(
          outcome(
            m, "rejected", "Quantity must be a non-negative Int64 decimal string",
          ),
        )
        continue
      }
    }
    if q == 0L && m.kind != "count" {
      events.push(outcome(m, "rejected", "Movement quantity must be positive"))
      continue
    }
    let src = (m.sku, m.from)
    let dst = (m.sku, m.to)
    match m.kind {
      "receive" =>
        match stock.get(dst) {
          Some(n) if m.from == "" && q <= limit - n => {
            stock.set(dst, n + q)
            applied += 1
            events.push(outcome(m, "applied", "Receipt"))
          }
          _ =>
            events.push(
              outcome(
                m, "rejected", "Unknown destination, unexpected source or overflow",
              ),
            )
        }
      "issue" =>
        match stock.get(src) {
          Some(n) if m.to == "" && n >= q => {
            stock.set(src, n - q)
            applied += 1
            events.push(outcome(m, "applied", "Issue"))
          }
          _ =>
            events.push(
              outcome(
                m, "rejected", "Unknown source, unexpected destination or insufficient stock",
              ),
            )
        }
      "transfer" =>
        match (stock.get(src), stock.get(dst)) {
          (Some(a), Some(b)) if m.from != m.to && q <= a && q <= limit - b => {
            stock.set(src, a - q)
            stock.set(dst, b + q)
            applied += 1
            events.push(outcome(m, "applied", "Atomic transfer"))
          }
          _ =>
            events.push(
              outcome(
                m, "rejected", "Invalid transfer endpoints, insufficient stock or overflow",
              ),
            )
        }
      "count" =>
        match stock.get(src) {
          Some(n) if m.to == "" => {
            counts.push({
              id: m.id,
              sku: m.sku,
              location: m.from,
              expected: n.to_string(),
              observed: q.to_string(),
              variance: (q - n).to_string(),
            })
            events.push(
              outcome(m, "observed", "Count recorded; ledger unchanged"),
            )
          }
          _ =>
            events.push(
              outcome(
                m, "rejected", "Unknown count location or unexpected destination",
              ),
            )
        }
      _ => events.push(outcome(m, "rejected", "Unknown movement kind"))
    }
  }
  events.sort_by(fn(a, b) {
    if a.day != b.day {
      a.day.compare(b.day)
    } else if a.sequence != b.sequence {
      a.sequence.compare(b.sequence)
    } else if a.id != b.id {
      a.id.compare(b.id)
    } else if a.status != b.status {
      a.status.compare(b.status)
    } else {
      a.detail.compare(b.detail)
    }
  })
  let keys = stock.keys().collect()
  keys.sort_by(fn(a, b) {
    if a.0 != b.0 {
      a.0.compare(b.0)
    } else {
      a.1.compare(b.1)
    }
  })
  let balances = keys.map(fn(k) {
    let n = stock.get_or_default(k, 0L)
    let (low, high) = rules.get_or_default(k, (0L, 0L))
    let reorder = if n <= low && high > n { high - n } else { 0L }
    {
      sku: k.0,
      location: k.1,
      quantity: n.to_string(),
      threshold: low.to_string(),
      target: high.to_string(),
      reorder: reorder.to_string(),
    }
  })
  {
    as_of: input.as_of,
    fatal,
    balances,
    events,
    counts,
    applied,
    duplicate_rows,
    future_rows,
  }
}

///|
pub fn audit_json(source : String) -> String {
  try {
    let value : Input = @json.from_json(
      @json.parse(source[:], reject_duplicate_keys=true),
    )
    @json.to_json(audit(value)).stringify()
  } catch {
    _ => @json.to_json(blank(0, ["Invalid input JSON or schema"])).stringify()
  }
}
