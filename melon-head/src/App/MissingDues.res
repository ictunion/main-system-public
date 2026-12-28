@module external styles: {..} = "./MissingDues/styles.module.scss"

open Data

/* One member's payment history, fetched when first shown. The join date
   comes from the member detail, since the list summary doesn't carry
   onboarding_finished_at. */
module HistoryPreview = {
  @react.component
  let make = (~api: Api.t, ~bankApi: Api.t, ~member: MemberData.summary) => {
    let (detail, _, _) =
      api->Hook.getData(
        ~path="/members/" ++ Uuid.toString(member.id),
        ~decoder=MemberData.Decode.detail,
      )
    let (paymentsData, _, _) =
      bankApi->Hook.getData(
        ~path="/payments/" ++ Int.toString(member.memberNumber) ++ "/history",
        ~decoder=PaymentData.Decode.history,
      )

    switch detail {
    | Success(d) =>
      <PaymentHistory paymentsData joinDate={PaymentHistory.joinDateOf(d)} leftAt=d.leftAt />
    | Failure(err) => <Message.Error> {React.string(err->Api.showError)} </Message.Error>
    | Idle
    | Loading =>
      <div className={styles["loading"]}>
        <Icons.Loading variant=Icons.Dark />
      </div>
    }
  }
}

/* The Missed Months count, which opens the member's payment history: on
   hover for a quick look, or pinned open by a click until closed again (a
   second click, a click outside, Escape or the close button). The table
   scrolls inside its own container, which would clip a nested popover, so it
   is position: fixed and placed from the count's on-screen box instead. */
module MissedMonthsCell = {
  type rect = {left: float, top: float, bottom: float}

  @send external getBoundingClientRect: Dom.element => rect = "getBoundingClientRect"
  @send external contains: (Dom.element, Dom.element) => bool = "contains"
  @get external target: Dom.event => Dom.element = "target"
  @get external key: Dom.event => string = "key"
  @val external innerWidth: float = "innerWidth"
  @val external innerHeight: float = "innerHeight"
  @val @scope("window")
  external addWindowListener: (string, Dom.event => unit, bool) => unit = "addEventListener"
  @val @scope("window")
  external removeWindowListener: (string, Dom.event => unit, bool) => unit = "removeEventListener"

  // Hovering only opens after a short pause, so sweeping the mouse down the
  // column doesn't fire a history request for every row it crosses.
  let openDelay = 300
  let closeDelay = 150

  let margin = 16.0
  let maxWidth = 760.0
  // Below the count unless there's clearly more room above it.
  let minHeightBelow = 320.0

  let px = (n: float) => Float.toString(n) ++ "px"

  let place = (anchor: rect): ReactDOM.Style.t => {
    let width = Math.min(maxWidth, innerWidth -. 2.0 *. margin)
    let left = Math.max(margin, Math.min(anchor.left, innerWidth -. margin -. width))
    let spaceBelow = innerHeight -. anchor.bottom -. margin
    let spaceAbove = anchor.top -. margin

    if spaceBelow >= minHeightBelow || spaceBelow >= spaceAbove {
      {left: px(left), width: px(width), top: px(anchor.bottom), maxHeight: px(spaceBelow)}
    } else {
      {
        left: px(left),
        width: px(width),
        bottom: px(innerHeight -. anchor.top),
        maxHeight: px(spaceAbove),
      }
    }
  }

  let hidden: ReactDOM.Style.t = {display: "none"}

