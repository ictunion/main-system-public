@module external styles: {..} = "./MemberDetail/styles.module.scss"

open Data

// todo: we should make Note editable also in application detail
// https://github.com/ictunion/main-system/issues/164
let layout: DataGrid.t<MemberData.detail> = [
  {
    label: "Membership",
    cells: [
      {
        label: "Member Number",
        view: d => MemberSummaryTable.viewPaddedNumber(d.memberNumber, ()),
        minmax: ("250px", "690px"),
      },
      {
        id: "language",
        label: "Language",
        view: d => View.option(d.language, React.string),
        minmax: ("200px", "200px"),
      },
      {
        label: "Application",
        view: d =>
          View.option(d.applicationId, uuid =>
            <a onClick={_ => RescriptReactRouter.push("/applications/" ++ Uuid.toString(uuid))}>
              {React.string(uuid->Uuid.toString)}
            </a>
          ),
        minmax: ("250px", "655px"),
      },
    ],
  },
  {
    label: "Personal Information",
    cells: [
      {
        id: "firstName",
        label: "First Name",
        view: d => View.option(d.firstName, React.string),
        minmax: ("300px", "900px"),
      },
      {
        id: "lastName",
        label: "Last Name",
        view: d => View.option(d.lastName, React.string),
        minmax: ("225px", "665px"),
      },
      {
        id: "dateOfBirth",
        label: "Date of Birth",
        view: d => View.option(d.dateOfBirth, a => a->Date.toLocaleDateString->React.string),
        minmax: ("250px", "250px"),
      },
    ],
  },
  {
    label: "Contacts",
    cells: [
      {
        id: "email",
        label: "Email",
        view: d => View.option(d.email, email => <Link.Email email />),
        minmax: ("300px", "900px"),
      },
      {
        id: "phoneNumber",
        label: "Phone Number",
        view: d => View.option(d.phoneNumber, phoneNumber => <Link.Tel phoneNumber />),
        minmax: ("150px", "500px"),
      },
    ],
  },
  {
    label: "Address",
    cells: [
      {
        id: "address",
        label: "Address",
        view: d => View.option(d.address, React.string),
        minmax: ("450px", "900px"),
      },
      {
        id: "city",
        label: "City",
        view: d => View.option(d.city, React.string),
        minmax: ("150px", "500px"),
      },
      {
        id: "postalCode",
        label: "Postal Code",
        view: d => View.option(d.postalCode, React.string),
        minmax: ("150px", "150px"),
      },
    ],
  },
  {
    label: "Notes",
    cells: [
      {
        label: "Note",
        view: d => View.option(d.note, React.string),
        minmax: ("150px", "1500px"),
      },
    ],
  },
]

/* What a workplace executive committee member sees of one of their colleagues.

   Orca redacts date of birth, address, city, postal code and the staff note
   before they ever leave the server (see `redact_for_workplace_executive`), so
   this is not a security boundary -- it just avoids rendering rows of blanks. */
let workplaceExecutiveLayout: DataGrid.t<MemberData.detail> = [
  {
    label: "Membership",
    cells: [
      {
        label: "Member Number",
        view: d => MemberSummaryTable.viewPaddedNumber(d.memberNumber, ()),
        minmax: ("250px", "690px"),
      },
      {
        label: "Language",
        view: d => View.option(d.language, React.string),
        minmax: ("200px", "200px"),
      },
    ],
  },
  {
    label: "Personal Information",
    cells: [
      {
        label: "First Name",
        view: d => View.option(d.firstName, React.string),
        minmax: ("300px", "900px"),
      },
      {
        label: "Last Name",
        view: d => View.option(d.lastName, React.string),
        minmax: ("225px", "665px"),
      },
    ],
  },
  {
    label: "Contacts",
    cells: [
      {
        label: "Email",
        view: d => View.option(d.email, email => <Link.Email email />),
        minmax: ("300px", "900px"),
      },
      {
        label: "Phone Number",
        view: d => View.option(d.phoneNumber, phoneNumber => <Link.Tel phoneNumber />),
        minmax: ("150px", "500px"),
      },
    ],
  },
]

let timeRows: array<RowBasedTable.row<MemberData.detail>> = [
  ("Created", d => d.createdAt->Date.toLocaleString->React.string),
  (
    "Onboarded at",
    d => View.option(d.onboardingFinishAt, a => a->Date.toLocaleString->React.string),
  ),
  ("Left at", d => View.option(d.leftAt, a => a->Date.toLocaleString->React.string)),
]

module Loading = {
  @react.component
  let make = () => {
    React.string("loading...")
  }
}

module Actions = {
  open MemberData

  module Accept = {
    type acceptTabs =
      | Create
      | Pair

