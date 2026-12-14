@module external styles: {..} = "./PaymentQr/styles.module.scss"

open Data

// "2 months" / "2 měsíce": the count in the member's language, in the form
// Czech needs after "platba za".
let viewMonthCount = (count, ~isCs) => {
  let n = Int.toString(count)
  if isCs {
    n ++ (count == 1 ? " měsíc" : count >= 2 && count <= 4 ? " měsíce" : " měsíců")
  } else {
    n ++ (count == 1 ? " month" : " months")
  }
}

/* Amount and account come from the QR's SPD, so the text always matches the
 attached code; the months come from the payment history. */
let preferences = (
  ~missingMonths: int,
  ~spd: string,
): MemberWelcomeEmail.welcomeEmailPreferences => {
  // Loaded on use, so unit tests can import this module without the MJML loader
  csTemplate: %raw("require('../../raw/missing_dues_email_cs.mjml').default"),
  enTemplate: %raw("require('../../raw/missing_dues_email_en.mjml').default"),
  csSubject: "ICT odbory - Nezaplacené členské příspěvky",
  enSubject: "ICT Union - Missing union dues payments ",
  variables: detail => {
    let isCs = detail.language->Option.getOr("en") == "cs"
    Dict.fromArray([
      ("first_name", detail.firstName->Option.getOr("")),
      ("missing_months", missingMonths->viewMonthCount(~isCs)),
      (
        "missing_amount",
        QrPlatba.spdField(spd, "AM")->Option.getOr("?") ++
        " " ++
        QrPlatba.spdField(spd, "CC")->Option.getOr(""),
      ),
      ("bank_account", QrPlatba.spdField(spd, "ACC")->Option.mapOr("", QrPlatba.localAccount)),
      ("variable_symbol", Int.toString(detail.memberNumber)),
    ])
  },
}

@react.component
let make = (~api, ~bankApi: Api.t, ~bankEnabled, ~id, ~modal) => {
  let (detail: Api.webData<MemberData.detail>, _, _) =
    api->Hook.getData(~path="/members/" ++ Uuid.toString(id), ~decoder=MemberData.Decode.detail)

  // Bank requests wait for the member number.
  let enabled =
    bankEnabled &&
    switch detail {
    | Success(_) => true
    | _ => false
    }
  let memberNumber = detail->RemoteData.unwrap(~default=0, d => d.memberNumber)

  let (paymentsData, _, _) =
    bankApi->Hook.getData(
      ~enabled,
      ~path="/payments/" ++ Int.toString(memberNumber) ++ "/history",
      ~decoder=PaymentData.Decode.history,
    )
  let (qrData, _, _) =
    bankApi->Hook.getData(
      ~enabled,
      ~path=PaymentQr.qrPath(memberNumber),
      ~decoder=PaymentData.Decode.qr,
    )

  // None until drawn; Some(Error()) when drawing the code failed
  let (png, setPng) = React.useState(() => None)
  React.useEffect1(() => {
    switch qrData {
    | Success({spd}) =>
      QrPlatba.toPng(spd)
      ->Promise.thenResolve(url => setPng(_ => Some(Ok(url))))
      ->Promise.catch(_ => {
        setPng(_ => Some(Error()))
        Promise.resolve()
      })
      ->ignore
    | _ => ()
    }
    None
  }, [qrData])

  <Page requireAnyRole=[ManageMembers] mainResource=detail>
    <MemberWelcomeEmail.Header id detail />
    {if !bankEnabled {
      <Message.Error> {React.string("The bank integration is not configured.")} </Message.Error>
    } else {
      switch (detail, paymentsData, qrData, png) {
      // The bank API answers 204 (no body) when the member owes nothing.
      | (_, _, Failure(Empty), _) => <p> {React.string(PaymentQr.nothingToPay)} </p>
      | (_, Failure(err), _, _)
      | (_, _, Failure(err), _) =>
        <Message.Error> {React.string(err->Api.showError)} </Message.Error>
      | (_, _, _, Some(Error())) =>
        <Message.Error> {React.string("Could not draw the QR code.")} </Message.Error>
      | (Success(d), Success(_), Success({spd}), Some(Ok(qrPng))) =>
        let missingMonths =
          PaymentHistory.missingMonths(
            ~joinDate=PaymentHistory.joinDateOf(d),
            ~leftAt=d.leftAt,
            ~paymentsData,
          )->Array.length
        <>
          {if missingMonths == 0 {
            <Message.Warning>
              {React.string(
                "The payment history shows no missing month, but the bank still asks for " ++
                QrPlatba.spdField(spd, "AM")->Option.getOr("?") ++
                " " ++
                QrPlatba.spdField(spd, "CC")->Option.getOr(
                  "",
                ) ++ ". Check the Payments tab before sending.",
              )}
            </Message.Warning>
          } else {
            React.null
          }}
          <MemberWelcomeEmail.Editor
            api
            modal
            detail=d
            preferences={preferences(~missingMonths, ~spd)}
            canSend={missingMonths > 0}
            modalText="Send the missing dues email to the member"
            sendPath="/send_missing_dues_email"
            extra=[("qr_png", Json.Encode.string(qrPng))]
            collapsedVariablesExtra={<figure className={styles["code"]}>
              <figcaption> {React.string("Attached QR Platba: Missing dues")} </figcaption>
              <img src=qrPng alt="QR Platba: Missing dues" width="200" height="200" />
            </figure>}
          />
        </>
      | _ => <Icons.Loading variant=Icons.Dark />
      }
    }}
  </Page>
}
