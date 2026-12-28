@module external styles: {..} = "./Members/styles.module.scss"

module NewMember = {
  open MemberData

  let emptyMember = {
    memberNumber: Some(""),
    firstName: "",
    lastName: "",
    dateOfBirth: None,
    email: "",
    phoneNumber: "",
    note: Some(""),
    address: "",
    city: "",
    postalCode: "",
    language: "",
  }

  @react.component
  let make = (~api: Api.t, ~modal: Modal.Interface.t, ~refreshMembers) => {
    let (newMember, setNewMember) = React.useState(_ => emptyMember)
    let disabled = Form.MemberNumber.validate(newMember.memberNumber)->Option.isSome
    let (createMore, setCreateMore) = React.useState(_ => false)
    let (error, setError) = React.useState(() => None)

    let onSubmit = _ => {
      let body: JSON.t = MemberData.Encode.newMember(newMember)
      let req = api->Api.postJson(~path="/members", ~decoder=MemberData.Decode.summary, ~body)

      req->Future.get(res => {
        switch res {
        | Ok(_data) => {
            let _ = refreshMembers()
            if createMore {
              setNewMember(_ => {
                ...emptyMember,
                memberNumber: newMember.memberNumber
                ->Option.flatMap(s => Int.fromString(s))
                ->Option.map(n => Int.toString(n + 1)),
              })
            } else {
              Modal.Interface.closeModal(modal)
            }
          }
        | Error(e) => setError(_ => Some(e))
        }
      })
    }

    <Form onSubmit>
      <Form.MemberNumber
        number=newMember.memberNumber
        setMemberNumber={memberNumber => setNewMember(member => {...member, memberNumber})}
      />
      <Form.TextField
        label="Email"
        placeholder="member@union.org"
        value=newMember.email
        onInput={email => setNewMember(m => {...m, email})}
      />
      <Form.Field>
        <Form.Label>
          {React.string("Language")}
          <Form.LanguageSelect
            value=newMember.language onChange={language => setNewMember(m => {...m, language})}
          />
        </Form.Label>
      </Form.Field>
      <Form.TextField
        label="First Name"
        placeholder="Jane"
        value=newMember.firstName
        onInput={firstName => setNewMember(m => {...m, firstName})}
      />
      <Form.TextField
        label="Last Name"
        placeholder="Doe"
        value=newMember.lastName
        onInput={lastName => setNewMember(m => {...m, lastName})}
      />
      <Form.Date
        label="Date of Birth"
        value=newMember.dateOfBirth
        onChange={date => setNewMember(m => {...m, dateOfBirth: Some(date)})}
      />
      <Form.TextField
        label="Phone Number"
        placeholder="+420 777 666 555"
        value=newMember.phoneNumber
        onInput={phoneNumber => setNewMember(m => {...m, phoneNumber})}
      />
      <Form.TextField
        label="Address"
        placeholder="Elm Street 3"
        value=newMember.address
        onInput={address => setNewMember(m => {...m, address})}
      />
      <Form.TextField
        label="City"
        placeholder="London City"
        value=newMember.city
        onInput={city => setNewMember(m => {...m, city})}
      />
      <Form.TextField
        label="Postal Code"
        placeholder="E1 0AA"
        value=newMember.postalCode
        onInput={postalCode => setNewMember(m => {...m, postalCode})}
      />
      <Button.Panel>
        <Button
          type_="button" variant=Button.Danger onClick={_ => modal->Modal.Interface.closeModal}
        >
          {React.string("Cancel")}
        </Button>
        <Button type_="submit" disabled variant=Button.Cta>
          {React.string("Create New User")}
        </Button>
        <Form.HorizontalLabel>
          <Form.Checkbox checked=createMore onChange={_ => setCreateMore(v => !v)} />
          {React.string("Create another member")}
        </Form.HorizontalLabel>
      </Button.Panel>
      {switch error {
      | None => React.null
      | Some(err) => <Message.Error> {React.string(err->Api.showError)} </Message.Error>
      }}
    </Form>
  }
}