    @react.component
    let make = (~modal, ~api, ~id, ~setDetail) => {
      let (error, setError) = React.useState(() => None)
      let tabHandlers = Tabbed.make(Create)
      let doAccept = (_: JsxEvent.Mouse.t) => {
        let req =
          api->Api.patchJson(
            ~path="/members/" ++ Uuid.toString(id) ++ "/accept",
            ~decoder=MemberData.Decode.detail,
            ~body=JSON.Encode.null,
          )

        req->Future.get(res => {
          switch res {
          | Ok(data) => {
              setDetail(_ => RemoteData.Success(data))
              Modal.Interface.closeModal(modal)
            }
          | Error(e) => setError(_ => Some(e))
          }
        })
      }

      let (selectedId, setId) = React.useState(_ => None)

      let selectId = (event: JsxEvent.Form.t) => {
        let newVal = ReactEvent.Form.currentTarget(event)["value"]
        setId(_ => Some(newVal))
      }

      let doPair = (_: JsxEvent.Mouse.t) => {
        let uuid = switch selectedId {
        | Some(uuid) => Json.Encode.string(uuid)
        | None => Json.Encode.null
        }
        let req =
          api->Api.patchJson(
            ~path="/members/" ++ Uuid.toString(id) ++ "/pair_oid",
            ~decoder=MemberData.Decode.detail,
            ~body=Json.Encode.object([("sub", uuid)]),
          )

        req->Future.get(res => {
          switch res {
          | Ok(data) => {
              setDetail(_ => RemoteData.Success(data))
              Modal.Interface.closeModal(modal)
            }
          | Error(e) => setError(_ => Some(e))
          }
        })
      }

      let (candidates: Api.webData<array<Session.user>>, _, _) =
        api->Hook.getData(
          ~path="/members/" ++ Uuid.toString(id) ++ "/list_candidate_users",
          ~decoder=Json.Decode.array(Session.Decode.user),
        )

      <Modal.Content>
        <Tabbed.Tabs>
          <Tabbed.Tab value=Create handlers=tabHandlers> {React.string("Create")} </Tabbed.Tab>
          <Tabbed.Tab value=Pair handlers=tabHandlers> {React.string("Pair Existing")} </Tabbed.Tab>
        </Tabbed.Tabs>
        <Tabbed.Content tab=Create handlers=tabHandlers>
          <div className={styles["modalBody"]}>
            <p> {React.string("Accept member and allow them to access internal resources.")} </p>
            {switch error {
            | None => React.null
            | Some(err) => <Message.Error> {React.string(err->Api.showError)} </Message.Error>
            }}
          </div>
          <Button.Panel>
            <Button onClick={_ => modal->Modal.Interface.closeModal}>
              {React.string("Cancel")}
            </Button>
            <Button variant=Button.Cta onClick=doAccept> {React.string("Accept member")} </Button>
          </Button.Panel>
        </Tabbed.Content>
        <Tabbed.Content tab=Pair handlers=tabHandlers>
          <div className={styles["modalBody"]}>
            <p> {React.string("Pair existing OID account with member")} </p>
            {switch candidates {
            | Idle => <Loading />
            | Loading => <Loading />
            | Failure(err) => React.string(Api.showError(err))
            | Success(candidates) =>
              if candidates == [] {
                React.string("No candidates found")
              } else {
                <div className={styles["radioList"]}>
                  {candidates
                  ->Array.map(user => {
                    <label className={styles["radio"]}>
                      <input value={user.id->Uuid.toString} type_="radio" onInput=selectId />
                      {React.string(user.email->Data.Email.toString)}
                    </label>
                  })
                  ->React.array}
                </div>
              }
            }}
            {switch error {
            | None => React.null
            | Some(err) => <Message.Error> {React.string(err->Api.showError)} </Message.Error>
            }}
          </div>
          <Button.Panel>
            <Button onClick={_ => modal->Modal.Interface.closeModal}>
              {React.string("Cancel")}
            </Button>
            <Button variant=Button.Cta onClick=doPair disabled={selectedId == None}>
              {React.string("Pair Selected")}
            </Button>
          </Button.Panel>
        </Tabbed.Content>
      </Modal.Content>
    }
  }

  module Remove = {
    @react.component
    let make = (~modal, ~api, ~id, ~setDetail) => {
      let (error, setError) = React.useState(() => None)

      let doRemove = (_: JsxEvent.Mouse.t) => {
        let req =
          api->Api.deleteJson(
            ~path="/members/" ++ Uuid.toString(id),
            ~decoder=MemberData.Decode.detail,
            ~body=None,
          )

        req->Future.get(res => {
          switch res {
          | Ok(data) => {
              setDetail(_ => RemoteData.Success(data))
              Modal.Interface.closeModal(modal)
            }
          | Error(e) => setError(_ => Some(e))
          }
        })
      }

      <Modal.Content>
        <p> {React.string("Remove member and reject their access to organization resources.")} </p>
        {switch error {
        | None => React.null
        | Some(err) => <Message.Error> {React.string(err->Api.showError)} </Message.Error>
        }}
        <Button.Panel>
          <Button onClick={_ => modal->Modal.Interface.closeModal}>
            {React.string("Cancel")}
          </Button>
          <Button variant=Button.Danger onClick=doRemove> {React.string("Remove Member")} </Button>
        </Button.Panel>
      </Modal.Content>
    }
  }

  let acceptModal = (~modal, ~api, ~id, ~setDetail): Modal.modalContent => {
    title: "Accept Member",
    content: <Accept modal api id setDetail />,
  }

