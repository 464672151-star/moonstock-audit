///|
fn open(sku : String, location : String, qty : String) -> Opening {
  { sku, location, quantity: qty, threshold: "5", target: "20", }
}

///|
fn movement(
  id : String,
  day : Int32,
  sequence : Int32,
  kind : String,
  from : String,
  to : String,
  qty : String,
) -> Movement {
  { id, day, sequence, sku: "A", kind, from, to, quantity: qty, }
}

///|
fn run(ms : Array[Movement]) -> Report {
  audit({
    as_of: 20261231,
    opening: [open("A", "East", "12"), open("A", "West", "3")],
    movements: ms,
  })
}

///|
test "chronology and transfer preservation" {
  let r = run([
    movement("issue", 20261230, 2, "issue", "West", "", "7"),
    movement("transfer", 20261230, 1, "transfer", "East", "West", "8"),
  ])
  inspect(r.balances[0].quantity, content="4")
  inspect(r.balances[1].quantity, content="4")
  inspect(r.applied, content="2")
  inspect(r.balances[0].reorder, content="16")
}

///|
test "negative stock prohibited" {
  let r = run([movement("x", 20261231, 0, "issue", "East", "", "13")])
  inspect(r.applied, content="0")
  inspect(r.balances[0].quantity, content="12")
  inspect(r.events[0].status, content="rejected")
}

///|
test "atomic transfer rejects unknown target" {
  let r = run([movement("x", 20261231, 0, "transfer", "East", "Other", "4")])
  inspect(r.balances[0].quantity, content="12")
  inspect(r.applied, content="0")
}

///|
test "duplicate opening fails closed" {
  let r = audit({
    as_of: 20261231,
    opening: [open("A", "East", "12"), open("A", "East", "3")],
    movements: [],
  })
  inspect(r.fatal.length(), content="1")
  inspect(r.balances.length(), content="0")
}

///|
test "receipt and exact duplicate" {
  let m = movement("x", 20261231, 0, "receive", "", "East", "2")
  let r = run([m, m])
  inspect(r.applied, content="1")
  inspect(r.duplicate_rows, content="1")
  inspect(r.balances[0].quantity, content="14")
}

///|
test "conflicting variants and duplicate counts independent of input order" {
  let a = movement("x", 20261230, 1, "receive", "", "East", "2")
  let b = movement("x", 20261231, 0, "receive", "", "East", "3")
  let r = run([a, b, b])
  let s = run([b, a, b])
  inspect(
    @json.to_json(r).stringify() == @json.to_json(s).stringify(),
    content="true",
  )
  inspect(r.duplicate_rows, content="1")
  inspect(r.applied, content="0")
  inspect(r.events[0].day, content="20261230")
}

///|
test "future events excluded from snapshot" {
  let a = movement("x", 20261231, 1, "receive", "", "East", "2")
  let b = movement("x", 20270101, 0, "receive", "", "East", "3")
  let r = run([a, b])
  inspect(r.future_rows, content="1")
  inspect(r.balances[0].quantity, content="14")
}

///|
test "cycle count is observation, not an adjustment" {
  let r = run([movement("x", 20261231, 0, "count", "East", "", "10")])
  inspect(r.counts[0].variance, content="-2")
  inspect(r.balances[0].quantity, content="12")
  inspect(r.applied, content="0")
}

///|
test "zero count valid" {
  let r = run([movement("x", 20261231, 0, "count", "East", "", "0")])
  inspect(r.counts[0].variance, content="-12")
}

///|
test "overflow receipt and transfer leave stock intact" {
  let r = audit({
    as_of: 20261231,
    opening: [open("A", "East", "9223372036854775807"), open("A", "West", "3")],
    movements: [
      movement("x", 20261231, 0, "receive", "", "East", "1"),
      movement("y", 20261231, 1, "transfer", "West", "East", "1"),
    ],
  })
  inspect(r.applied, content="0")
  inspect(r.balances[0].quantity, content="9223372036854775807")
  inspect(r.balances[1].quantity, content="3")
}