  @react.component
  let make = (~api: Api.t, ~bankApi: Api.t, ~member: MemberData.summary, ~missedMonths: int) => {
    let anchorRef = React.useRef(Nullable.null)
    let popoverRef = React.useRef(Nullable.null)
    let timer = React.useRef(None)
    let (hovered, setHovered) = React.useState(_ => false)
    let (pinned, setPinned) = React.useState(_ => false)
    /* None until first opened. After that the preview stays mounted (just
     hidden) so reopening doesn't fetch the history again. */
    let (placement, setPlacement) = React.useState(_ => None)
    let isOpen = hovered || pinned

    let cancelTimer = () => {
      timer.current->Option.forEach(clearTimeout)
      timer.current = None
    }

    let after = (ms, f) => {
      cancelTimer()
      timer.current = Some(setTimeout(f, ms))
    }

    React.useEffect0(() => Some(cancelTimer))

    let close = () => {
      cancelTimer()
      setPinned(_ => false)
      setHovered(_ => false)
    }

    // Layout effect, so a reopened popover never paints at its old position.
    React.useLayoutEffect1(() =>
      if isOpen {
        let updatePlacement = _ =>
          anchorRef.current
          ->Nullable.toOption
          ->Option.forEach(el => setPlacement(_ => Some(place(el->getBoundingClientRect))))

        let onKeyDown = e =>
          if e->key == "Escape" {
            close()
          }

        let isInside = (ref: React.ref<Nullable.t<Dom.element>>, e) =>
          ref.current
          ->Nullable.toOption
          ->Option.mapOr(false, el => el->contains(e->target))

        let onMouseDown = e =>
          if !isInside(anchorRef, e) && !isInside(popoverRef, e) {
            close()
          }

        updatePlacement()
        // Capture, to also follow the table's own scroll container.
        addWindowListener("scroll", updatePlacement, true)
        addWindowListener("resize", updatePlacement, false)
        addWindowListener("keydown", onKeyDown, false)
        addWindowListener("mousedown", onMouseDown, false)

        Some(
          () => {
            removeWindowListener("scroll", updatePlacement, true)
            removeWindowListener("resize", updatePlacement, false)
            removeWindowListener("keydown", onKeyDown, false)
            removeWindowListener("mousedown", onMouseDown, false)
          },
        )
      } else {
        None
      }
    , [isOpen])

    let onClick = _ =>
      if pinned {
        close()
      } else {
        cancelTimer()
        setPinned(_ => true)
      }

    <>
      <span
        className={styles["missedMonths"]}
        onMouseEnter={_ => after(openDelay, () => setHovered(_ => true))}
        onMouseLeave={_ => after(closeDelay, () => setHovered(_ => false))}
      >
        <button
          ref={ReactDOM.Ref.domRef(anchorRef)}
          className={styles["trigger"]}
          ariaLabel={Int.toString(missedMonths) ++ " missed months, show payment history"}
          ariaExpanded=isOpen
          onClick
        >
          {React.string(Int.toString(missedMonths))}
        </button>
        {switch placement {
        | None => React.null
        | Some(style) =>
          <div
            ref={ReactDOM.Ref.domRef(popoverRef)}
            className={styles["popover"]}
            style={isOpen ? style : hidden}
            role="dialog"
            ariaLabel="Payment history"
          >
            <header className={styles["popoverHeader"]}>
              <span>
                {React.string("Payment history of ")}
                {MemberSummaryTable.viewPaddedNumber(member.memberNumber, ())}
              </span>
              <button className={styles["closeBtn"]} title="Close" onClick={_ => close()}>
                <Icons.Close />
              </button>
            </header>
            <HistoryPreview api bankApi member />
          </div>
        }}
      </span>
      // Outside the hover span, so pointing at the icon doesn't open the history.
      <PaymentQr.DownloadButton bankApi memberNumber=member.memberNumber />
    </>
  }
}

/* Payment instructions to pass on to members, shown on both missing-dues
   pages. Native <details>, so it collapses without any state of its own.
   Hidden when union_bank_account is not configured. */