  let removeModal = (~modal, ~api, ~id, ~setDetail): Modal.modalContent => {
    title: "Remove Member",
    content: <Remove modal api id setDetail />,
  }

  @react.component
  let make = (~status, ~modal, ~api, ~id, ~setDetail, ~hasSub, ~hasWorkplace, ~vcardButton) => {
    let (oidError, setOidError) = React.useState(() => None)
    let (oidScheduled, setOidScheduled) = React.useState(() => false)

    let doCreateOidAccount = (_: JsxEvent.Mouse.t) => {
      let req =
        api->Api.postJson(
          ~path="/members/" ++ Uuid.toString(id) ++ "/create_oid_account",
          ~decoder=Api.Decode.acceptedResponse,
          ~body=JSON.Encode.null,
        )
      req->Future.get(res => {
        switch res {
        | Ok(_) => setOidScheduled(_ => true)
        | Error(e) => setOidError(_ => Some(e))
        }
      })
    }

    let createOidButton = if hasSub || oidScheduled {
      React.null
    } else {
      <Button variant=Button.Cta onClick=doCreateOidAccount>
        {React.string("Create Keycloak Account")}
      </Button>
    }

    <>
      {switch oidError {
      | Some(err) => <Message.Error> {React.string(err->Api.showError)} </Message.Error>
      | None => React.null
      }}
      {switch status {
      | NewMember =>
        <Button.Panel>
          vcardButton
          {if hasWorkplace {
            <Button
              variant=Button.Cta
              onClick={_ =>
                RescriptReactRouter.push("/members/" ++ Uuid.toString(id) ++ "/workplacewelcome")}
            >
              {React.string("Send workplace welcome email")}
            </Button>
          } else {
            <Button
              variant=Button.Cta
              onClick={_ =>
                RescriptReactRouter.push("/members/" ++ Uuid.toString(id) ++ "/welcome")}
            >
              {React.string("Send welcome email")}
            </Button>
          }}
          <Button
            variant=Button.Cta
            onClick={_ =>
              modal->Modal.Interface.openModal(acceptModal(~modal, ~api, ~id, ~setDetail))}
          >
            {React.string("Accept member")}
          </Button>
          createOidButton
          <Button
            variant=Button.Danger
            onClick={_ =>
              modal->Modal.Interface.openModal(removeModal(~modal, ~api, ~id, ~setDetail))}
          >
            {React.string("Remove member")}
          </Button>
        </Button.Panel>
      | CurrentMember =>
        <Button.Panel>
          vcardButton
          createOidButton
          <Button
            variant=Button.Danger
            onClick={_ =>
              modal->Modal.Interface.openModal(removeModal(~modal, ~api, ~id, ~setDetail))}
          >
            {React.string("Remove member")}
          </Button>
        </Button.Panel>
      | PastMember => <Button.Panel> vcardButton </Button.Panel>
      }}
    </>
  }
}

module MemberWorkplaceSelect = {
  module Loading = {
    @react.component
    let make = () => <>
      <dt> {React.string("Workplace:")} </dt>
      <dd>
        <select disabled={true}>
          <option> {React.string("(loading...)")} </option>
        </select>
      </dd>
    </>
  }

  module Active = {
    let viewWorkplaces = (workplace: WorkplaceData.summary) => {
      <option key={workplace.id->Uuid.toString} value={workplace.id->Uuid.toString}>
        {React.string(workplace.name)}
      </option>
    }