let newMemberModal = (~api, ~modal, ~refreshMembers): Modal.modalContent => {
  title: "Add New Member",
  content: <NewMember api modal refreshMembers />,
}

let urlToTab = (url: RescriptReactRouter.url): option<MemberData.status> => {
  open MemberData

  switch url.hash {
  | "all" => None
  | "current" => Some(CurrentMember)
  | "past" => Some(PastMember)
  | _ => Some(NewMember)
  }
}

let tabToUrl = (tab: option<MemberData.status>): string => {
  open MemberData

  switch tab {
  | None => "/members#all"
  | Some(NewMember) => "/members#new"
  | Some(CurrentMember) => "/members#current"
  | Some(PastMember) => "/members#past"
  }
}

module SectoralFilter = {
  @react.component
  let make = (~checked, ~onChange: unit => unit) =>
    <Form.CheckboxButton checked onChange={_ => onChange()} small=true>
      {React.string("Sectoral only")}
    </Form.CheckboxButton>
}

/* Filters live in the URL (`?q=&sectoral=1`) so a filtered view can be shared
 by link. Switching tabs pushes a URL without them, which clears them. */
let useFilters = () => (
  MemberFilter.useQuery(),
  UrlParams.get(RescriptReactRouter.useUrl().search, "sectoral") == Some("1"),
)
let setSectoral = on => UrlParams.replace("sectoral", on ? Some("1") : None)

let applyFilters = (arr: array<MemberData.summary>, ~sectoral, ~query) => {
  let matchesQuery = MemberFilter.matches(query)
  arr->Array.filter(m => (!sectoral || Array.length(m.workplaceIds) == 0) && matchesQuery(m))
}

// We could use Functor module to generate these but would probably make it harder for people to understand what is going on

module All = {
  @react.component
  let make = (~api, ~modal) => {
    let (members, _, refreshMembers) =
      api->Hook.getData(~path="/members", ~decoder=Json.Decode.array(MemberData.Decode.summary))

    let (query, filterSectoral) = useFilters()

    let displayedMembers =
      members->RemoteData.map(applyFilters(_, ~sectoral=filterSectoral, ~query))

    let openNewMembersTab = _ => {
      RescriptReactRouter.push(Some(MemberData.NewMember)->tabToUrl)
    }

    let openNewNoteModal = (uuid, note) =>
      Modal.Interface.openModal(
        modal,
        NewNote.Member.modal(~api, ~modal, ~refresh=refreshMembers, uuid, note),
      )

    <div className={styles["membersTab"]}>
      <MemberSummaryTable
        data=displayedMembers
        onNoteClick={(id, note) => openNewNoteModal(id, note)}
        toolbar={<>
          <MemberFilter value=query onChange=MemberFilter.setQuery />
          <SectoralFilter checked=filterSectoral onChange={() => setSectoral(!filterSectoral)} />
        </>}
        sortParam="sort"
        columns={Array.concat(MemberSummaryTable.defaultColumns, [MemberSummaryTable.LeftOn])}
      >
        <MemberFilter.Empty query>
          <p> {React.string("Currently there are no member.")} </p>
          <p>
            <small>
              {React.string(
                "To create a member you'll need confirm (and generate account) for some of ",
              )}
              <a onClick=openNewMembersTab> {React.string("new members")} </a>
              {React.string(".")}
            </small>
          </p>
        </MemberFilter.Empty>
      </MemberSummaryTable>
    </div>
  }
}