module PaymentInfo = {
  @react.component
  let make = (~bankAccount: option<string>) =>
    switch bankAccount {
    | None => React.null
    | Some(account) =>
      <Message.Info>
        <details className={styles["paymentInfo"]}>
          <summary> {React.string("How members should pay their dues")} </summary>
          <p>
            {React.string(
              "We recommend setting up a repeating order for the fees to be paid monthly, by 20th of each month:",
            )}
          </p>
          <ul>
            <li> {React.string("union account: " ++ account)} </li>
            <li> {React.string("variable symbol: member number")} </li>
            <li> {React.string("constant symbol: 4710")} </li>
          </ul>
          <p>
            {React.string("The amount to pay is described in this link: ")}
            <a href="https://ictunion.cz/en/faq/#09-union-fees" target="_blank" rel="noreferrer">
              {React.string("https://ictunion.cz/en/faq/#09-union-fees")}
            </a>
            {React.string(".")}
          </p>
          <p>
            {React.string("You can also contact Treasurer at ")}
            <a href="mailto:treasurer@ictunion.cz"> {React.string("treasurer@ictunion.cz")} </a>
            {React.string(" or ")}
            <a href="mailto:fees@ictunion.cz"> {React.string("fees@ictunion.cz")} </a>
            {React.string(".")}
          </p>
        </details>
      </Message.Info>
    }
}

/* Missed Months and Ever Paid columns, shared with MyWorkplaceMissingDues. */
let missedMonthsColumn = (
  ~api,
  ~bankApi,
  ~missedOf: MemberData.summary => int,
) => MemberSummaryTable.Custom({
  id: "missedMonths",
  name: "Missed Months",
  minMax: ("140px", "1fr"),
  view: r => <MissedMonthsCell api bankApi member=r missedMonths={missedOf(r)} />,
  compare: DataTable.byInt(missedOf),
})

let everPaidColumn = (~hasEverPaidOf: MemberData.summary => bool) => {
  let text = r => hasEverPaidOf(r) ? "Yes" : "No"
  MemberSummaryTable.Custom({
    id: "everPaid",
    name: "Ever Paid",
    minMax: ("120px", "1fr"),
    view: r => React.string(text(r)),
    compare: DataTable.byString((r: MemberData.summary) => Some(text(r))),
  })
}

module NeverPaidFilter = {
  @react.component
  let make = (~checked, ~onChange: unit => unit) =>
    <Form.CheckboxButton checked onChange={_ => onChange()} small=true>
      {React.string("Never paid only")}
    </Form.CheckboxButton>
}

module HideSingleMissingFilter = {
  @react.component
  let make = (~checked, ~onChange: unit => unit) =>
    <Form.CheckboxButton checked onChange={_ => onChange()} small=true>
      {React.string("Hide single missing")}
    </Form.CheckboxButton>
}

/* Dues notes on the missing-dues pages, shared with MyWorkplaceMissingDues:
   the Notes column, the drawer, and the Dues Notes section for members whose
   thread outlived their missing dues. */
module DuesNotes = {
  let column = (
    byId: Map.t<string, NoteData.summary>,
    onOpen: MemberData.summary => unit,
  ): MemberSummaryTable.column => Custom({
    id: "notes",
    name: "Notes",
    minMax: ("250px", "4fr"),
    view: r => <Notes.Cell summary={Notes.summaryOf(byId, r.id)} onOpen={() => onOpen(r)} />,
    compare: DataTable.byString((r: MemberData.summary) =>
      Notes.summaryOf(byId, r.id)->Option.map(s => s.latestBody)
    ),
  })

  /* Members with a dues thread who are not in the bank API's missing list for
     the selected period. Empty until the missing list has loaded, so nobody
     shows up here just because the bank data is still on its way. */
  let resolved = (
    ~byId: Map.t<string, NoteData.summary>,
    ~missing: Api.webData<'a>,
    ~isMissing: MemberData.summary => bool,
    members: Api.webData<array<MemberData.summary>>,
  ) =>
    switch (missing, members) {
    | (Success(_), Success(rows)) =>
      rows->Array.filter(m => Notes.summaryOf(byId, m.id)->Option.isSome && !isMissing(m))
    | _ => []
    }