    @react.component
    let make = (
      ~api,
      ~detail: MemberData.detail,
      ~setDetail,
      ~workplaces: array<WorkplaceData.summary>,
    ) => {
      let (workplaceId, setWorkplaceId) = React.useState(() => detail.workplaceId)
      // Assigning to a workplace (whether the plain PUT below or switching away
      // entirely) always clears representative status server-side -- mirror
      // that here so the checkbox never shows stale state for a workplace the
      // member was just moved out of.
      let (isRepresentative, setIsRepresentative) = React.useState(() =>
        detail.isRepresentative->Option.getOr(false)
      )

      let onWorkplaceChange = e => {
        let value = ReactEvent.Form.currentTarget(e)["value"]

        // remove current workplace -> workplaceID that is assigned before this change event
        let _ = workplaceId->Option.map(workplaceId => {
          let _ =
            api->Api.deleteJson(
              ~path="/workplaces/" ++
              Uuid.toString(workplaceId) ++
              "/members/" ++
              Uuid.toString(detail.id),
              ~decoder=Api.Decode.acceptedResponse,
              ~body=None,
            )
        })

        // get selected/new workplace ID or None
        let newWorkplaceId = switch value {
        | "" => None
        | v => Some(Uuid.unsafeFromString(v))
        }

        // add new workplace if user selected valid workplace from menu
        let _ =
          newWorkplaceId->Option.map(newWorkplaceId =>
            api->Api.put(
              ~path="/workplaces/" ++
              Uuid.toString(newWorkplaceId) ++
              "/members/" ++
              Uuid.toString(detail.id),
              ~decoder=Api.Decode.acceptedResponse,
            )
          )

        setWorkplaceId(_ => newWorkplaceId)
        setIsRepresentative(_ => false)
        // keep page detail in sync so the welcome email button follows the workplace
        setDetail(prev => prev->RemoteData.map(d => {...d, MemberData.workplaceId: newWorkplaceId}))
      }

      let onRepresentativeChange = (workplaceId, e) => {
        let checked = ReactEvent.Form.currentTarget(e)["checked"]

        let path = if checked {
          "/workplaces/" ++
          Uuid.toString(workplaceId) ++
          "/members/" ++
          Uuid.toString(detail.id) ++ "/is_representative"
        } else {
          "/workplaces/" ++ Uuid.toString(workplaceId) ++ "/members/" ++ Uuid.toString(detail.id)
        }

        let _ = api->Api.put(~path, ~decoder=Api.Decode.acceptedResponse)

        setIsRepresentative(_ => checked)
      }

      <>
        <dt> {React.string("Workplace:")} </dt>
        <dd>
          <select
            defaultValue={switch detail.workplaceId {
            | Some(id) => Uuid.toString(id)
            | None => ""
            }}
            onChange=onWorkplaceChange
          >
            <option value=""> {React.string("(none)")} </option>
            {switch detail.workplaceId {
            // still assigned to a workplace that has since become inactive
            | Some(id) if !(workplaces->Array.some(w => w.id == id)) =>
              <option value={Uuid.toString(id)}> {React.string("(inactive workplace)")} </option>
            | _ => React.null
            }}
            {workplaces->Array.map(viewWorkplaces)->React.array}
          </select>
        </dd>
        {switch workplaceId {
        | Some(wid) =>
          <>
            <dt> {React.string("Representative:")} </dt>
            <dd>
              <label>
                <input
                  type_="checkbox"
                  checked=isRepresentative
                  onChange={onRepresentativeChange(wid, ...)}
                />
              </label>
            </dd>
          </>
        | None => React.null
        }}
      </>
    }
  }

  @react.component
  let make = (~api, ~detail: Api.webData<MemberData.detail>, ~setDetail) => {
    let (workplaces, _, _) =
      api->Hook.getData(
        ~path="/workplaces/assignable",
        ~decoder=Json.Decode.array(WorkplaceData.Decode.summary),
      )

    {
      switch (detail, workplaces) {
      | (Success(detail), Success(workplaces)) => <Active api detail setDetail workplaces />
      | _ => <Loading />
      }
    }
  }
}

/* Back link to the Missing Dues page, shown only when the member actually has
   an unpaid month. Shares the payment history request with the Payments tab.
   Nothing is shown while loading or on failure. */
module MissingDuesButton = {
  @react.component
  let make = (
    ~paymentsData: Api.webData<array<PaymentData.transaction>>,
    ~detail: MemberData.detail,
    ~path="/missing-dues",
  ) => {
    let hasMissing = PaymentHistory.hasMissingMonth(
      ~joinDate=PaymentHistory.joinDateOf(detail),
      ~leftAt=detail.leftAt,
      ~paymentsData,
    )

    if hasMissing {
      <Page.BackButton name="missing dues" path />
    } else {
      React.null
    }
  }
}

/* Opens the missing dues email page, shown on the Payments tab only when the
 member has an unpaid month there (same check as MissingDuesButton). */
/* DD.MM.YYYY in local time */
let formatDay = (date: Date.t) => {
  let pad = n => n->Int.toString->String.padStart(2, "0")
  pad(Date.getDate(date)) ++
  "." ++
  pad(Date.getMonth(date) + 1) ++
  "." ++
  Int.toString(Date.getFullYear(date))
}

/* Every logged reminder sent to the member, newest first; read only. */
module RemindersPanel = {
  let viewKind = (c: MemberData.reminder) =>
    switch c.kind {
    | "missing_dues" => "Missing dues"
    | other => other
    }

  @react.component
  let make = (~reminders: array<MemberData.reminder>) =>
    <ul className={styles["reminders"]}>
      {reminders
      ->Array.map(c =>
        <li key={Uuid.toString(c.id)}>
          <header>
            <strong> {React.string(viewKind(c) ++ " " ++ c.channel)} </strong>
            <span> {React.string(c.remindedAt->Date.toLocaleString)} </span>
          </header>
          <p>
            {React.string(
              c.recipient->Option.mapOr("", r => "To " ++ r ++ ", ") ++
              "sent by " ++
              c.remindedByName,
            )}
          </p>
        </li>
      )
      ->React.array}
    </ul>
}

/* Top of the Payments tab: "Send missing dues email" while a month is missing,
 and the date of the latest reminder, which opens the whole reminder history. */
