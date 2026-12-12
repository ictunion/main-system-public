@module external styles: {..} = "./Dashboard/styles.module.scss"

let card = content => <div className={styles["card"]}> content </div>

// Card text that opens a panel page: a real link (new tab, keyboard), routed in-app on click
let link = (~path, children) =>
  <a
    href=path
    className={styles["link"]}
    onClick={e => {
      ReactEvent.Mouse.preventDefault(e)
      RescriptReactRouter.push(path)
    }}
  >
    children
  </a>

// Card text that opens the email client
let mailLink = (~href, children) => <a href className={styles["link"]}> children </a>

let supportEmail = "support@ictunion.cz"

// Dues at a glance: "no missing dues", or the missing amount and the QR code to scan
module DuesCard = {
  @react.component
  let make = (~bankApi: Api.t) => {
    let texts = Texts.use()
    let (qr, png) = Dues.useMissingDuesQr(bankApi)

    switch qr {
    | Idle | Loading => <Icons.Loading variant=Icons.Dark />
    // bank-system's 204: nothing owed
    | Failure(Empty) =>
      card(
        <Message.Info>
          {link(
            ~path="/membership-dues",
            <p>
              {React.string(texts.dashboard.noMissingDuesBefore)}
              <br />
              <strong> {React.string(texts.dashboard.noMissingDues)} </strong>
            </p>,
          )}
        </Message.Info>,
      )
    // Unknown to bank-system until its daily sync: no card rather than a wrong "nothing owed"
    | Failure(err) if Dues.notSyncedYet(err) => React.null
    | Failure(err) => card(Dues.qrError(err, ~texts=texts.dues))
    | Success({spd}) =>
      card(
        <Message.Error>
          {link(
            ~path="/membership-dues",
            <p>
              {React.string(texts.dashboard.missingDuesOf)}
              <br />
              <strong> {React.string(Dues.amountOf(spd))} </strong>
            </p>,
          )}
          {Dues.qrImage(~size=170, ~alt=texts.dues.payMissingQr, png)}
        </Message.Error>,
      )
    }
  }
}

// Number of subscribed newsletters; no card while loading or when the list fails to load
module NewslettersCard = {
  @react.component
  let make = (~newsletterApi: Api.t) => {
    let texts = Texts.use()
    let (lists: Api.webData<array<Newsletters.list>>, setLists) = React.useState(RemoteData.init)

    React.useEffect0(() => {
      let req = newsletterApi->Api.getJson(~path="/me/lists", ~decoder=Newsletters.decode)
      req->Future.get(res => setLists(_ => RemoteData.fromResult(res)))
      Some(() => Future.cancel(req))
    })

    switch lists {
    | Success(lists) =>
      let count = lists->Array.filter(list => list.status == Some("subscribed"))->Array.length
      card(
        <Message.Info>
          {link(
            ~path="/newsletters",
            <p> {React.string(texts.dashboard.subscribedNewsletters(count))} </p>,
          )}
        </Message.Info>,
      )
    | _ => React.null
    }
  }
}

// Asks whether the latest job (Orca sorts newest start first) still goes on; only when it has no end
module JobCard = {
  @react.component
  let make = (~api: Api.t) => {
    let texts = Texts.use()
    let (jobs: Api.webData<array<JobHistory.occupation>>, setJobs) = React.useState(RemoteData.init)

    React.useEffect0(() => {
      let req =
        api->Api.getJson(
          ~path=JobHistory.path,
          ~decoder=Json.Decode.array(JobHistory.decodeOccupation),
        )
      req->Future.get(res => setJobs(_ => RemoteData.fromResult(res)))
      Some(() => Future.cancel(req))
    })

    switch jobs {
    | Success(jobs) =>
      switch jobs[0] {
      | Some({end: None, companyName}) =>
        card(
          <Message.Info>
            {link(
              ~path="/job-history",
              <p>
                {React.string(
                  texts.dashboard.latestJobOngoing(
                    companyName->Option.getOr(texts.jobHistory.unknownCompany),
                  ),
                )}
              </p>,
            )}
          </Message.Info>,
        )
      | _ => React.null
      }
    | _ => React.null
    }
  }
}

@react.component
let make = (~api: Api.t, ~bankApi: option<Api.t>, ~newsletterApi: option<Api.t>) => {
  let texts = Texts.use()
  // Greeted by the name in Orca: the login token keeps an old name until it renews
  let (member: Api.webData<SelfMember.t>, setMember) = React.useState(RemoteData.init)

  React.useEffect0(() => {
    setMember(RemoteData.setLoading)
    let req = api->Api.getJson(~path=SelfMember.path, ~decoder=SelfMember.decode)
    req->Future.get(res => setMember(_ => RemoteData.fromResult(res)))
    Some(() => Future.cancel(req))
  })
  let firstName = member->RemoteData.toOption->Option.flatMap(({detail}) => detail.firstName)

  <PageFrame>
    <PageFrame.Title> {React.string(texts.dashboard.hello(firstName))} </PageFrame.Title>
    <div className={styles["cards"]}>
      {bankApi->Option.mapOr(React.null, bankApi => <DuesCard bankApi />)}
      {card(
        <Message.Info>
          {link(~path="/personal-info", <p> {React.string(texts.dashboard.checkPersonalInfo)} </p>)}
        </Message.Info>,
      )}
      {newsletterApi->Option.mapOr(React.null, newsletterApi => <NewslettersCard newsletterApi />)}
      <JobCard api />
      {card(
        <Message.Info>
          <a
            href="https://wiki.ictunion.cz"
            target="_blank"
            rel="noopener noreferrer"
            className={styles["link"]}
          >
            <p> {React.string(texts.dashboard.readWiki)} </p>
          </a>
        </Message.Info>,
      )}
      {card(
        <Message.Info>
          {mailLink(
            ~href="mailto:" ++ supportEmail,
            <p>
              {React.string(texts.dashboard.needHelp)}
              <strong> {React.string(supportEmail)} </strong>
            </p>,
          )}
        </Message.Info>,
      )}
    </div>
  </PageFrame>
}
