open Vitest

let base = Fixture.decode("member_summary", MemberData.Decode.summary)

let member = (~number, ~first): MemberData.summary => {
  ...base,
  memberNumber: number,
  firstName: first,
}

describe("DataTable.byString", () => {
  test("sorts by locale, missing values last", t => {
    let rows = [
      member(~number=1, ~first=None),
      member(~number=2, ~first=Some("Šimon")),
      member(~number=3, ~first=Some("Adam")),
    ]
    let sorted = rows->Array.toSorted(DataTable.byString((r: MemberData.summary) => r.firstName))
    t->expect(sorted->Array.map(r => r.memberNumber))->Expect.toEqual([3, 2, 1])
  })
})

describe("MemberSummaryTable columns", () => {
  test("unlisted built-in columns are hidden but offered in the column picker", t => {
    let html = Render.markup(
      <MemberSummaryTable
        data=RemoteData.Success([member(~number=1, ~first=Some("Jan"))])
        columns=[MemberNumber, FirstName]
      />,
    )
    t->expect(html->String.includes(">First Name</button>"))->Expect.toBe(true)
    t->expect(html->String.includes(">Email</button>"))->Expect.toBe(false)
    t->expect(html->String.includes("/>Email</label>"))->Expect.toBe(true)
  })
})

describe("DataTable saved state", () => {
  let column = (~id, ~compare=?): DataTable.column<int> => {
    id,
    name: id,
    minMax: ("1px", "1fr"),
    view: _ => React.null,
    ?compare,
  }
  let byValue = (a, b) => Int.toFloat(a - b)
  let resolved = (columns, requested) =>
    DataTable.resolveSort(columns, requested)->Option.map(((id, _, direction)) => (id, direction))

  test("URL sort round-trips through `id` / `-id`", t => {
    t->expect(DataTable.parseSort("lastName"))->Expect.toEqual(("lastName", DataTable.Asc))
    t->expect(DataTable.parseSort("-lastName"))->Expect.toEqual(("lastName", DataTable.Desc))
    t->expect(DataTable.showSort(("lastName", DataTable.Desc)))->Expect.toBe("-lastName")
  })

  test("a sort on an unknown, hidden or unsortable column is ignored", t => {
    let visible = [column(~id="number", ~compare=byValue), column(~id="label")]
    t
    ->expect(resolved(visible, Some(("number", DataTable.Desc))))
    ->Expect.toEqual(Some(("number", DataTable.Desc)))
    t->expect(resolved(visible, Some(("label", DataTable.Asc))))->Expect.toEqual(None)
    // `phone` stands for a column the user hid: it isn't among the visible ones.
    t->expect(resolved(visible, Some(("phone", DataTable.Asc))))->Expect.toEqual(None)
  })

  test("unreadable stored columns count as no choice made", t => {
    // No localStorage under node, so getItem throws.
    t->expect(DataTable.StoredColumns.load("members")->Dict.toArray)->Expect.toEqual([])
  })
})