module MissingDuesEmailButton = {
  @react.component
  let make = (
    ~api: Api.t,
    ~paymentsData: Api.webData<array<PaymentData.transaction>>,
    ~detail: MemberData.detail,
  ) => {
    let (reminders, _, _) =
      api->Hook.getData(
        ~path="/members/" ++ Uuid.toString(detail.id) ++ "/reminders",
        ~decoder=Json.Decode.array(MemberData.Decode.reminder),
      )
    let (isOpen, setOpen) = React.useState(() => false)

    let hasMissing = PaymentHistory.hasMissingMonth(
      ~joinDate=PaymentHistory.joinDateOf(detail),
      ~leftAt=detail.leftAt,
      ~paymentsData,
    )
    let latest = switch reminders {
    | Success(rows) => rows->Array.get(0)
    | _ => None
    }

    if hasMissing || latest->Option.isSome {
      <div className={styles["missingDuesEmail"]}>
        {hasMissing
          ? <Button
              onClick={_ =>
                RescriptReactRouter.push(
                  "/members/" ++ Uuid.toString(detail.id) ++ "/missing-dues-email",
                )}
            >
              {React.string("Send missing dues email (currently paying)")}
            </Button>
          : React.null}
        {switch latest {
        | Some(c) =>
          <button
            type_="button" className={styles["contactedOn"]} onClick={_ => setOpen(_ => true)}
          >
            {React.string("Contacted on " ++ formatDay(c.remindedAt))}
          </button>
        | None => React.null
        }}
        {switch (isOpen, reminders) {
        | (true, Success(rows)) =>
          <Notes.Drawer
            title={React.string("Reminder history")}
            ariaLabel="Reminder history"
            onClose={() => setOpen(_ => false)}
          >
            <RemindersPanel reminders=rows />
          </Notes.Drawer>
        | _ => React.null
        }}
      </div>
    } else {
      React.null
    }
  }
}

/* Requests the files only once rendered, i.e. when the Files tab is open --
 workplace reps never get that tab, so they never hit the staff-only endpoint. */
module FilesTab = {
  @react.component
  let make = (~api: Api.t, ~id: Uuid.t) => {
    let (filesData, _, _) =
      api->Hook.getData(
        ~path="/members/" ++ Uuid.toString(id) ++ "/files",
        ~decoder=Json.Decode.array(Data.Decode.file),
      )

    <DataGrid
      data=filesData
      layout={[
        {
          label: "",
          cells: [
            {
              label: "Files",
              minmax: ("150px,", "600px"),
              view: files => View.filesTable(~api, ~files),
            },
          ],
        },
      ]}
    />
  }
}

/* The change log of the member's personal data, newest first. Mounted only
 while its tab is open; the page remounts it after an edit to refetch. */
module HistoryTab = {
  let viewValue = value => value == "" ? "—" : value

  let viewAuthor = (entry: MemberData.historyEntry) => {
    let who = switch (entry.changedByName, entry.changedBy) {
    | (Some(name), _) => name
    | (None, Some(sub)) => "Keycloak user " ++ sub->Uuid.toString->String.slice(~start=0, ~end=8)
    | (None, None) => "manual SQL"
    }
    entry.changeSource->Option.mapOr(who, source => who ++ " (" ++ source ++ ")")
  }

  @react.component
  let make = (~api: Api.t, ~detail: MemberData.detail) => {
    let (historyData, _, _) =
      api->Hook.getData(
        ~path="/members/" ++ Uuid.toString(detail.id) ++ "/history",
        ~decoder=Json.Decode.array(MemberData.Decode.historyEntry),
      )

    <div className={styles["occupations"]}>
      {switch historyData {
      | Success([]) => <p> {React.string("No changes recorded yet.")} </p>
      | Success(entries) =>
        <table>
          <thead>
            <tr>
              <th> {React.string("When")} </th>
              <th> {React.string("Changes")} </th>
              <th> {React.string("By")} </th>
            </tr>
          </thead>
          <tbody>
            {entries
            ->MemberData.historyChanges(~current=detail)
            ->Array.mapWithIndex(((entry, changes), i) =>
              <tr key={Int.toString(i)}>
                <td> {entry.changedAt->Date.toLocaleString->React.string} </td>
                <td>
                  {changes
                  ->Array.map(((label, old, new)) =>
                    <div key=label>
                      {React.string(label ++ ": " ++ viewValue(old) ++ " → " ++ viewValue(new))}
                    </div>
                  )
                  ->React.array}
                </td>
                <td> {entry->viewAuthor->React.string} </td>
              </tr>
            )
            ->React.array}
          </tbody>
        </table>
      | Failure(err) => <p> {React.string(Api.showError(err))} </p>
      | _ => <Loading />
      }}
    </div>
  }
}

type tabs =
  | Metadata
  | Files
  | History
  | Occupations
  | Payments
  | QrCodes
  | Workplace