module New = {
  @react.component
  let make = (~api, ~modal) => {
    let (members, _, refreshMembers) =
      api->Hook.getData(~path="/members/new", ~decoder=Json.Decode.array(MemberData.Decode.summary))

    let (query, filterSectoral) = useFilters()

    let displayedMembers =
      members->RemoteData.map(applyFilters(_, ~sectoral=filterSectoral, ~query))

    let openNewMemberModal = _ =>
      Modal.Interface.openModal(modal, newMemberModal(~api, ~modal, ~refreshMembers))

    let openNewNoteModal = (uuid, note) =>
      Modal.Interface.openModal(
        modal,
        NewNote.Member.modal(~api, ~modal, ~refresh=refreshMembers, uuid, note),
      )

    <div className={styles["membersTab"]}>
      <Button.Panel>
        <SessionContext.RequireRole anyOf=[Session.SuperPowers]>
          <Button onClick=openNewMemberModal> {React.string("Add New Member")} </Button>
        </SessionContext.RequireRole>
      </Button.Panel>
      <MemberSummaryTable
        data=displayedMembers
        onNoteClick={(id, note) => openNewNoteModal(id, note)}
        toolbar={<>
          <MemberFilter value=query onChange=MemberFilter.setQuery />
          <SectoralFilter checked=filterSectoral onChange={() => setSectoral(!filterSectoral)} />
        </>}
        sortParam="sort"
        columns=MemberSummaryTable.defaultColumns
      >
        <MemberFilter.Empty query>
          <p> {React.string("There are no new members who need to be onboarded.")} </p>
          <SessionContext.RequireRole anyOf=[Session.SuperPowers]>
            <p>
              <small>
                {React.string("Maybe you want to ")}
                <a onClick=openNewMemberModal> {React.string("create a new one")} </a>
                {React.string("?")}
              </small>
            </p>
          </SessionContext.RequireRole>
        </MemberFilter.Empty>
      </MemberSummaryTable>
    </div>
  }
}

module Current = {
  @react.component
  let make = (~api, ~modal) => {
    let (members, _, refreshMembers) =
      api->Hook.getData(
        ~path="/members/current",
        ~decoder=Json.Decode.array(MemberData.Decode.summary),
      )

    let (query, filterSectoral) = useFilters()

    let displayedMembers =
      members->RemoteData.map(applyFilters(_, ~sectoral=filterSectoral, ~query))

    let openNewMembersTab = _ => {
      RescriptReactRouter.push(Some(MemberData.NewMember)->tabToUrl)
    }

    let openNewNoteModal = (uuid, note) =>
      Modal.Interface.openModal(
        modal,
        NewNote.Member.modal(~api, ~modal, ~refresh=refreshMembers, uuid, note),
      )

    <div className={styles["membersTab"]}>
      <MemberSummaryTable
        data=displayedMembers
        onNoteClick={(id, note) => openNewNoteModal(id, note)}
        toolbar={<>
          <MemberFilter value=query onChange=MemberFilter.setQuery />
          <SectoralFilter checked=filterSectoral onChange={() => setSectoral(!filterSectoral)} />
        </>}
        sortParam="sort"
        columns=MemberSummaryTable.defaultColumns
      >
        <MemberFilter.Empty query>
          <p> {React.string("There are no members yet.")} </p>
          <p>
            <small>
              {React.string(
                "To create a member you'll need confirm (and generate account) for some of ",
              )}
              <a onClick=openNewMembersTab> {React.string("new members")} </a>
              {React.string(".")}
            </small>
          </p>
        </MemberFilter.Empty>
      </MemberSummaryTable>
    </div>
  }
}

