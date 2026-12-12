open Vitest

let edit = MemberData.editOf(Fixture.decode("member_detail", MemberData.Decode.detail))
let today = Date.fromString("2026-12-09T12:00:00")
let texts = SharedTexts.en.editForm

describe("MemberData.Encode.edit", () => {
  test("sends every edited field, never the note", t => {
    t
    ->expect(MemberData.Encode.edit(edit)->JSON.stringify)
    ->Expect.toBe(`{"first_name":"Jana","last_name":"Nováková","date_of_birth":"1990-04-12","email":"jana@example.com","phone_number":"+420777123456","address":"Ulice 1","city":"Praha","postal_code":"11000","language":"cs"}`)
  })

  test("a blank field clears the value", t => {
    let json = MemberData.Encode.edit({...edit, city: "", dateOfBirth: None})->JSON.stringify
    t->expect(json->String.includes(`"city":null`))->Expect.toBe(true)
    t->expect(json->String.includes(`"date_of_birth":null`))->Expect.toBe(true)
  })
})

describe("MemberEditForm.validate", () => {
  test("accepts the member as loaded", t => {
    t->expect(MemberEditForm.validate(edit, ~today, ~texts))->Expect.toBe(None)
  })

  test("refuses what Orca would refuse", t => {
    let refused = [
      {...edit, email: "not-an-email"},
      {...edit, email: ""},
      {...edit, language: ""},
      {...edit, language: "cz"},
      {...edit, dateOfBirth: Some(Date.fromString("2027-01-01"))},
    ]
    refused->Array.forEach(
      e => t->expect(MemberEditForm.validate(e, ~today, ~texts)->Option.isSome)->Expect.toBe(true),
    )
  })
})

describe("MemberData.normalizeEmail", () => {
  test("compares emails the way Orca stores them", t => {
    t->expect(MemberData.normalizeEmail(" Jana@Example.com "))->Expect.toBe("jana@example.com")
  })
})

describe("MemberEditForm.editLayout", () => {
  let detail = Fixture.decode("member_detail", MemberData.Decode.detail)
  let editable = ["language", "firstName", "email"]
  let editorFor = (~id, ~label) =>
    editable->Array.includes(id) ? Some(_ => <input value=label />) : None
  let edited = MemberEditForm.editLayout(~layout=MemberDetail.layout, ~detail, ~editorFor)
  let shape = (type a, layout: DataGrid.t<a>) =>
    layout->Array.map(row => (row.label, row.cells->Array.map(c => (c.label, c.minmax))))

  test("keeps the rows, cells and widths of the read-only view", t => {
    t->expect(shape(edited))->Expect.toEqual(shape(MemberDetail.layout))
  })

  test("cells without an editor show the read-only view", t => {
    let cell = (type a, layout: DataGrid.t<a>, label) =>
      layout->Array.flatMap(row => row.cells)->Array.find(c => c.label == label)->Option.getOrThrow
    let readNote = cell(MemberDetail.layout, "Note").view(detail)->Render.markup
    let editNote = cell(edited, "Note").view(edit)->Render.markup
    t->expect(editNote)->Expect.toBe(readNote)
  })

  test("editors land in the cells by id, not by label", t => {
    let email =
      edited
      ->Array.flatMap(row => row.cells)
      ->Array.find(c => c.id == Some("email"))
      ->Option.getOrThrow
    t->expect(email.view(edit)->Render.markup->String.includes("<input"))->Expect.toBe(true)
  })
})

describe("MemberEditForm errors point at a field", () => {
  test("client validation names the field it refuses", t => {
    let field = e => MemberEditForm.validate(e, ~today, ~texts)->Option.map(((field, _)) => field)
    t->expect(field({...edit, email: "nope"}))->Expect.toEqual(Some("email"))
    t->expect(field({...edit, language: "cz"}))->Expect.toEqual(Some("language"))
    t
    ->expect(field({...edit, dateOfBirth: Some(Date.fromString("2027-01-01"))}))
    ->Expect.toEqual(Some("dateOfBirth"))
  })

  test("a conflict from Orca is about the email", t => {
    let conflict = Api.ApiError({code: 409, reason: "Conflict", description: "taken"})
    t->expect(MemberEditForm.serverErrorField(conflict))->Expect.toEqual(Some("email"))
    t->expect(MemberEditForm.serverErrorField(Api.NetworkError))->Expect.toEqual(None)
  })
})

describe("Api.mapDecodingError", () => {
  test("turns Orca's 422 body into a readable error", t => {
    let body = JSON.parseOrThrow(`{"code":422,"message":"Unprocessable Entity","errors":{"email":[{"code":"email"}]}}`)
    let res: result<unit, Api.error> = Api.mapDecodingError(Error("bad"), body)
    t
    ->expect(res)
    ->Expect.toEqual(
      Error(
        ApiError({
          code: 422,
          reason: "Unprocessable Entity",
          description: "Orca refused the value of: email",
        }),
      ),
    )
  })
})

describe("MemberData.historyChanges", () => {
  let detail = Fixture.decode("member_detail", MemberData.Decode.detail)
  let entry = Fixture.decode("member_history", MemberData.Decode.historyEntry)
  let changes = entries =>
    MemberData.historyChanges(entries, ~current=detail)->Array.map(((_, changes)) => changes)

  test("the newest entry is compared with the member as it is now", t => {
    let older = {...entry, before: {...edit, email: "jana.old@example.com", city: ""}}
    t
    ->expect(changes([older]))
    ->Expect.toEqual([
      [("Email", "jana.old@example.com", "jana@example.com"), ("City", "", "Praha")],
    ])
  })

  test("an older entry is compared with the next newer one", t => {
    let newer = {...entry, before: {...edit, phoneNumber: ""}}
    let older = {...entry, before: {...edit, phoneNumber: "+420111222333"}}
    t
    ->expect(changes([newer, older]))
    ->Expect.toEqual([
      [("Phone Number", "", "+420777123456")],
      [("Phone Number", "+420111222333", "")],
    ])
  })

  test("an entry with no visible change is left out", t => {
    let blankToNull = {...entry, before: edit}
    t->expect(changes([blankToNull]))->Expect.toEqual([])
  })
})