let viewOccupation = (
  ~api: Api.t,
  ~memberId,
  ~setOccupationsData,
  occupation: MemberData.occupation,
) => {
  let doDelete = _ => {
    let req =
      api->Api.deleteJson(
        ~path="/members/" ++
        Uuid.toString(memberId) ++
        "/occupations/" ++
        Uuid.toString(occupation.id),
        ~decoder=Api.Decode.acceptedResponse,
        ~body=None,
      )

    req->Future.get(res => {
      switch res {
      | Ok(_) =>
        setOccupationsData(prev =>
          prev->RemoteData.map(
            xs => xs->Array.filter((o: MemberData.occupation) => o.id != occupation.id),
          )
        )
      | Error(_) => ()
      }
    })
  }

  <tr key={occupation.id->Uuid.toString}>
    <td> {occupation.companyName->View.option(React.string)} </td>
    <td> {occupation.position->View.option(React.string)} </td>
    <td> {occupation.start->MemberData.viewOccupationDate->React.string} </td>
    <td> {occupation.end->Option.mapOr("now", MemberData.viewOccupationDate)->React.string} </td>
    <td> {React.string(occupation.source)} </td>
    <td> {occupation.createdAt->Date.toLocaleDateString->React.string} </td>
    <td>
      {if occupation.source != "application" {
        <SessionContext.RequireRole anyOf=[Session.ManageMembers]>
          <Button variant=Button.Danger onClick=doDelete> {React.string("Delete")} </Button>
        </SessionContext.RequireRole>
      } else {
        React.null
      }}
    </td>
  </tr>
}

module AddOccupation = {
  let emptyOccupation: MemberData.newOccupation = {companyName: "", position: "", source: "orca"}

  let fromCurrent = (current: MemberData.occupation): MemberData.newOccupation => {
    companyName: current.companyName->Option.map(name => "Ex-" ++ name)->Option.getOr(""),
    position: current.position->Option.getOr(""),
    source: "orca",
  }

  @react.component
  let make = (
    ~modal,
    ~api: Api.t,
    ~id,
    ~current: option<MemberData.occupation>,
    ~setOccupationsData,
  ) => {
    let (newOccupation, setNewOccupation) = React.useState(_ =>
      current->Option.mapOr(emptyOccupation, fromCurrent)
    )
    let (error, setError) = React.useState(() => None)

    let onSubmit = _ => {
      let body = MemberData.Encode.newOccupation(newOccupation)
      let req =
        api->Api.postJson(
          ~path="/members/" ++ Uuid.toString(id) ++ "/occupations",
          ~decoder=MemberData.Decode.occupation,
          ~body,
        )

      req->Future.get(res => {
        switch res {
        | Ok(data) => {
            setOccupationsData(prev => prev->RemoteData.map(xs => Array.concat([data], xs)))
            Modal.Interface.closeModal(modal)
          }
        | Error(e) => setError(_ => Some(e))
        }
      })
    }

    <Form onSubmit>
      <Form.TextField
        label="Company Name"
        placeholder="Evil corp."
        value=newOccupation.companyName
        onInput={companyName => setNewOccupation(o => {...o, companyName})}
      />
      <Form.TextField
        label="Position"
        placeholder="Site Reliability Engineer"
        value=newOccupation.position
        onInput={position => setNewOccupation(o => {...o, position})}
      />
      <Button.Panel>
        <Button
          type_="button" variant=Button.Danger onClick={_ => modal->Modal.Interface.closeModal}
        >
          {React.string("Cancel")}
        </Button>
        <Button type_="submit" variant=Button.Cta> {React.string("Add Occupation")} </Button>
      </Button.Panel>
      {switch error {
      | None => React.null
      | Some(err) => <Message.Error> {React.string(err->Api.showError)} </Message.Error>
      }}
    </Form>
  }
}

let addOccupationModal = (~api, ~modal, ~id, ~current, ~setOccupationsData): Modal.modalContent => {
  title: "Add Occupation",
  content: <AddOccupation modal api id current setOccupationsData />,
}

