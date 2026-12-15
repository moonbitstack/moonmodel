///|
fn main {
  let event = @moonmodel.Model::new("Event", [
    @moonmodel.Field::new(
      "id",
      Text,
      check=@moonmodel.Check::new(format="uuid"),
    ),
    @moonmodel.Field::new("at", Stamp),
    @moonmodel.Field::new(
      "amount",
      Text,
      check=@moonmodel.Check::new(pattern="^-?[0-9]+(\\.[0-9]+)?$"),
    ),
  ])

  println(@json.of(event, title=false).stringify(indent=2))

  let uuid_ok = @verify.check_uuid("550e8400-e29b-41d4-a716-446655440000")
  let ts_ok = @verify.check_timestamp("2026-12-15T01:00:00Z")
  let dec_ok = @verify.check_decimal("1234.5678")
  println("uuid_ok=\{uuid_ok} ts_ok=\{ts_ok} dec_ok=\{dec_ok}")

  try {
    let checker = @verify.schema(event)
    let payload : Json = {
      "id": "550e8400-e29b-41d4-a716-446655440000",
      "at": "2026-12-15T01:00:00Z",
      "amount": "1234.5678",
    }
    println("valid=\{checker.valid(payload)}")
  } catch {
    err => println("verify error: \{err}")
  }
}