  module Drawer = {
    @react.component
    let make = (
      ~api: Api.t,
      ~member: option<MemberData.summary>,
      ~onClose: unit => unit,
      ~onChange: unit => unit,
    ) =>
      switch member {
      | None => React.null
      | Some(m) => {
          let name = [m.firstName, m.lastName]->Array.filterMap(n => n)->Array.joinUnsafe(" ")
          <Notes.Drawer
            title={<>
              {React.string("Dues notes of ")}
              {MemberSummaryTable.viewPaddedNumber(m.memberNumber, ())}
              {React.string(" " ++ name)}
            </>}
            onClose
          >
            <Notes.Panel
              key={Uuid.toString(m.id)} api target=NoteData.MemberDues targetId=m.id onChange
            />
          </Notes.Drawer>
        }
      }
  }

  /* Content of the Dues Notes tab: `resolved` members with their own notes
     drawer. Reports how many there are through `onCount`, so the page can
     hide the tab when it would be empty; renders nothing while not `active`. */
  module Tab = {
    @react.component
    let make = (
      ~api: Api.t,
      ~members: Api.webData<array<MemberData.summary>>,
      ~missing: Api.webData<'a>,
      ~isMissing: MemberData.summary => bool,
      ~active: bool,
      ~onCount: int => unit,
    ) => {
      let (notesById, _, refreshNotes) = Notes.useSummary(api, NoteData.MemberDues)
      let (notesFor, setNotesFor) = React.useState(() => None)
      let notesColumn = column(notesById, m => setNotesFor(_ => Some(m)))
      let rows = members->resolved(~byId=notesById, ~missing, ~isMissing)

      let count = Array.length(rows)
      React.useEffect1(() => {
        onCount(count)
        None
      }, [count])

      if active {
        <>
          <p>
            {React.string(
              "Members with dues notes who are not missing any dues in the selected period. Read the outcome and clear the notes.",
            )}
          </p>
          <MemberSummaryTable
            data=RemoteData.Success(rows)
            columns=[Id, MemberNumber, FirstName, LastName, notesColumn, Email, Phone]
          />
          <Drawer
            api member=notesFor onClose={() => setNotesFor(_ => None)} onChange=refreshNotes
          />
        </>
      } else {
        React.null
      }
    }
  }
}

let missingPath = (~year, ~month) =>
  switch month {
  | Some(m) => "/payments/" ++ Int.toString(year) ++ "/" ++ Int.toString(m) ++ "/missing"
  | None => "/payments/" ++ Int.toString(year) ++ "/missing"
  }

/* Split out so a change of year or month remounts it (via `key` in the parent)
 and re-runs the bank API request -- Hook.getData only fetches on mount. */