@react.component
let make = (~api, ~bankApi, ~bankEnabled, ~id, ~modal) => {
  let (detail: Api.webData<MemberData.detail>, setDetail, _) =
    api->Hook.getData(~path="/members/" ++ Uuid.toString(id), ~decoder=MemberData.Decode.detail)

  let status = RemoteData.map(detail, MemberData.getStatus)

  /* A workplace executive reaches this page through /my-workplace and holds none
     of the staff roles. Orca serves them a redacted record for members of their
     own workplace only, so the page has to be shown without the staff sections
     rather than not shown at all. */
  let session = React.useContext(SessionContext.context)

  let isStaff =
    session->RemoteData.unwrap(~default=false, s => Session.hasRole(s, ~role=Session.ListMembers))

  /* Staff see any member's payment history via payment-history; a workplace
     executive via view-workplace-payment-history, which the bank service
     scopes to their own workplace's members. Also requires the bank feature
     itself to be configured -- a role alone isn't enough when there's no bank
     backend to call. */
  let canSeePayments =
    bankEnabled &&
    session->RemoteData.unwrap(~default=false, s =>
      Session.hasBankRole(s, ~role=Session.PaymentHistory) ||
      Session.hasBankRole(s, ~role=Session.WorkplacePaymentHistory)
    )

  let tabHandlers = Tabbed.make(isStaff ? Occupations : Payments)

  /* Single payment history request, shared by the Payments tab and the Missing
     Dues back button. Skipped without a payment role (and until the member
     number is known). */
  let (paymentsData, _, _) = bankApi->Hook.getData(
    ~enabled=canSeePayments &&
    switch detail {
    | Success(_) => true
    | _ => false
    },
    ~path="/payments/" ++
    detail->RemoteData.unwrap(~default="", d => Int.toString(d.memberNumber)) ++ "/history",
    ~decoder=PaymentData.Decode.history,
  )

  let (occupationsData, setOccupationsData, _) =
    api->Hook.getData(
      ~path="/members/" ++ Uuid.toString(id) ++ "/occupations",
      ~decoder=Json.Decode.array(MemberData.Decode.occupation),
    )

  let mainOccupation = occupationsData->RemoteData.map(xs => xs->Array.get(0))

  let openAddOccupationModal = _ => {
    let current = mainOccupation->RemoteData.toOption->Option.flatMap(x => x)
    modal->Modal.Interface.openModal(
      addOccupationModal(~api, ~modal, ~id, ~current, ~setOccupationsData),
    )
  }

  /* A workplace executive reaches this page through /my-workplace and holds none
     of the staff roles. Orca serves them a redacted record for members of their
     own workplace only, so the page has to be shown without the staff sections
     rather than not shown at all. */
  let session = React.useContext(SessionContext.context)

  let isStaff =
    session->RemoteData.unwrap(~default=false, s => Session.hasRole(s, ~role=Session.ListMembers))

  let canManageMembers =
    session->RemoteData.unwrap(~default=false, s => Session.hasRole(s, ~role=Session.ManageMembers))

  let (editing, setEditing) = React.useState(() => false)
  // Bumped on every save so the History tab refetches
  let (historyVersion, setHistoryVersion) = React.useState(() => 0)

  let saveEdit = edit =>
    api
    ->Api.patchJson(
      ~path="/members/" ++ Uuid.toString(id),
      ~decoder=MemberData.Decode.detail,
      ~body=MemberData.Encode.edit(edit),
    )
    ->Future.mapOk(saved => {
      setDetail(_ => RemoteData.Success(saved))
      setEditing(_ => false)
      setHistoryVersion(v => v + 1)
    })

  <Page requireAnyRole=[ListMembers, ListOwnWorkplaceMembers] mainResource=detail>
    <header className={styles["header"]}>
      <h1 className={styles["title"]}>
        {React.string("Member ")}
        <span className={styles["titleId"]}>
          {switch detail {
          | Success(d) => d.id->Uuid.toString->React.string
          | _ => React.string("...")
          }}
        </span>
      </h1>
      <div className={styles["navButtons"]}>
        <SessionContext.RequireRole anyOf=[Session.ListMembers]>
          <Page.BackButton name="members" path={status->RemoteData.toOption->Members.tabToUrl} />
        </SessionContext.RequireRole>
        <SessionContext.RequireRole anyOf=[Session.ListWorkplaces]>
          <SessionContext.RequireRole anyOf=[Session.ListMembers]>
            {switch detail {
            | Success(d) =>
              switch d.workplaceId {
              | Some(wid) =>
                <Page.BackButton
                  name="workplace members" path={"/workplaces/" ++ Uuid.toString(wid) ++ "/members"}
                />
              | None => React.null
              }
            | _ => React.null
            }}
          </SessionContext.RequireRole>
        </SessionContext.RequireRole>
        <RequireFeature enabled=bankEnabled>
          <SessionContext.RequireRole anyOf=[Session.ListMembers]>
            <SessionContext.RequireBankRole anyOf=[Session.PaymentHistory]>
              {switch detail {
              | Success(d) => <MissingDuesButton paymentsData detail=d />
              | _ => React.null
              }}
            </SessionContext.RequireBankRole>
          </SessionContext.RequireRole>
        </RequireFeature>
        {if isStaff {
          React.null
        } else {
          <>
            <Page.BackButton name="my workplace" path="/my-workplace" />
            <RequireFeature enabled=bankEnabled>
              <SessionContext.RequireBankRole anyOf=[Session.WorkplacePaymentHistory]>
                {switch detail {
                | Success(d) =>
                  <MissingDuesButton paymentsData detail=d path="/my-workplace-missing-dues" />
                | _ => React.null
                }}
              </SessionContext.RequireBankRole>
            </RequireFeature>
          </>
        }}
      </div>
      <dl className={styles["headerRow"]}>
        <dt> {React.string("Status:")} </dt>
        <dd>
          <Chip.MemberStatus value=status />
        </dd>
        <SessionContext.RequireRole anyOf=[Session.ManageWorkplaces]>
          <MemberWorkplaceSelect api detail setDetail />
        </SessionContext.RequireRole>
      </dl>
    </header>
    {switch (editing, detail) {
    | (true, Success(d)) =>
      <MemberEditForm detail=d layout onSave=saveEdit onCancel={() => setEditing(_ => false)} />
    | _ =>
      <>
        <DataGrid layout={isStaff ? layout : workplaceExecutiveLayout} data=detail />
        {switch detail {
        | Success(_) if canManageMembers =>
          <Button.Panel>
            <Button onClick={_ => setEditing(_ => true)}> {React.string("Edit")} </Button>
          </Button.Panel>
        | _ => React.null
        }}
      </>
    }}
    <DataGrid
      data=mainOccupation
      layout={[
        {
          label: "Last Occupation",
          cells: [
            {
              label: "Company",
              view: d =>
                d
                ->Option.flatMap((a: MemberData.occupation) => a.companyName)
                ->View.option(React.string),
              minmax: ("150px", "900px"),
            },
            {
              label: "Position",
              view: d => d->Option.flatMap(a => a.position)->View.option(React.string),
              minmax: ("150px", "665px"),
            },
          ],
        },
      ]}
    />
    <Tabbed.Tabs>
      {if isStaff {
        <Tabbed.Tab value=Occupations handlers=tabHandlers>
          {React.string("Occupations")}
        </Tabbed.Tab>
      } else {
        React.null
      }}
      {if canSeePayments {
        <>
          <Tabbed.Tab value=Payments handlers=tabHandlers> {React.string("Payments")} </Tabbed.Tab>
          <Tabbed.Tab value=QrCodes handlers=tabHandlers> {React.string("QR Codes")} </Tabbed.Tab>
        </>
      } else {
        React.null
      }}
      {if isStaff {
        <>
          <Tabbed.Tab value=Metadata handlers=tabHandlers> {React.string("Metadata")} </Tabbed.Tab>

          /* Files are scanned membership applications -- signatures and identity
           documents. Staff only, regardless of workplace scope. */
          <Tabbed.Tab value=Files handlers=tabHandlers> {React.string("Files")} </Tabbed.Tab>
          <Tabbed.Tab value=History handlers=tabHandlers> {React.string("History")} </Tabbed.Tab>
        </>
      } else {
        React.null
      }}
      // <Tabbed.Tab value=Workplace handlers=tabHandlers> {React.string("Workplace")} </Tabbed.Tab>
    </Tabbed.Tabs>
    {if isStaff {
      <Tabbed.Content tab=Occupations handlers=tabHandlers>
        <div className={styles["occupations"]}>
          <table>
            <thead>
              <tr>
                <th> {React.string("Company")} </th>
                <th> {React.string("Position")} </th>
                <th> {React.string("Start")} </th>
                <th> {React.string("End")} </th>
                <th> {React.string("Source")} </th>
                <th> {React.string("Created at")} </th>
                <th />
              </tr>
            </thead>
            <tbody>
              {switch occupationsData {
              | Success(occupations) =>
                occupations
                ->Array.map(viewOccupation(~api, ~memberId=id, ~setOccupationsData, ...))
                ->React.array
              | _ => React.null
              }}
            </tbody>
          </table>
          <SessionContext.RequireRole anyOf=[Session.ManageMembers]>
            <div className={styles["occupationsFooter"]}>
              <Button variant=Button.Cta onClick=openAddOccupationModal>
                {React.string("+ Add Occupation")}
              </Button>
            </div>
          </SessionContext.RequireRole>
        </div>
      </Tabbed.Content>
    } else {
      React.null
    }}
    {if canSeePayments {
      <>
        <Tabbed.Content tab=Payments handlers=tabHandlers>
          {switch detail {
          | Success(d) =>
            <>
              <SessionContext.RequireRole anyOf=[Session.ManageMembers]>
                <SessionContext.RequireBankRole anyOf=[Session.PaymentHistory]>
                  <MissingDuesEmailButton api paymentsData detail=d />
                </SessionContext.RequireBankRole>
              </SessionContext.RequireRole>
              <PaymentHistory
                paymentsData joinDate={PaymentHistory.joinDateOf(d)} leftAt=d.leftAt
              />
            </>
          | _ => <Loading />
          }}
        </Tabbed.Content>
        <Tabbed.Content tab=QrCodes handlers=tabHandlers>
          {switch detail {
          | Success(d) => <PaymentQr bankApi memberNumber=d.memberNumber />
          | _ => <Loading />
          }}
        </Tabbed.Content>
      </>
    } else {
      React.null
    }}
    {if isStaff {
      <>
        <Tabbed.Content tab=Metadata handlers=tabHandlers>
          <div className={styles["metadata"]}>
            <RowBasedTable rows=timeRows data=detail title=Some("Updates") />
          </div>
        </Tabbed.Content>
        <Tabbed.Content tab=Files handlers=tabHandlers>
          <FilesTab api id />
        </Tabbed.Content>
        <Tabbed.Content tab=History handlers=tabHandlers>
          {switch detail {
          | Success(d) => <HistoryTab key={Int.toString(historyVersion)} api detail=d />
          | _ => <Loading />
          }}
        </Tabbed.Content>
      </>
    } else {
      React.null
    }}

    /* Accept / remove / create-account all need staff roles server side; a
     workplace executive would only get a 403 out of them. The vCard download
     is for anyone who can open the page. */
    {switch (status, detail) {
    | (Success(s), Success(d)) =>
      let vcardButton = <VCard.Member detail=d />
      if canManageMembers {
        <Actions
          status=s
          modal
          api
          id
          setDetail
          hasSub={d.sub->Option.isSome}
          hasWorkplace={d.workplaceId->Option.isSome}
          vcardButton
        />
      } else {
        <Button.Panel> vcardButton </Button.Panel>
      }
    | _ => React.null
    }}
  </Page>
}
