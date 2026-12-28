module NeverPaidFilter = {
  @react.component
  let make = (~checked, ~onChange: unit => unit) =>
    <Form.CheckboxButton checked onChange={_ => onChange()} small=true>
      {React.string("Never paid only")}
    </Form.CheckboxButton>
}

/* Rep-facing counterpart to MissingDues: same picker (YearMonthFilter) and
   table (MemberSummaryTable), but scoped to the caller's own workplace. The
   bank endpoints take no workplace ID -- the bank service resolves the
   caller's workplace from their Keycloak executive-committee group, same as
   /workplaces/mine -- so unlike MissingDues there is no union-wide member
   list to cross-reference and filter by hand; the roster already comes
   pre-scoped from /workplaces/mine/members. */

/* MemberSummaryTable takes MemberData.summary; the /workplaces/mine/members
   projection carries only a subset, so the rest stays empty. Only columns
   backed by real fields are shown below. */
let toSummary = (m: WorkplaceData.mineMember): MemberData.summary => {
  id: m.id,
  memberNumber: m.memberNumber,
  firstName: m.firstName,
  lastName: m.lastName,
  email: m.email,
  phoneNumber: m.phoneNumber,
  note: None,
  city: None,
  language: None,
  leftAt: None,
  companyNames: [],
  createdAt: m.createdAt,
  workplaceIds: [m.workplaceId],
  isRepresentative: Some(m.isRepresentative),
  sub: None,
}

let missingPath = (~year, ~month) =>
  switch month {
  | Some(m) => "/payments/workplace/" ++ Int.toString(year) ++ "/" ++ Int.toString(m) ++ "/missing"
  | None => "/payments/workplace/" ++ Int.toString(year) ++ "/missing"
  }

let useMembers = api => {
  let (members, _, _) =
    api->Hook.getData(
      ~path="/workplaces/mine/members",
      ~decoder=Json.Decode.array(WorkplaceData.DecodeMine.member),
    )
  members->RemoteData.map(rows => rows->Array.map(toSummary))
}

module MissingList = {
  @react.component
  let make = (
    ~bankApi: Api.t,
    ~api: Api.t,
    ~year: int,
    ~month: option<int>,
    ~onlyNeverPaid: bool,
    ~toolbar: React.element,
  ) => {
    let (missing, _, _) =
      bankApi->Hook.getData(~path=missingPath(~year, ~month), ~decoder=PaymentData.Decode.missing)

    let members = useMembers(api)

    let missingByNumber = missing->RemoteData.unwrap(~default=Map.make(), rows =>
      rows
      ->Array.map((r: PaymentData.missingPaymentMember) => (
        r.memberNumber,
        (r.totalMissedMonths, r.hasEverPaid),
      ))
      ->Map.fromArray
    )

    let missedOf = (m: MemberData.summary) => {
      let (months, _) = missingByNumber->Map.get(m.memberNumber)->Option.getOr((0, true))
      months
    }

    let hasEverPaidOf = (m: MemberData.summary) => {
      let (_, everPaid) = missingByNumber->Map.get(m.memberNumber)->Option.getOr((0, true))
      everPaid
    }

    let (notesById, _, refreshNotes) = Notes.useSummary(api, NoteData.MemberDues)
    let (notesFor, setNotesFor) = React.useState(() => None)
    let notesColumn = MissingDues.DuesNotes.column(notesById, m => setNotesFor(_ => Some(m)))

    let query = MemberFilter.useQuery()
    let matchesQuery = MemberFilter.matches(query)

    let displayedMembers = members->RemoteData.map(rows =>
      rows
      ->Array.filter(m =>
        missingByNumber->Map.has(m.memberNumber) &&
        (!onlyNeverPaid || !hasEverPaidOf(m)) &&
        matchesQuery(m)
      )
      // Most missed months first until a header is clicked.
      ->Array.toSorted((a, b) => Int.toFloat(missedOf(b) - missedOf(a)))
    )

    <>
      {switch missing {
      | Failure(err) => <Message.Error> {React.string(err->Api.showError)} </Message.Error>
      | _ => React.null
      }}
      <MemberSummaryTable
        data=displayedMembers
        columns=[
          Id,
          MemberNumber,
          FirstName,
          LastName,
          // Rows exist only if the missing list loaded, which already needs
          // view-workplace-payment-history -- the same role the history needs.
          MissingDues.missedMonthsColumn(~api, ~bankApi, ~missedOf),
          MissingDues.everPaidColumn(~hasEverPaidOf),
          notesColumn,
          Email,
          Phone,
        ]
        toolbar
        sortParam="sort"
      >
        <MemberFilter.Empty query>
          <p> {React.string("No members are missing dues for the selected period.")} </p>
        </MemberFilter.Empty>
      </MemberSummaryTable>
      <MissingDues.DuesNotes.Drawer
        api member=notesFor onClose={() => setNotesFor(_ => None)} onChange=refreshNotes
      />
    </>
  }
}