module MissingList = {
  @react.component
  let make = (
    ~api: Api.t,
    ~bankApi: Api.t,
    ~year: int,
    ~month: option<int>,
    ~members: Api.webData<array<MemberData.summary>>,
    ~onlyNeverPaid: bool,
    ~hideSingleMissing: bool,
    ~toolbar: React.element,
    ~exportCsv: React.ref<option<unit => unit>>,
    ~setCanExport: bool => unit,
  ) => {
    let (missing, _, _) =
      bankApi->Hook.getData(~path=missingPath(~year, ~month), ~decoder=PaymentData.Decode.missing)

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

    let query = MemberFilter.useQuery()
    let matchesQuery = MemberFilter.matches(query)

    let (notesById, _, refreshNotes) = Notes.useSummary(api, NoteData.MemberDues)
    let (notesFor, setNotesFor) = React.useState(() => None)
    let notesColumn = DuesNotes.column(notesById, m => setNotesFor(_ => Some(m)))

    let displayedMembers = members->RemoteData.map(rows =>
      rows
      ->Array.filter(m =>
        missingByNumber->Map.has(m.memberNumber) &&
        (!onlyNeverPaid || !hasEverPaidOf(m)) &&
        (!hideSingleMissing || missedOf(m) != 1) &&
        matchesQuery(m)
      )
      // Most missed months first until a header is clicked.
      ->Array.toSorted((a, b) => Int.toFloat(missedOf(b) - missedOf(a)))
    )
    let sortedRows = React.useRef([])

    // Same rows, order and columns as the table below.
    let onExportCsv = (rows: array<MemberData.summary>) => {
      let header = [
        "ID",
        "Member Number",
        "First Name",
        "Last Name",
        "Missed Months",
        "Ever Paid",
        "Notes",
        "Last Company",
        "Email",
        "Phone",
      ]
      let csvRows =
        rows->Array.map(m => [
          Uuid.toString(m.id),
          Int.toString(m.memberNumber),
          m.firstName->Option.getOr(""),
          m.lastName->Option.getOr(""),
          Int.toString(missedOf(m)),
          hasEverPaidOf(m) ? "Yes" : "No",
          Notes.summaryOf(notesById, m.id)->Option.mapOr("", s => s.latestBody),
          MemberSummaryTable.lastCompanyOf(m)->Option.getOr(""),
          m.email->Option.mapOr("", Data.Email.toString),
          m.phoneNumber->Option.mapOr("", Data.PhoneNumber.toString),
        ])
      let period = Int.toString(year) ++ month->Option.mapOr("", m => "-" ++ Int.toString(m))
      Download.csv(
        ~filename="missing-dues-" ++ period ++ ".csv",
        ~content=Papa.unparse(Array.concat([header], csvRows)),
      )
    }

    /* The button lives in the page's filter row, above this component, so it
     reads the current export through a ref; only whether one exists is state. */
    exportCsv.current = switch (missing, displayedMembers) {
    | (Success(_), Success(rows)) if Array.length(rows) > 0 =>
      Some(() => onExportCsv(sortedRows.current))
    | _ => None
    }
    let canExport = exportCsv.current->Option.isSome
    React.useEffect1(() => {
      setCanExport(canExport)
      None
    }, [canExport])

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
          missedMonthsColumn(~api, ~bankApi, ~missedOf),
          everPaidColumn(~hasEverPaidOf),
          notesColumn,
          LastCompany,
          Email,
          Phone,
        ]
        toolbar
        sortParam="sort"
        sortedRowsRef=sortedRows
      >
        <MemberFilter.Empty query>
          <p> {React.string("No members are missing dues for the selected period.")} </p>
        </MemberFilter.Empty>
      </MemberSummaryTable>
      <DuesNotes.Drawer
        api member=notesFor onClose={() => setNotesFor(_ => None)} onChange=refreshNotes
      />
    </>
  }
}

/* Split out for the same reason as MissingList -- remount on year/month
 change so Hook.getData re-fetches. */
