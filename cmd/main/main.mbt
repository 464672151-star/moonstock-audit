///|
fn main {
  let args = @env.args()
  if args.length() != 2 {
    println("Usage: moon run cmd/main --target native -- '<input JSON>'")
  } else {
    println(@audit.audit_json(args[1]))
  }
}
