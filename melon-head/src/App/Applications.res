@module external styles: {..} = "./Applications/styles.module.scss"

/* TODO(turbomack):
 * Add callbacks to update basic stats after we get up to date data from individial tab loading
 */

open Data

/* Admin: every application. Workplace: only applications assigned to the
 * caller's workplace (executive committee view), without notes and city. */
type scope = Admin | Workplace

let apiPrefix = scope =>
  switch scope {
  | Admin => "/applications"
  | Workplace => "/applications/workplace"
  }

/* The workplace listing comes without note and city (redacted server-side) */
let forScope = (columns: array<DataTable.column<'t>>, scope) =>
  switch scope {
  | Admin => columns
  | Workplace => columns->Array.filter(c => c.id != "note" && c.id != "city")
  }

/* Name search over a tab's rows; applications carry no member number. The
 query lives in the URL (`?q=`) and a tab switch, which pushes a new hash URL, drops it. */
let byQuery = (data, query, names: 't => (option<string>, option<string>)) => {
  let matchesQuery = MemberFilter.matchesPerson(query)
  data->RemoteData.map(rows =>
    rows->Array.filter(r => {
      let (firstName, lastName) = names(r)
      matchesQuery(~memberNumber=None, ~firstName, ~lastName)
    })
  )
}

let viewLastName = (~lastName, ~approvedByRepsAt) =>
  <span className={styles["withApproval"]}>
    {lastName->View.option(React.string)}
    {approvedByRepsAt->Option.mapOr(React.null, at =>
      <span
        className={styles["approved"]}
        title={"Approved by workplace representatives at " ++ at->Date.toLocaleString}
      >
        {React.string("✓")}
      </span>
    )}
  </span>

module Processing = {
  @react.component
  let make = (~api: Api.t, ~modal: Modal.Interface.t, ~scope: scope) => {
    let (processing, _, refreshApplications) =
      api->Hook.getData(
        ~path={apiPrefix(scope) ++ "/processing"},
        ~decoder=Json.Decode.array(ApplicationData.Decode.processingSummary),
      )

    let openNewNoteModal = (uuid, note) =>
      Modal.Interface.openModal(
        modal,
        NewNote.Application.modal(~api, ~modal, ~refresh=refreshApplications, uuid, note),
      )

    let query = MemberFilter.useQuery()

    let columns: array<DataTable.column<ApplicationData.processingSummary>> = [
      {
        id: "id",
        compare: DataTable.byString((r: ApplicationData.processingSummary) => Some(
          Uuid.toString(r.id),
        )),
        name: "ID",
        minMax: ("100px", "1fr"),
        view: r => <Link.Uuid uuid={r.id} toPath={uuid => "/applications/" ++ uuid} />,
      },
      {
        id: "firstName",
        compare: DataTable.byString((r: ApplicationData.processingSummary) => r.firstName),
        name: "First Name",
        minMax: ("150px", "1fr"),
        view: r => r.firstName->View.option(React.string),
      },
      {
        id: "lastName",
        compare: DataTable.byString((r: ApplicationData.processingSummary) => r.lastName),
        name: "Last Name",
        minMax: ("150px", "2fr"),
        view: r => viewLastName(~lastName=r.lastName, ~approvedByRepsAt=r.approvedByRepsAt),
      },
      {
        id: "note",
        compare: DataTable.byString((r: ApplicationData.processingSummary) =>
          r.note->Option.filter(n => n != "")
        ),
        name: "Note",
        minMax: ("250px", "10fr"),
        view: r =>
          <a onClick={_ => openNewNoteModal(r.id, r.note)}>
            {
              let note = if Option.getOr(r.note, "Add note") == "" {
                "Add note"
              } else {
                Option.getOr(r.note, "Add note")
              }

              React.string(note)
            }
          </a>,
      },
      {
        id: "city",
        compare: DataTable.byString((r: ApplicationData.processingSummary) => r.city),
        name: "City",
        minMax: ("250px", "1fr"),
        view: r => r.city->View.option(React.string),
      },
      {
        id: "companyName",
        compare: DataTable.byString((r: ApplicationData.processingSummary) => r.companyName),
        name: "Company Name",
        minMax: ("250px", "1fr"),
        view: r => r.companyName->View.option(React.string),
      },
      {
        id: "language",
        compare: DataTable.byString((r: ApplicationData.processingSummary) => Some(
          r.registrationLocal->Local.toString,
        )),
        name: "Language",
        minMax: ("125px", "1fr"),
        view: r => React.string(r.registrationLocal->Local.toString),
      },
      {
        id: "verifiedOn",
        compare: DataTable.byDate((r: ApplicationData.processingSummary) => Some(r.verifiedAt)),
        name: "Verified on",
        minMax: ("220px", "2fr"),
        view: r => React.string(r.verifiedAt->Date.toLocaleDateString),
      },
    ]

    <DataTable
      data={processing->byQuery(query, (r: ApplicationData.processingSummary) => (
        r.firstName,
        r.lastName,
      ))}
      columns={columns->forScope(scope)}
      toolbar={<MemberFilter
        value=query onChange=MemberFilter.setQuery placeholder="Name" ariaLabel="Filter by name"
      />}
      configurable=true
      storageKey="applications"
      sortParam="sort"
    >
      <MemberFilter.Empty query noMatch="No matching application found">
        {React.string("There are no applications in processiong.")}
      </MemberFilter.Empty>
    </DataTable>
  }
}

module Unverified = {
  @react.component
  let make = (~api: Api.t, ~modal: Modal.Interface.t, ~scope: scope) => {
    let (unverified, _, refreshApplications) =
      api->Hook.getData(
        ~path={apiPrefix(scope) ++ "/unverified"},
        ~decoder=Json.Decode.array(ApplicationData.Decode.unverifiedSummary),
      )

    let openNewNoteModal = (uuid, note) =>
      Modal.Interface.openModal(
        modal,
        NewNote.Application.modal(~api, ~modal, ~refresh=refreshApplications, uuid, note),
      )

    let query = MemberFilter.useQuery()

    let columns: array<DataTable.column<ApplicationData.unverifiedSummary>> = [
      {
        id: "id",
        compare: DataTable.byString((r: ApplicationData.unverifiedSummary) => Some(
          Uuid.toString(r.id),
        )),
        name: "ID",
        minMax: ("100px", "1fr"),
        view: r => <Link.Uuid uuid={r.id} toPath={uuid => "/applications/" ++ uuid} />,
      },
      {
        id: "firstName",
        compare: DataTable.byString((r: ApplicationData.unverifiedSummary) => r.firstName),
        name: "First Name",
        minMax: ("150px", "1fr"),
        view: r => r.firstName->View.option(React.string),
      },
      {
        id: "lastName",
        compare: DataTable.byString((r: ApplicationData.unverifiedSummary) => r.lastName),
        name: "Last Name",
        minMax: ("150px", "2fr"),
        view: r => viewLastName(~lastName=r.lastName, ~approvedByRepsAt=r.approvedByRepsAt),
      },
      {
        id: "note",
        compare: DataTable.byString((r: ApplicationData.unverifiedSummary) =>
          r.note->Option.filter(n => n != "")
        ),
        name: "Note",
        minMax: ("250px", "10fr"),
        view: r =>
          <a onClick={_ => openNewNoteModal(r.id, r.note)}>
            {
              let note = if Option.getOr(r.note, "Add note") == "" {
                "Add note"
              } else {
                Option.getOr(r.note, "Add note")
              }

              React.string(note)
            }
          </a>,
      },
      {
        id: "city",
        compare: DataTable.byString((r: ApplicationData.unverifiedSummary) => r.city),
        name: "City",
        minMax: ("250px", "2fr"),
        view: r => r.city->View.option(React.string),
      },
      {
        id: "companyName",
        compare: DataTable.byString((r: ApplicationData.unverifiedSummary) => r.companyName),
        name: "Company Name",
        minMax: ("250px", "1fr"),
        view: r => r.companyName->View.option(React.string),
      },
      {
        id: "language",
        compare: DataTable.byString((r: ApplicationData.unverifiedSummary) => Some(
          r.registrationLocal->Local.toString,
        )),
        name: "Language",
        minMax: ("125px", "1fr"),
        view: r => React.string(r.registrationLocal->Local.toString),
      },
      {
        id: "emailSentOn",
        compare: DataTable.byDate((r: ApplicationData.unverifiedSummary) => r.verificationSentAt),
        name: "Email Sent On",
        minMax: ("220px", "2fr"),
        view: r =>
          React.string(r.verificationSentAt->Option.mapOr("NOT SENT!", Date.toLocaleDateString)),
      },
    ]

    <DataTable
      data={unverified->byQuery(query, (r: ApplicationData.unverifiedSummary) => (
        r.firstName,
        r.lastName,
      ))}
      columns={columns->forScope(scope)}
      toolbar={<MemberFilter
        value=query onChange=MemberFilter.setQuery placeholder="Name" ariaLabel="Filter by name"
      />}
      configurable=true
      storageKey="applications"
      sortParam="sort"
    >
      <MemberFilter.Empty query noMatch="No matching application found">
        {React.string("There are no applications with pending verification.")}
      </MemberFilter.Empty>
    </DataTable>
  }
}

module Accepted = {
  @react.component
  let make = (~api: Api.t, ~modal: Modal.Interface.t, ~scope: scope) => {
    let (all, _, refreshApplications) =
      api->Hook.getData(
        ~path={apiPrefix(scope) ++ "/accepted"},
        ~decoder=Json.Decode.array(ApplicationData.Decode.acceptedSummary),
      )

    let openNewNoteModal = (uuid, note) =>
      Modal.Interface.openModal(
        modal,
        NewNote.Application.modal(~api, ~modal, ~refresh=refreshApplications, uuid, note),
      )

    let query = MemberFilter.useQuery()

    let columns: array<DataTable.column<ApplicationData.acceptedSummary>> = [
      {
        id: "id",
        compare: DataTable.byString((r: ApplicationData.acceptedSummary) => Some(
          Uuid.toString(r.id),
        )),
        name: "ID",
        minMax: ("100px", "1fr"),
        view: r => <Link.Uuid uuid={r.id} toPath={uuid => "/applications/" ++ uuid} />,
      },
      {
        id: "firstName",
        compare: DataTable.byString((r: ApplicationData.acceptedSummary) => r.firstName),
        name: "First Name",
        minMax: ("150px", "2fr"),
        view: r => r.firstName->View.option(React.string),
      },
      {
        id: "lastName",
        compare: DataTable.byString((r: ApplicationData.acceptedSummary) => r.lastName),
        name: "Last Name",
        minMax: ("150px", "2fr"),
        view: r => viewLastName(~lastName=r.lastName, ~approvedByRepsAt=r.approvedByRepsAt),
      },
      {
        id: "note",
        compare: DataTable.byString((r: ApplicationData.acceptedSummary) =>
          r.note->Option.filter(n => n != "")
        ),
        name: "Note",
        minMax: ("250px", "10fr"),
        view: r =>
          <a onClick={_ => openNewNoteModal(r.id, r.note)}>
            {
              let note = if Option.getOr(r.note, "Add note") == "" {
                "Add note"
              } else {
                Option.getOr(r.note, "Add note")
              }

              React.string(note)
            }
          </a>,
      },
      {
        id: "city",
        compare: DataTable.byString((r: ApplicationData.acceptedSummary) => r.city),
        name: "City",
        minMax: ("250px", "2fr"),
        view: r => r.city->View.option(React.string),
      },
      {
        id: "companyName",
        compare: DataTable.byString((r: ApplicationData.acceptedSummary) => r.companyName),
        name: "Company Name",
        minMax: ("250px", "1fr"),
        view: r => r.companyName->View.option(React.string),
      },
      {
        id: "language",
        compare: DataTable.byString((r: ApplicationData.acceptedSummary) => Some(
          r.registrationLocal->Local.toString,
        )),
        name: "Language",
        minMax: ("125px", "1fr"),
        view: r => React.string(r.registrationLocal->Local.toString),
      },
      {
        id: "acceptedOn",
        compare: DataTable.byDate((r: ApplicationData.acceptedSummary) => Some(r.acceptedAt)),
        name: "Accepted On",
        minMax: ("150px", "1fr"),
        view: r => React.string(r.acceptedAt->Date.toLocaleDateString),
      },
    ]

    <DataTable
      data={all->byQuery(query, (r: ApplicationData.acceptedSummary) => (r.firstName, r.lastName))}
      columns={columns->forScope(scope)}
      toolbar={<MemberFilter
        value=query onChange=MemberFilter.setQuery placeholder="Name" ariaLabel="Filter by name"
      />}
      configurable=true
      storageKey="applications"
      sortParam="sort"
    >
      <MemberFilter.Empty query noMatch="No matching application found">
        {React.string("There are no accepted applications so far.")}
      </MemberFilter.Empty>
    </DataTable>
  }
}

module Rejected = {
  @react.component
  let make = (~api: Api.t, ~modal: Modal.Interface.t, ~scope: scope) => {
    let (all, _, refreshApplications) =
      api->Hook.getData(
        ~path={apiPrefix(scope) ++ "/rejected"},
        ~decoder=Json.Decode.array(ApplicationData.Decode.rejectedSummary),
      )

    let openNewNoteModal = (uuid, note) =>
      Modal.Interface.openModal(
        modal,
        NewNote.Application.modal(~api, ~modal, ~refresh=refreshApplications, uuid, note),
      )

    let query = MemberFilter.useQuery()

    let columns: array<DataTable.column<ApplicationData.rejectedSummary>> = [
      {
        id: "id",
        compare: DataTable.byString((r: ApplicationData.rejectedSummary) => Some(
          Uuid.toString(r.id),
        )),
        name: "ID",
        minMax: ("100px", "1fr"),
        view: r => <Link.Uuid uuid={r.id} toPath={uuid => "/applications/" ++ uuid} />,
      },
      {
        id: "firstName",
        compare: DataTable.byString((r: ApplicationData.rejectedSummary) => r.firstName),
        name: "First Name",
        minMax: ("150px", "1fr"),
        view: r => r.firstName->View.option(React.string),
      },
      {
        id: "lastName",
        compare: DataTable.byString((r: ApplicationData.rejectedSummary) => r.lastName),
        name: "Last Name",
        minMax: ("150px", "2fr"),
        view: r => viewLastName(~lastName=r.lastName, ~approvedByRepsAt=r.approvedByRepsAt),
      },
      {
        id: "note",
        compare: DataTable.byString((r: ApplicationData.rejectedSummary) =>
          r.note->Option.filter(n => n != "")
        ),
        name: "Note",
        minMax: ("250px", "10fr"),
        view: r =>
          <a onClick={_ => openNewNoteModal(r.id, r.note)}>
            {
              let note = if Option.getOr(r.note, "Add note") == "" {
                "Add note"
              } else {
                Option.getOr(r.note, "Add note")
              }

              React.string(note)
            }
          </a>,
      },
      {
        id: "city",
        compare: DataTable.byString((r: ApplicationData.rejectedSummary) => r.city),
        name: "City",
        minMax: ("250px", "2fr"),
        view: r => r.city->View.option(React.string),
      },
      {
        id: "companyName",
        compare: DataTable.byString((r: ApplicationData.rejectedSummary) => r.companyName),
        name: "Company Name",
        minMax: ("250px", "1fr"),
        view: r => r.companyName->View.option(React.string),
      },
      {
        id: "language",
        compare: DataTable.byString((r: ApplicationData.rejectedSummary) => Some(
          r.registrationLocal->Local.toString,
        )),
        name: "Language",
        minMax: ("125px", "1fr"),
        view: r => React.string(r.registrationLocal->Local.toString),
      },
      {
        id: "rejectedOn",
        compare: DataTable.byDate((r: ApplicationData.rejectedSummary) => Some(r.rejectedAt)),
        name: "Rejected On",
        minMax: ("150px", "1fr"),
        view: r => React.string(r.rejectedAt->Date.toLocaleDateString),
      },
    ]

    <DataTable
      data={all->byQuery(query, (r: ApplicationData.rejectedSummary) => (r.firstName, r.lastName))}
      columns={columns->forScope(scope)}
      toolbar={<MemberFilter
        value=query onChange=MemberFilter.setQuery placeholder="Name" ariaLabel="Filter by name"
      />}
      configurable=true
      storageKey="applications"
      sortParam="sort"
    >
      <MemberFilter.Empty query noMatch="No matching application found">
        {React.string("There are no rejected applications so far.")}
      </MemberFilter.Empty>
    </DataTable>
  }
}

module Invalid = {
  @react.component
  let make = (~api: Api.t, ~modal: Modal.Interface.t, ~scope: scope) => {
    let (all, _, refreshApplications) =
      api->Hook.getData(
        ~path={apiPrefix(scope) ++ "/invalid"},
        ~decoder=Json.Decode.array(ApplicationData.Decode.invalidSummary),
      )

    let openNewNoteModal = (uuid, note) =>
      Modal.Interface.openModal(
        modal,
        NewNote.Application.modal(~api, ~modal, ~refresh=refreshApplications, uuid, note),
      )

    let query = MemberFilter.useQuery()

    let columns: array<DataTable.column<ApplicationData.invalidSummary>> = [
      {
        id: "id",
        compare: DataTable.byString((r: ApplicationData.invalidSummary) => Some(
          Uuid.toString(r.id),
        )),
        name: "ID",
        minMax: ("100px", "1fr"),
        view: r => <Link.Uuid uuid={r.id} toPath={uuid => "/applications/" ++ uuid} />,
      },
      {
        id: "firstName",
        compare: DataTable.byString((r: ApplicationData.invalidSummary) => r.firstName),
        name: "First Name",
        minMax: ("150px", "1fr"),
        view: r => r.firstName->View.option(React.string),
      },
      {
        id: "lastName",
        compare: DataTable.byString((r: ApplicationData.invalidSummary) => r.lastName),
        name: "Last Name",
        minMax: ("150px", "2fr"),
        view: r => viewLastName(~lastName=r.lastName, ~approvedByRepsAt=r.approvedByRepsAt),
      },
      {
        id: "note",
        compare: DataTable.byString((r: ApplicationData.invalidSummary) =>
          r.note->Option.filter(n => n != "")
        ),
        name: "Note",
        minMax: ("250px", "10fr"),
        view: r =>
          <a onClick={_ => openNewNoteModal(r.id, r.note)}>
            {
              let note = if Option.getOr(r.note, "Add note") == "" {
                "Add note"
              } else {
                Option.getOr(r.note, "Add note")
              }

              React.string(note)
            }
          </a>,
      },
      {
        id: "city",
        compare: DataTable.byString((r: ApplicationData.invalidSummary) => r.city),
        name: "City",
        minMax: ("250px", "2fr"),
        view: r => r.city->View.option(React.string),
      },
      {
        id: "companyName",
        compare: DataTable.byString((r: ApplicationData.invalidSummary) => r.companyName),
        name: "Company Name",
        minMax: ("250px", "1fr"),
        view: r => r.companyName->View.option(React.string),
      },
      {
        id: "language",
        compare: DataTable.byString((r: ApplicationData.invalidSummary) => Some(
          r.registrationLocal->Local.toString,
        )),
        name: "Language",
        minMax: ("125px", "1fr"),
        view: r => React.string(r.registrationLocal->Local.toString),
      },
      {
        id: "invalidatedOn",
        compare: DataTable.byDate((r: ApplicationData.invalidSummary) => Some(r.invalidatedAt)),
        name: "Invalidated On",
        minMax: ("170px", "1fr"),
        view: r => React.string(r.invalidatedAt->Date.toLocaleDateString),
      },
    ]

    <DataTable
      data={all->byQuery(query, (r: ApplicationData.invalidSummary) => (r.firstName, r.lastName))}
      columns={columns->forScope(scope)}
      toolbar={<MemberFilter
        value=query onChange=MemberFilter.setQuery placeholder="Name" ariaLabel="Filter by name"
      />}
      configurable=true
      storageKey="applications"
      sortParam="sort"
    >
      <MemberFilter.Empty query noMatch="No matching application found">
        {React.string("There are no invalidated applications so far.")}
      </MemberFilter.Empty>
    </DataTable>
  }
}

module All = {
  @react.component
  let make = (~api: Api.t, ~modal: Modal.Interface.t, ~scope: scope) => {
    let (all, _, refreshApplications) =
      api->Hook.getData(
        ~path={apiPrefix(scope)},
        ~decoder=Json.Decode.array(ApplicationData.Decode.summary),
      )

    let openNewNoteModal = (uuid, note) =>
      Modal.Interface.openModal(
        modal,
        NewNote.Application.modal(~api, ~modal, ~refresh=refreshApplications, uuid, note),
      )

    let query = MemberFilter.useQuery()

    let columns: array<DataTable.column<ApplicationData.summary>> = [
      {
        id: "id",
        compare: DataTable.byString((r: ApplicationData.summary) => Some(Uuid.toString(r.id))),
        name: "ID",
        minMax: ("100px", "1fr"),
        view: r => <Link.Uuid uuid={r.id} toPath={uuid => "/applications/" ++ uuid} />,
      },
      {
        id: "firstName",
        compare: DataTable.byString((r: ApplicationData.summary) => r.firstName),
        name: "First Name",
        minMax: ("150px", "1fr"),
        view: r => r.firstName->View.option(React.string),
      },
      {
        id: "lastName",
        compare: DataTable.byString((r: ApplicationData.summary) => r.lastName),
        name: "Last Name",
        minMax: ("150px", "2fr"),
        view: r => viewLastName(~lastName=r.lastName, ~approvedByRepsAt=r.approvedByRepsAt),
      },
      {
        id: "note",
        compare: DataTable.byString((r: ApplicationData.summary) =>
          r.note->Option.filter(n => n != "")
        ),
        name: "Note",
        minMax: ("250px", "10fr"),
        view: r =>
          <a onClick={_ => openNewNoteModal(r.id, r.note)}>
            {
              let note = if Option.getOr(r.note, "Add note") == "" {
                "Add note"
              } else {
                Option.getOr(r.note, "Add note")
              }

              React.string(note)
            }
          </a>,
      },
      {
        id: "city",
        compare: DataTable.byString((r: ApplicationData.summary) => r.city),
        name: "City",
        minMax: ("250px", "2fr"),
        view: r => r.city->View.option(React.string),
      },
      {
        id: "companyName",
        compare: DataTable.byString((r: ApplicationData.summary) => r.companyName),
        name: "Company Name",
        minMax: ("250px", "1fr"),
        view: r => r.companyName->View.option(React.string),
      },
      {
        id: "language",
        compare: DataTable.byString((r: ApplicationData.summary) => Some(
          r.registrationLocal->Local.toString,
        )),
        name: "Language",
        minMax: ("125px", "1fr"),
        view: r => React.string(r.registrationLocal->Local.toString),
      },
    ]

    <DataTable
      data={all->byQuery(query, (r: ApplicationData.summary) => (r.firstName, r.lastName))}
      columns={columns->forScope(scope)}
      toolbar={<MemberFilter
        value=query onChange=MemberFilter.setQuery placeholder="Name" ariaLabel="Filter by name"
      />}
      configurable=true
      storageKey="applications"
      sortParam="sort"
    >
      <MemberFilter.Empty query noMatch="No matching application found">
        {React.string("There are no applications so far.")}
      </MemberFilter.Empty>
    </DataTable>
  }
}

let urlToTab = (url: RescriptReactRouter.url): option<ApplicationData.status> => {
  open ApplicationData

  switch url.hash {
  | "all" => None
  | "unverified" => Some(Unverified)
  | "accepted" => Some(Accepted)
  | "rejected" => Some(Rejected)
  | "invalid" => Some(Invalid)
  | _ => Some(Processing)
  }
}

let pageUrl = scope =>
  switch scope {
  | Admin => "/applications"
  | Workplace => "/my-workplace-applications"
  }

let tabToUrl = (~scope=Admin, tab: option<ApplicationData.status>): string => {
  open ApplicationData

  let hash = switch tab {
  | None => "all"
  | Some(Unverified) => "unverified"
  | Some(Accepted) => "accepted"
  | Some(Rejected) => "rejected"
  | Some(Processing) => "processing"
  | Some(Invalid) => "invalid"
  }

  pageUrl(scope) ++ "#" ++ hash
}

@react.component
let make = (~api: Api.t, ~modal: Modal.Interface.t, ~scope=Admin) => {
  let (activeTab, setActiveTab_) = React.useState(_ =>
    RescriptReactRouter.dangerouslyGetInitialUrl()->urlToTab
  )

  let _ = RescriptReactRouter.watchUrl(url => {
    setActiveTab_(_ => urlToTab(url))
  })

  let setActiveTab = f => {
    let newTab = f(activeTab)
    RescriptReactRouter.push(tabToUrl(~scope, newTab))
  }

  let tabHandlers = (activeTab, setActiveTab)

  let (basicStats, _, _) = api->Hook.getData(
    ~path=switch scope {
    | Admin => "/stats/applications/basic"
    | Workplace => "/stats/applications/workplace/basic"
    },
    ~decoder=StatsData.Applications.Decode.basic,
  )

  let (workplace, _, _) =
    api->Hook.getData(
      ~enabled=scope == Workplace,
      ~path="/workplaces/mine",
      ~decoder=WorkplaceData.Decode.summary,
    )

  <Page
    requireAnyRole={switch scope {
    | Admin => [ListApplications]
    | Workplace => [ListOwnWorkplaceApplications]
    }}
  >
    <Page.Title>
      {React.string(
        switch scope {
        | Admin => "Applications"
        | Workplace =>
          switch workplace {
          | Success(w) => "Applications of " ++ w.name
          | _ => "Workplace Applications"
          }
        },
      )}
    </Page.Title>
    {switch (scope, basicStats) {
    | (Admin, Success({unverified})) =>
      if unverified > 0 {
        <Message.Warning>
          <Message.Title> {React.string("Some applicants might be stuck..")} </Message.Title>
          <p> {React.string("Some applications did not pass email verification step yet.")} </p>
          <p>
            {React.string("
              This might be fine! Applicants can always verify email later.
              But it also can mean that some applicants didn't receive a verification email
              or missed the notice about email verification altogether.
              It might be a good idea to
            ")}
            <a onClick={_ => setActiveTab(_ => Some(ApplicationData.Unverified))}>
              {React.string("check the unverified applications")}
            </a>
            {React.string(" to make sure everything is fine.")}
          </p>
        </Message.Warning>
      } else {
        React.null
      }
    | _ => React.null
    }}
    <div className={styles["mainContent"]}>
      <Tabbed.Tabs>
        <Tabbed.Tab value={Some(ApplicationData.Processing)} handlers={tabHandlers}>
          <span> {React.string("Processing")} </span>
          <Chip.Count value={basicStats->RemoteData.map(r => r.processing)} />
        </Tabbed.Tab>
        <Tabbed.Tab
          value={Some(ApplicationData.Unverified)}
          handlers={tabHandlers}
          color=Some("var(--color5)")
        >
          {React.string("Pending Verification")}
          <Chip.Count value={basicStats->RemoteData.map(r => r.unverified)} />
        </Tabbed.Tab>
        <Tabbed.Tab
          value={Some(ApplicationData.Accepted)} handlers={tabHandlers} color=Some("var(--color6)")
        >
          {React.string("Accepted")}
          <Chip.Count value={basicStats->RemoteData.map(r => r.accepted)} />
        </Tabbed.Tab>
        <Tabbed.Tab
          value={Some(ApplicationData.Rejected)} handlers={tabHandlers} color=Some("var(--color7)")
        >
          {React.string("Rejected")}
          <Chip.Count value={basicStats->RemoteData.map(r => r.rejected)} />
        </Tabbed.Tab>
        <Tabbed.Tab
          value={Some(ApplicationData.Invalid)} handlers={tabHandlers} color=Some("var(--color8)")
        >
          {React.string("Invalid")}
          <Chip.Count value={basicStats->RemoteData.map(r => r.invalid)} />
        </Tabbed.Tab>
        <Tabbed.TabSpacer />
        <Tabbed.Tab value={None} handlers={tabHandlers} color=Some("var(--color1)")>
          {React.string("All")}
          <Chip.Count value={basicStats->RemoteData.map(StatsData.Applications.all)} />
        </Tabbed.Tab>
      </Tabbed.Tabs>
      <Tabbed.Content tab={Some(ApplicationData.Processing)} handlers={tabHandlers}>
        <Processing api modal scope />
      </Tabbed.Content>
      <Tabbed.Content tab={Some(ApplicationData.Unverified)} handlers={tabHandlers}>
        <Unverified api modal scope />
      </Tabbed.Content>
      <Tabbed.Content tab={Some(ApplicationData.Accepted)} handlers={tabHandlers}>
        <Accepted api modal scope />
      </Tabbed.Content>
      <Tabbed.Content tab={Some(ApplicationData.Rejected)} handlers={tabHandlers}>
        <Rejected api modal scope />
      </Tabbed.Content>
      <Tabbed.Content tab={Some(ApplicationData.Invalid)} handlers={tabHandlers}>
        <Invalid api modal scope />
      </Tabbed.Content>
      <Tabbed.Content tab={None} handlers={tabHandlers}>
        <All api modal scope />
      </Tabbed.Content>
    </div>
  </Page>
}