module CommentedList = {
  @react.component
  let make = (
    ~bankApi: Api.t,
    ~year: int,
    ~month: option<int>,
    ~members: Api.webData<array<MemberData.summary>>,
  ) => {
    let path = switch month {
    | Some(m) => "/payments/" ++ Int.toString(year) ++ "/" ++ Int.toString(m) ++ "/commented"
    | None => "/payments/" ++ Int.toString(year) ++ "/commented"
    }

    let (commented, _, _) = bankApi->Hook.getData(~path, ~decoder=PaymentData.Decode.commented)

    let commentByNumber = commented->RemoteData.unwrap(~default=Map.make(), rows =>
      rows
      ->Array.map((r: PaymentData.commentedTransaction) => (r.memberNumber, r.adminComment))
      ->Map.fromArray
    )

    let commentOf = (m: MemberData.summary) =>
      commentByNumber->Map.get(m.memberNumber)->Option.getOr("")

    // Loading until the comments request ends, so the empty message does not flash first.
    let displayedMembers = switch commented {
    | Success(_) | Failure(_) =>
      members->RemoteData.map(rows =>
        rows->Array.filter(m => commentByNumber->Map.has(m.memberNumber))
      )
    | _ => RemoteData.Loading
    }

    <>
      {switch commented {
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
          Custom({
            id: "adminComment",
            name: "Admin Comment",
            minMax: ("250px", "3fr"),
            view: r => React.string(commentOf(r)),
          }),
          LastCompany,
          Email,
          Phone,
        ]
      >
        <p> {React.string("No commented transactions for the selected period.")} </p>
      </MemberSummaryTable>
    </>
  }
}

/* Split out so a change of tab remounts it (via `key` in the parent) and
 re-fetches the member list for that status. */
/* Mounted on every tab (keyed by year/month, like MissingList) so the page
 knows whether to show the Dues Notes tab at all. Looks at all members, as a
 dues thread can belong to anyone.
 shortcut: re-fetches the missing list and members MissingList also loads;
 share them if the extra requests ever matter. */
module DuesNotesList = {
  @react.component
  let make = (~api, ~bankApi, ~year, ~month, ~active, ~onCount) => {
    let (missing, _, _) =
      bankApi->Hook.getData(~path=missingPath(~year, ~month), ~decoder=PaymentData.Decode.missing)
    let (members, _, _) =
      api->Hook.getData(~path="/members", ~decoder=Json.Decode.array(MemberData.Decode.summary))
    let missingNumbers =
      missing->RemoteData.unwrap(~default=Set.make(), rows =>
        rows->Array.map((r: PaymentData.missingPaymentMember) => r.memberNumber)->Set.fromArray
      )

    <DuesNotes.Tab
      api members missing isMissing={m => missingNumbers->Set.has(m.memberNumber)} active onCount
    />
  }
}

type tab =
  | Missing(option<MemberData.status>)
  | Commented
  | DuesNotesTab

module Body = {
  @react.component
  let make = (
    ~api: Api.t,
    ~bankApi: Api.t,
    ~tab: tab,
    ~year: int,
    ~month: option<int>,
    ~onlyNeverPaid: bool,
    ~hideSingleMissing: bool,
    ~toolbar: React.element,
    ~exportCsv: React.ref<option<unit => unit>>,
    ~setCanExport: bool => unit,
  ) => {
    // Commented transactions can belong to anyone, so that tab looks up all members.
    let membersPath = switch tab {
    | Missing(None) | Commented | DuesNotesTab => "/members"
    | Missing(Some(CurrentMember)) => "/members/current"
    | Missing(Some(PastMember)) => "/members/past"
    | Missing(Some(NewMember)) => "/members/new"
    }

    let (members, _, _) =
      api->Hook.getData(~path=membersPath, ~decoder=Json.Decode.array(MemberData.Decode.summary))

    let monthKey = month->Option.mapOr("all", x => Int.toString(x))

    switch tab {
    | DuesNotesTab => React.null // DuesNotesList, mounted by the page on every tab
    | Commented =>
      <CommentedList
        key={"commented-" ++ Int.toString(year) ++ "-" ++ monthKey} bankApi year month members
      />
    | Missing(_) =>
      <MissingList
        key={Int.toString(year) ++ "-" ++ monthKey}
        api
        bankApi
        year
        month
        members
        onlyNeverPaid
        hideSingleMissing
        toolbar
        exportCsv
        setCanExport
      />
    }
  }
}

let tabKey = (tab: tab) =>
  switch tab {
  | Missing(None) => "all"
  | Missing(Some(CurrentMember)) => "current"
  | Missing(Some(PastMember)) => "past"
  | Missing(Some(NewMember)) => "new"
  | Commented => "commented"
  | DuesNotesTab => "dues-notes"
  }

@react.component
let make = (~api: Api.t, ~bankApi: Api.t, ~bankEnabled: bool, ~bankAccount) => {
  let currentYear = Date.make()->Date.getFullYear

  let url = RescriptReactRouter.useUrl()
  let (year, month) = YearMonthFilter.fromSearch(~search=url.search, ~currentYear)

  let (onlyNeverPaid, setOnlyNeverPaid) = React.useState(_ => false)
  let (hideSingleMissing, setHideSingleMissing) = React.useState(_ => false)
  let query = MemberFilter.useQuery()
  let exportCsv = React.useRef(None)
  let (canExport, setCanExport) = React.useState(_ => false)

  let defaultTab = Missing(Some(MemberData.CurrentMember))
  let (activeTab, setActiveTab) = Tabbed.make(defaultTab)
  // Search and sort live in the URL; switching tabs drops them, as on the Members page.
  let tabHandlers = (
    activeTab,
    f => {
      UrlParams.replace("q", None)
      UrlParams.replace("sort", None)
      setActiveTab(f)
    },
  )

  // The Dues Notes tab shows only with something in it; leave it once it empties.
  let (duesNotesCount, setDuesNotesCount) = React.useState(_ => 0)
  React.useEffect2(() => {
    if activeTab == DuesNotesTab && duesNotesCount == 0 {
      setActiveTab(_ => defaultTab)
    }
    None
  }, (activeTab, duesNotesCount))
  let monthKey = month->Option.mapOr("all", x => Int.toString(x))

  <Page requireAnyRole=[ListMembers]>
    <Page.Title>
      {React.string("Missing Dues (data synced once per day every morning)")}
    </Page.Title>
    <RequireFeature enabled=bankEnabled>
      <SessionContext.RequireBankRole anyOf=[Session.PaymentHistory]>
        <PaymentInfo bankAccount />
        <YearMonthFilter year month currentYear />
        // Export applies only to the missing list (its filters sit in that table's toolbar).
        {activeTab == Commented || activeTab == DuesNotesTab
          ? React.null
          : <Button.Panel>
              <Button
                disabled={!canExport}
                onClick={_ => exportCsv.current->Option.forEach(export => export())}
              >
                {React.string("Export CSV")}
              </Button>
            </Button.Panel>}
        <Tabbed.Tabs>
          <Tabbed.Tab
            value=Missing(Some(MemberData.CurrentMember))
            handlers=tabHandlers
            color=Some("var(--color6)")
          >
            <span> {React.string("Current")} </span>
          </Tabbed.Tab>
          <Tabbed.Tab
            value=Missing(Some(MemberData.PastMember))
            handlers=tabHandlers
            color=Some("var(--color7)")
          >
            <span> {React.string("Past")} </span>
          </Tabbed.Tab>
          <Tabbed.Tab value=Commented handlers=tabHandlers color=Some("var(--color4)")>
            <span> {React.string("Commented")} </span>
          </Tabbed.Tab>
          {duesNotesCount > 0
            ? <Tabbed.Tab value=DuesNotesTab handlers=tabHandlers color=Some("var(--color5)")>
                <span> {React.string("Dues Notes")} </span>
              </Tabbed.Tab>
            : React.null}
          <Tabbed.TabSpacer />
          <Tabbed.Tab value=Missing(None) handlers=tabHandlers color=Some("var(--color1)")>
            <span> {React.string("All")} </span>
          </Tabbed.Tab>
        </Tabbed.Tabs>
        <Body
          key={tabKey(activeTab)}
          api
          bankApi
          tab=activeTab
          year
          month
          onlyNeverPaid
          hideSingleMissing
          toolbar={<>
            <MemberFilter value=query onChange=MemberFilter.setQuery />
            <NeverPaidFilter checked=onlyNeverPaid onChange={() => setOnlyNeverPaid(v => !v)} />
            <HideSingleMissingFilter
              checked=hideSingleMissing onChange={() => setHideSingleMissing(v => !v)}
            />
          </>}
          exportCsv
          setCanExport={can => setCanExport(_ => can)}
        />
        <DuesNotesList
          key={"dues-notes-" ++ Int.toString(year) ++ "-" ++ monthKey}
          api
          bankApi
          year
          month
          active={activeTab == DuesNotesTab}
          onCount={n => setDuesNotesCount(_ => n)}
        />
      </SessionContext.RequireBankRole>
    </RequireFeature>
  </Page>
}
