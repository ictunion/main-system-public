open Vitest

let base = Fixture.decode("member_summary", MemberData.Decode.summary)

let member = (~number=123, ~first=Some("Jan"), ~last=Some("Král")): MemberData.summary => {
  ...base,
  memberNumber: number,
  firstName: first,
  lastName: last,
}

let matches = (query, ~m=member()) => MemberFilter.matches(query)(m)

describe("MemberFilter.matches", () => {
  test("empty or blank query matches everyone", t => {
    t->expect(matches(""))->Expect.toBe(true)
    t->expect(matches("   "))->Expect.toBe(true)
  })

  test("matches member number exactly", t => {
    t->expect(matches("123"))->Expect.toBe(true)
    t->expect(matches("12"))->Expect.toBe(false)
    t->expect(matches("7", ~m=member(~number=17)))->Expect.toBe(false)
    t->expect(matches("7", ~m=member(~number=7)))->Expect.toBe(true)
  })

  test("ignores leading zeros of a padded member number", t => {
    t->expect(matches("0000123"))->Expect.toBe(true)
    t->expect(matches("0000012"))->Expect.toBe(false)
  })

  test("matches first, last and full name, ignoring case and surrounding spaces", t => {
    t->expect(matches("jan"))->Expect.toBe(true)
    t->expect(matches("KRÁL"))->Expect.toBe(true)
    t->expect(matches("  Jan Král "))->Expect.toBe(true)
    t->expect(matches("Novák"))->Expect.toBe(false)
  })

  test("ignores diacritics in both the query and the name", t => {
    t->expect(matches("Kral"))->Expect.toBe(true)
    t->expect(matches("král", ~m=member(~last=Some("Kral"))))->Expect.toBe(true)
    t
    ->expect(matches("zlutoucky kun", ~m=member(~first=Some("Žluťoučký"), ~last=Some("Kůň"))))
    ->Expect.toBe(true)
  })

  test("works for a member without a name", t => {
    let m = member(~first=None, ~last=None)
    t->expect(matches("123", ~m))->Expect.toBe(true)
    t->expect(matches("jan", ~m))->Expect.toBe(false)
  })
})

describe("MemberFilter.Empty", () => {
  let view = query =>
    <MemberFilter.Empty query>
      <p> {React.string("There are no members yet.")} </p>
    </MemberFilter.Empty>

  test("shows the table's own empty message when not filtering", t => {
    t->expect(view("")->Render.text)->Expect.toBe("There are no members yet.")
    t->expect(view("  ")->Render.text)->Expect.toBe("There are no members yet.")
  })

  test("shows a no-match message while filtering", t => {
    t->expect(view("kral")->Render.text)->Expect.toBe("No matching member found")
  })
})

describe("MemberFilter.matchesPerson", () => {
  test("a record without a member number matches names only", t => {
    let matches = query =>
      MemberFilter.matchesPerson(query)(
        ~memberNumber=None,
        ~firstName=Some("Jan"),
        ~lastName=Some("Král"),
      )
    t->expect(matches("kral"))->Expect.toBe(true)
    t->expect(matches("123"))->Expect.toBe(false)
  })
})
