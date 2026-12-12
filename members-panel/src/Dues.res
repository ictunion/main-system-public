@module external styles: {..} = "./Dues/styles.module.scss"

/* bank-system knows a member only after its daily sync from Orca, so a member
 paired today is refused until then. Matched on the text: bank-system answers
 every refusal with 403. */
let notSyncedYet = (err: Api.error) =>
  switch err {
  | ApiError({code: 403, description, reason}) =>
    String.includes(description, "no member found") || String.includes(reason, "no member found")
  | _ => false
  }

// What the dues pay for, with a link to the member-facing budget site when configured
module Intro = {
  @react.component
  let make = (~budgetUrl: option<string>) => {
    let texts = Texts.use().dues
    <p className={styles["intro"]}>
      <strong> {React.string(texts.introStrong)} </strong>
      {React.string(texts.introUse)}
      {switch budgetUrl {
      | Some(url) =>
        <>
          {React.string(texts.introBudget)}
          <a href=url target="_blank" rel="noreferrer"> {React.string(texts.budgetLink)} </a>
          {React.string(".")}
        </>
      | None => React.null
      }}
    </p>
  }
}

// How to pay, with the member's own variable symbol: same details as the welcome email and Melon Head's MissingDues.PaymentInfo
module PaymentInfo = {
  @react.component
  let make = (~account: string, ~memberNumber: int) => {
    let texts = Texts.use().dues
    <Message.Info>
      // Native <details>: collapsed by default, no state of its own
      <details className={styles["paymentInfo"]}>
        <summary> {React.string(texts.howToPay)} </summary>
        <p> {React.string(texts.payInstructions)} </p>
        <ul>
          <li>
            {React.string(texts.bankAccount)}
            <strong> {React.string(account)} </strong>
          </li>
          <li>
            {React.string(texts.variableSymbol)}
            <strong> {React.string(Int.toString(memberNumber))} </strong>
          </li>
          <li>
            {React.string(texts.constantSymbol)}
            <strong> {React.string("4710")} </strong>
          </li>
        </ul>
        <p>
          {React.string(texts.amountLink)}
          <a href=texts.feesFaqUrl target="_blank" rel="noreferrer">
            {React.string(texts.feesFaqUrl)}
          </a>
          {React.string(".")}
        </p>
        <p>
          {React.string(texts.questions)}
          <a href="mailto:treasurer@ictunion.cz"> {React.string("treasurer@ictunion.cz")} </a>
          {React.string(".")}
        </p>
      </details>
    </Message.Info>
  }
}

/* The member's missing-dues "QR Platba" code and its PNG. bank-system answers 204
 (no body, so `Failure(Empty)`) when nothing is owed. Used here and on the Dashboard. */
let useMissingDuesQr = (bankApi: Api.t) => {
  let (qr: Api.webData<PaymentData.qr>, setQr) = React.useState(RemoteData.init)
  let (png, setPng) = React.useState(() => None)

  React.useEffect0(() => {
    setQr(RemoteData.setLoading)
    let req =
      bankApi->Api.getJson(
        ~path="/payments/me/qr?type=missing-dues",
        ~decoder=PaymentData.Decode.qr,
      )
    req->Future.get(res => {
      setQr(_ => RemoteData.fromResult(res))
      switch res {
      | Ok({spd}) => QrPlatba.toPng(spd)->Promise.thenResolve(url => setPng(_ => Some(url)))->ignore
      | Error(_) => ()
      }
    })
    Some(() => Future.cancel(req))
  })

  (qr, png)
}

// Missing amount the code pre-fills, e.g. "1200.00 CZK"
let amountOf = spd =>
  QrPlatba.spdField(spd, "AM")->Option.getOr("?") ++
  " " ++
  QrPlatba.spdField(spd, "CC")->Option.getOr("")

let qrError = (err: Api.error, ~texts: Texts.dues) =>
  <Message.Error>
    {React.string(
      texts.qrError ++
      // bank-system puts the detail in `reason` ("Bad Request" alone says little)
      switch err {
      | ApiError({description, reason}) => description ++ " (" ++ reason ++ ")"
      | _ => Api.showError(err)
      },
    )}
  </Message.Error>

let qrImage = (~size=200, ~alt, png: option<string>) =>
  switch png {
  | Some(url) => <img src=url alt width={Int.toString(size)} height={Int.toString(size)} />
  | None => <Icons.Loading variant=Icons.Dark />
  }

/* Missing-dues QR code, collapsed by default and shown only when the member owes
 something. Other failures show an error, except "not synced yet", which the page
 already explains. */
module MissingDuesQr = {
  @react.component
  let make = (~bankApi: Api.t) => {
    let texts = Texts.use().dues
    let (qr, png) = useMissingDuesQr(bankApi)

    switch qr {
    | Failure(Empty) => React.null
    | Failure(err) if notSyncedYet(err) => React.null
    | Failure(err) => qrError(err, ~texts)
    | Idle | Loading => React.null
    | Success({spd}) =>
      <Message.Error>
        <details className={styles["paymentInfo"]}>
          <summary> {React.string(texts.payMissingQr)} </summary>
          <p>
            {React.string(texts.qrScan)}
            <strong> {React.string(amountOf(spd))} </strong>
            {React.string(".")}
          </p>
          {qrImage(~alt=texts.payMissingQr, png)}
        </details>
      </Message.Error>
    }
  }
}

// The member's own month-by-month dues (Membership Dues page)
@react.component
let make = (
  ~api: Api.t,
  ~bankApi: Api.t,
  ~unionBankAccount: option<string>,
  ~budgetUrl: option<string>,
) => {
  let texts = Texts.use()
  let (member: Api.webData<SelfMember.t>, setMember) = React.useState(RemoteData.init)
  let (payments: Api.webData<array<PaymentData.transaction>>, setPayments) = React.useState(
    RemoteData.init,
  )

  React.useEffect0(() => {
    setMember(RemoteData.setLoading)
    setPayments(RemoteData.setLoading)
    let memberReq = api->Api.getJson(~path=SelfMember.path, ~decoder=SelfMember.decode)
    let paymentsReq =
      bankApi->Api.getJson(~path="/payments/me/history", ~decoder=PaymentData.Decode.history)
    memberReq->Future.get(res => setMember(_ => RemoteData.fromResult(res)))
    paymentsReq->Future.get(res => setPayments(_ => RemoteData.fromResult(res)))
    Some(
      () => {
        Future.cancel(memberReq)
        Future.cancel(paymentsReq)
      },
    )
  })

  let grid = switch (member, payments) {
  | (Failure(Api.ApiError({code: 404})), _) =>
    <Message.Error> {React.string(texts.notLinked)} </Message.Error>
  | (Failure(err), _) => <Message.Error> {React.string(Api.showError(err))} </Message.Error>
  | (_, Failure(err)) if notSyncedYet(err) =>
    <Message.Info> {React.string(texts.dues.paymentsNotSynced)} </Message.Info>
  | (Success({detail}), _) =>
    // PaymentHistory shows any other payments error itself
    <PaymentHistory
      paymentsData=payments joinDate={PaymentHistory.joinDateOf(detail)} leftAt=detail.leftAt
    />
  | _ => <Icons.Loading variant=Icons.Dark />
  }

  <div className={styles["root"]}>
    <Intro budgetUrl />
    {switch (unionBankAccount, member) {
    | (Some(account), Success({detail})) => <PaymentInfo account memberNumber=detail.memberNumber />
    | _ => React.null
    }}
    <MissingDuesQr bankApi />
    grid
  </div>
}