/* Same role as MissingDues.DuesNotesList, for the caller's workplace.
 shortcut: re-fetches the missing list and roster MissingList also loads. */
module DuesNotesList = {
  @react.component
  let make = (~api, ~bankApi, ~year, ~month, ~active, ~onCount) => {
    let (missing, _, _) =
      bankApi->Hook.getData(~path=missingPath(~year, ~month), ~decoder=PaymentData.Decode.missing)
    let members = useMembers(api)
    let missingNumbers =
      missing->RemoteData.unwrap(~default=Set.make(), rows =>
        rows->Array.map((r: PaymentData.missingPaymentMember) => r.memberNumber)->Set.fromArray
      )

    <MissingDues.DuesNotes.Tab
      api members missing isMissing={m => missingNumbers->Set.has(m.memberNumber)} active onCount
    />
  }
}

type tab = MissingTab | DuesNotesTab

@react.component
let make = (~api: Api.t, ~bankApi: Api.t, ~bankEnabled: bool, ~bankAccount) => {
  let currentYear = Date.make()->Date.getFullYear

  let url = RescriptReactRouter.useUrl()
  let (year, month) = YearMonthFilter.fromSearch(~search=url.search, ~currentYear)

  let (onlyNeverPaid, setOnlyNeverPaid) = React.useState(_ => false)

  let (activeTab, setActiveTab) = Tabbed.make(MissingTab)
  // Search and sort live in the URL; switching tabs drops them.
  let tabHandlers = (
    activeTab,
    f => {
      UrlParams.replace("q", None)
      UrlParams.replace("sort", None)
      setActiveTab(f)
    },
  )
  let query = MemberFilter.useQuery()
  // The Dues Notes tab shows only with something in it; leave it once it empties.
  let (duesNotesCount, setDuesNotesCount) = React.useState(_ => 0)
  React.useEffect2(() => {
    if activeTab == DuesNotesTab && duesNotesCount == 0 {
      setActiveTab(_ => MissingTab)
    }
    None
  }, (activeTab, duesNotesCount))
  let monthKey = month->Option.mapOr("all", x => Int.toString(x))

  let (workplace, _, _) =
    api->Hook.getData(~path="/workplaces/mine", ~decoder=WorkplaceData.Decode.summary)

  let title = switch workplace {
  | Success(w) => "Missing Dues of " ++ w.name
  | _ => "Missing Dues"
  }

  <Page requireAnyRole=[ListOwnWorkplaceMembers]>
    <Page.Title> {React.string(title ++ " (data synced once per day every morning)")} </Page.Title>
    <RequireFeature enabled=bankEnabled>
      <MissingDues.PaymentInfo bankAccount />
      <YearMonthFilter year month currentYear />
      <Tabbed.Tabs>
        <Tabbed.Tab value=MissingTab handlers=tabHandlers color=Some("var(--color6)")>
          <span> {React.string("Missing")} </span>
        </Tabbed.Tab>
        {duesNotesCount > 0
          ? <Tabbed.Tab value=DuesNotesTab handlers=tabHandlers color=Some("var(--color5)")>
              <span> {React.string("Dues Notes")} </span>
            </Tabbed.Tab>
          : React.null}
      </Tabbed.Tabs>
      {activeTab == MissingTab
        ? <MissingList
            key={Int.toString(year) ++ "-" ++ monthKey}
            bankApi
            api
            year
            month
            onlyNeverPaid
            toolbar={<>
              <MemberFilter value=query onChange=MemberFilter.setQuery />
              <NeverPaidFilter checked=onlyNeverPaid onChange={() => setOnlyNeverPaid(v => !v)} />
            </>}
          />
        : React.null}
      <DuesNotesList
        key={"dues-notes-" ++ Int.toString(year) ++ "-" ++ monthKey}
        api
        bankApi
        year
        month
        active={activeTab == DuesNotesTab}
        onCount={n => setDuesNotesCount(_ => n)}
      />
    </RequireFeature>
  </Page>
}