///|
test "exact large integer above JS safe range" {
  let r = audit({
    as_of: 20261231,
    opening: [open("A", "East", "9007199254740993")],
    movements: [movement("x", 20261231, 0, "issue", "East", "", "2")],
  })
  inspect(r.balances[0].quantity, content="9007199254740991")
}

///|
test "invalid decimals and integer overflow" {
  let r = run(
    ["-1", "1.5", "+2", "9223372036854775808", "", " 3", "0"].map(fn(q) {
      movement("q" + q, 20261231, 0, "receive", "", "East", q)
    }),
  )
  inspect(r.applied, content="0")
  inspect(r.events.length(), content="7")
}

///|
test "real calendar validation" {
  inspect(valid_day(20240229), content="true")
  inspect(valid_day(20260229), content="false")
  inspect(valid_day(19000229), content="false")
  inspect(valid_day(20000229), content="true")
  inspect(valid_day(20260431), content="false")
}

///|
test "same timestamp uses ID tie breaker" {
  let r = run([
    movement("B", 20261231, 0, "issue", "West", "", "7"),
    movement("A", 20261231, 0, "transfer", "East", "West", "5"),
  ])
  inspect(r.applied, content="2")
  inspect(r.balances[1].quantity, content="1")
}

///|
test "same location and wrong endpoints are rejected" {
  let r = run([
    movement("a", 20261231, 0, "transfer", "East", "East", "1"),
    movement("b", 20261231, 1, "issue", "East", "West", "1"),
    movement("c", 20261231, 2, "receive", "East", "West", "1"),
  ])
  inspect(r.applied, content="0")
}

///|
test "wrong calendar/negative sequence rejected; no silent clock coercion" {
  let r = run([
    movement("a", 20260230, 0, "issue", "East", "", "1"),
    movement("b", 20261231, -1, "issue", "East", "", "1"),
  ])
  inspect(r.applied, content="0")
  inspect(r.events.length(), content="2")
}

///|
test "unknown sku and kind rejected" {
  let m = { ..movement("a", 20261231, 0, "issue", "East", "", "1"), sku: "B", }
  let r = run([m, movement("b", 20261231, 1, "magic", "East", "", "1")])
  inspect(r.applied, content="0")
}

///|
test "reorder rule at threshold, target equal threshold" {
  let r = audit({
    as_of: 20261231,
    opening: [
      open("A", "East", "5"),
      { ..open("A", "West", "5"), target: "5", },
    ],
    movements: [],
  })
  inspect(r.balances[0].reorder, content="15")
  inspect(r.balances[1].reorder, content="0")
}

///|
test "JSON schema errors and repeat keys fail closed" {
  inspect(audit_json("bad").contains("Invalid input JSON"), content="true")
  inspect(
    audit_json(
      "{\"opening\":[],\"movements\":[],\"as_of\":20261231,\"as_of\":20270101}",
    ).contains("Invalid input JSON"),
    content="true",
  )
}

///|
test "valid JSON endpoint" {
  let r = audit_json("{\"opening\":[],\"movements\":[],\"as_of\":20261231}")
  inspect(r.contains("\"fatal\":[]"), content="true")
  inspect(r.contains("\"as_of\":20261231"), content="true")
}

///|
test "invalid opening policy and invalid snapshot date" {
  let r = audit({
    as_of: 20261232,
    opening: [{ ..open("A", "East", "5"), threshold: "20", target: "5", }],
    movements: [],
  })
  inspect(r.fatal.length(), content="2")
}

///|
test "tuple keys prevent separator collision" {
  let r = audit({
    as_of: 20261231,
    opening: [open("A|B", "C", "2"), open("A", "B|C", "3")],
    movements: [],
  })
  inspect(r.fatal.length(), content="0")
  inspect(r.balances.length(), content="2")
  inspect(r.balances[0].quantity, content="3")
}
