open Data

/* Reduced member table for workplace executive committees (the MyWorkplace
   roster), backed by WorkplaceData.mineMember (the /workplaces/mine/members
   projection). Column choice is stored with the other member tables
   (`members`); search and sort live in the URL. */
@react.component
let make = (~data: Api.webData<array<WorkplaceData.mineMember>>, ~children=React.null) => {
  let columns: array<DataTable.column<WorkplaceData.mineMember>> = [
    {
      id: "id",
      compare: DataTable.byString((r: WorkplaceData.mineMember) => Some(Uuid.toString(r.id))),
      name: "ID",
      minMax: ("100px", "1fr"),
      view: r => <Link.Uuid uuid={r.id} toPath={uuid => "/members/" ++ uuid} />,
    },
    {
      id: "memberNumber",
      compare: DataTable.byInt((r: WorkplaceData.mineMember) => r.memberNumber),
      name: "Member Number",
      minMax: ("200px", "1fr"),
      view: r =>
        MemberSummaryTable.viewPaddedNumber(
          r.memberNumber,
          ~isRepresentative=Some(r.isRepresentative),
          (),
        ),
    },
    {
      id: "firstName",
      compare: DataTable.byString((r: WorkplaceData.mineMember) => r.firstName),
      name: "First Name",
      minMax: ("150px", "1fr"),
      view: r => r.firstName->View.option(React.string),
    },
    {
      id: "lastName",
      compare: DataTable.byString((r: WorkplaceData.mineMember) => r.lastName),
      name: "Last Name",
      minMax: ("150px", "1fr"),
      view: r => r.lastName->View.option(React.string),
    },
    {
      id: "email",
      compare: DataTable.byString((r: WorkplaceData.mineMember) =>
        r.email->Option.map(Email.toString)
      ),
      name: "Email",
      minMax: ("250px", "3fr"),
      view: r => r.email->View.option(e => React.string(Email.toString(e))),
    },
    {
      id: "phone",
      compare: DataTable.byString((r: WorkplaceData.mineMember) =>
        r.phoneNumber->Option.map(PhoneNumber.toString)
      ),
      name: "Phone",
      minMax: ("180px", "2fr"),
      view: r => r.phoneNumber->View.option(p => React.string(PhoneNumber.toString(p))),
    },
    {
      id: "createdOn",
      compare: DataTable.byDate((r: WorkplaceData.mineMember) => Some(r.createdAt)),
      name: "Created On",
      minMax: ("150px", "1fr"),
      view: r => React.string(r.createdAt->Date.toLocaleDateString),
    },
  ]

  let query = MemberFilter.useQuery()
  let matchesQuery = MemberFilter.matchesPerson(query)
  let shown = data->RemoteData.map(rows =>
    rows
    ->Array.filter(r =>
      matchesQuery(~memberNumber=Some(r.memberNumber), ~firstName=r.firstName, ~lastName=r.lastName)
    )
    // The API lists by last name; by member number until a header is clicked.
    ->Array.toSorted(DataTable.byInt((r: WorkplaceData.mineMember) => r.memberNumber))
  )

  <DataTable
    data=shown
    columns
    rowKey={r => Uuid.toString(r.id)}
    toolbar={<MemberFilter value=query onChange=MemberFilter.setQuery />}
    configurable=true
    storageKey="members"
    sortParam="sort"
  >
    <MemberFilter.Empty query> children </MemberFilter.Empty>
  </DataTable>
}