module Past = {
  @react.component
  let make = (~api, ~modal) => {
    let (members, _, refreshMembers) =
      api->Hook.getData(
        ~path="/members/past",
        ~decoder=Json.Decode.array(MemberData.Decode.summary),
      )

    let (query, filterSectoral) = useFilters()

    let sortByLeftAt = (arr: array<MemberData.summary>) =>
      arr->Array.toSorted((a, b) =>
        switch (a.leftAt, b.leftAt) {
        | (Some(da), Some(db)) => Date.getTime(db) -. Date.getTime(da) > 0.0 ? 1.0 : -1.0
        | (Some(_), None) => -1.0
        | (None, Some(_)) => 1.0
        | (None, None) => 0.0
        }
      )

    let displayedMembers =
      members->RemoteData.map(arr =>
        arr->applyFilters(~sectoral=filterSectoral, ~query)->sortByLeftAt
      )

    let openNewNoteModal = (uuid, note) =>
      Modal.Interface.openModal(
        modal,
        NewNote.Member.modal(~api, ~modal, ~refresh=refreshMembers, uuid, note),
      )

    <div className={styles["membersTab"]}>
      <MemberSummaryTable
        data=displayedMembers
        onNoteClick={(id, note) => openNewNoteModal(id, note)}
        toolbar={<>
          <MemberFilter value=query onChange=MemberFilter.setQuery />
          <SectoralFilter checked=filterSectoral onChange={() => setSectoral(!filterSectoral)} />
        </>}
        sortParam="sort"
        columns={Array.concat(MemberSummaryTable.defaultColumns, [MemberSummaryTable.LeftOn])}
      >
        <MemberFilter.Empty query>
          <p> {React.string("There are no ex-members.")} </p>
        </MemberFilter.Empty>
      </MemberSummaryTable>
    </div>
  }
}

@react.component
let make = (~api: Api.t, ~modal: Modal.Interface.t) => {
  let (activeTab, setActiveTab) = React.useState(_ =>
    RescriptReactRouter.dangerouslyGetInitialUrl()->urlToTab
  )

  let _ = RescriptReactRouter.watchUrl(url => {
    setActiveTab(_ => urlToTab(url))
  })

  let tabHandlers = (
    activeTab,
    f => {
      let newTab = f(activeTab)
      RescriptReactRouter.push(tabToUrl(newTab))
    },
  )

  let (basicStats, _, _) =
    api->Hook.getData(~path="/stats/members/basic", ~decoder=StatsData.Members.Decode.basic)

  <Page requireAnyRole=[ListMembers]>
    <Page.Title> {React.string("Members")} </Page.Title>
    <Tabbed.Tabs>
      <Tabbed.Tab value=Some(MemberData.NewMember) handlers=tabHandlers>
        <span> {React.string("New")} </span>
        <Chip.Count value={basicStats->RemoteData.map(r => r.new)} />
      </Tabbed.Tab>
      <Tabbed.Tab
        value=Some(MemberData.CurrentMember) handlers=tabHandlers color=Some("var(--color6)")
      >
        <span> {React.string("Current")} </span>
        <Chip.Count value={basicStats->RemoteData.map(r => r.current)} />
      </Tabbed.Tab>
      <Tabbed.Tab
        value=Some(MemberData.PastMember) handlers=tabHandlers color=Some("var(--color7)")
      >
        <span> {React.string("Past")} </span>
        <Chip.Count value={basicStats->RemoteData.map(r => r.past)} />
      </Tabbed.Tab>
      <Tabbed.TabSpacer />
      <Tabbed.Tab value=None handlers=tabHandlers color=Some("var(--color1)")>
        <span> {React.string("All")} </span>
        <Chip.Count value={basicStats->RemoteData.map(StatsData.Members.all)} />
      </Tabbed.Tab>
    </Tabbed.Tabs>
    <Tabbed.Content tab=Some(MemberData.NewMember) handlers={tabHandlers}>
      <New api modal />
    </Tabbed.Content>
    <Tabbed.Content tab=Some(MemberData.CurrentMember) handlers={tabHandlers}>
      <Current api modal />
    </Tabbed.Content>
    <Tabbed.Content tab=Some(MemberData.PastMember) handlers={tabHandlers}>
      <Past api modal />
    </Tabbed.Content>
    <Tabbed.Content tab=None handlers={tabHandlers}>
      <All api modal />
    </Tabbed.Content>
  </Page>
}
