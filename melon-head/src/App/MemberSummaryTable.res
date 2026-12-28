open Data

let viewPaddedNumber = View.paddedNumber

let viewNote = (r: MemberData.summary, onNoteClick: (Uuid.t, option<string>) => unit) => {
  let text = switch r.note {
  | Some(n) if n !== "" => n
  | _ => "Add note"
  }
  <a onClick={_ => onNoteClick(r.id, r.note)}> {React.string(text)} </a>
}

/* One entry per column a caller may want to show, in the order they want it
   shown. `Custom` is the escape hatch for a page-specific column (e.g. the
   missed-dues count on the Missing Dues page) that doesn't belong in this
   shared list. */
type column =
  | Id
  | MemberNumber
  | FirstName
  | LastName
  | Note
  | LastCompany
  | City
  | Email
  | Phone
  | CreatedOn
  | LeftOn
  | Custom(DataTable.column<MemberData.summary>)

/* What most member listings show, in order. Callers with page-specific needs
 (extra columns, a different set) build their own array instead. */
let defaultColumns: array<column> = [
  Id,
  MemberNumber,
  FirstName,
  LastName,
  Note,
  LastCompany,
  City,
  CreatedOn,
]

// Every built-in column; those a caller doesn't list are offered hidden in the column picker.
let allBuiltInColumns: array<column> = [
  Id,
  MemberNumber,
  FirstName,
  LastName,
  Note,
  LastCompany,
  City,
  Email,
  Phone,
  CreatedOn,
  LeftOn,
]

// The most recent company, as shown in the Last Company column.
let lastCompanyOf = (r: MemberData.summary): option<string> =>
  r.companyNames->Array.get(0)->Option.flatMap(a => a)

/* Column visibility is stored per browser under one key for every member
 table, so a column hidden on one page stays hidden on the others.
 `sortParam` keeps the sort in the URL (see DataTable).

 Built-in columns sort in the table (DataTable `compare`); a Custom column
 carries its own `compare`. */
@react.component
let make = (
  ~data: Api.webData<array<MemberData.summary>>,
  ~columns: array<column>,
  ~onNoteClick: option<(Uuid.t, option<string>) => unit>=?,
  ~toolbar: option<React.element>=?,
  ~sortParam: option<string>=?,
  ~sortedRowsRef: option<React.ref<array<MemberData.summary>>>=?,
  ~children=React.null,
) => {
  let toColumn = (c: column): option<DataTable.column<MemberData.summary>> =>
    switch c {
    | Id =>
      Some({
        id: "id",
        name: "ID",
        minMax: ("100px", "1fr"),
        view: r => <Link.Uuid uuid={r.id} toPath={uuid => "/members/" ++ uuid} />,
        compare: DataTable.byString((r: MemberData.summary) => Some(Uuid.toString(r.id))),
      })
    | MemberNumber =>
      Some({
        id: "memberNumber",
        name: "Member Number",
        minMax: ("200px", "1fr"),
        view: r => viewPaddedNumber(r.memberNumber, ~isRepresentative=r.isRepresentative, ()),
        compare: DataTable.byInt((r: MemberData.summary) => r.memberNumber),
      })
    | FirstName =>
      Some({
        id: "firstName",
        name: "First Name",
        minMax: ("150px", "2fr"),
        view: r => r.firstName->View.option(React.string),
        compare: DataTable.byString((r: MemberData.summary) => r.firstName),
      })
    | LastName =>
      Some({
        id: "lastName",
        name: "Last Name",
        minMax: ("150px", "2fr"),
        view: r => r.lastName->View.option(React.string),
        compare: DataTable.byString((r: MemberData.summary) => r.lastName),
      })
    | Note =>
      onNoteClick->Option.map((handler): DataTable.column<MemberData.summary> => {
        id: "note",
        name: "Note",
        minMax: ("250px", "10fr"),
        view: r => viewNote(r, handler),
        compare: DataTable.byString((r: MemberData.summary) =>
          r.note->Option.flatMap(n => n == "" ? None : Some(n))
        ),
      })
    | LastCompany =>
      Some({
        id: "lastCompany",
        name: "Last Company",
        minMax: ("220px", "2fr"),
        view: r => r->lastCompanyOf->View.option(React.string),
        compare: DataTable.byString(lastCompanyOf),
      })
    | City =>
      Some({
        id: "city",
        name: "City",
        minMax: ("250px", "1fr"),
        view: r => r.city->View.option(React.string),
        compare: DataTable.byString((r: MemberData.summary) => r.city),
      })
    | Email =>
      Some({
        id: "email",
        name: "Email",
        minMax: ("250px", "3fr"),
        view: r => r.email->View.option(e => React.string(Data.Email.toString(e))),
        compare: DataTable.byString((r: MemberData.summary) =>
          r.email->Option.map(Data.Email.toString)
        ),
      })
    | Phone =>
      Some({
        id: "phone",
        name: "Phone",
        minMax: ("180px", "2fr"),
        view: r => r.phoneNumber->View.option(p => React.string(Data.PhoneNumber.toString(p))),
        compare: DataTable.byString((r: MemberData.summary) =>
          r.phoneNumber->Option.map(Data.PhoneNumber.toString)
        ),
      })
    | CreatedOn =>
      Some({
        id: "createdOn",
        name: "Created On",
        minMax: ("150px", "1fr"),
        view: r => React.string(r.createdAt->Date.toLocaleDateString),
        compare: DataTable.byDate((r: MemberData.summary) => Some(r.createdAt)),
      })
    | LeftOn =>
      Some({
        id: "leftOn",
        name: "Left On",
        minMax: ("150px", "1fr"),
        view: r => r.leftAt->View.option(d => React.string(d->Date.toLocaleDateString)),
        compare: DataTable.byDate((r: MemberData.summary) => r.leftAt),
      })
    | Custom(col) => Some(col)
    }

  // Custom never matches, so `==` never compares the functions inside one.
  let listed = (c: column) =>
    columns->Array.some(x =>
      switch x {
      | Custom(_) => false
      | _ => x == c
      }
    )

  let resolvedColumns = Array.concat(
    columns->Array.filterMap(toColumn),
    allBuiltInColumns
    ->Array.filter(c => !listed(c))
    ->Array.filterMap(c => toColumn(c)->Option.map(col => {...col, hidden: true})),
  )

  <DataTable
    data
    columns=resolvedColumns
    rowKey={r => Uuid.toString(r.id)}
    ?toolbar
    configurable=true
    storageKey="members"
    ?sortParam
    ?sortedRowsRef
  >
    children
  </DataTable>
}
