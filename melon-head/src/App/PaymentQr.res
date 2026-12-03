@module external styles: {..} = "./PaymentQr/styles.module.scss"

@module("qrcode")
external toDataURL: (string, {"width": int, "margin": int}) => promise<string> = "toDataURL"

// PNG data URL of the code; the same image is shown and downloaded.
let toPng = spd => toDataURL(spd, {"width": 200, "margin": 2})

@val external alert: string => unit = "alert"

// Only the one-off missing-dues code: the standing-order variant (FRQ) isn't
// supported by most Czech banking apps.
let qrPath = memberNumber => "/payments/" ++ Int.toString(memberNumber) ++ "/qr?type=missing-dues"

// Local date of the click, e.g. qr-42-missing-dues-2026-12-03.png.
let filename = (~memberNumber, ~now=Date.make()) => {
  let pad = n => n->Int.toString->String.padStart(2, "0")
  let date =
    Int.toString(now->Date.getFullYear) ++
    "-" ++
    pad(now->Date.getMonth + 1) ++
    "-" ++
    pad(now->Date.getDate)
  "qr-" ++ Int.toString(memberNumber) ++ "-missing-dues-" ++ date ++ ".png"
}

// Value of one SPD key, e.g. spdField(spd, "AM") == Some("1200.00").
let spdField = (spd, key) =>
  spd
  ->String.split("*")
  ->Array.find(part => part->String.startsWith(key ++ ":"))
  ->Option.map(part => part->String.slice(~start=String.length(key) + 1))

let nothingToPay = "No missing dues to pay."

/* The member's missing-dues "QR Platba" code. The bank API builds the SPD
 payment string; it is only drawn here. */
@react.component
let make = (~bankApi: Api.t, ~memberNumber: int) => {
  let (data, _, _) =
    bankApi->Hook.getData(~path=qrPath(memberNumber), ~decoder=PaymentData.Decode.qr)
  let (png, setPng) = React.useState(() => None)

  React.useEffect1(() => {
    switch data {
    | Success({spd}) => toPng(spd)->Promise.thenResolve(url => setPng(_ => Some(url)))->ignore
    | _ => ()
    }
    None
  }, [data])

  switch data {
  // The bank API answers 204 (no body) when the member owes nothing.
  | Failure(Empty) => <p> {React.string(nothingToPay)} </p>
  | Failure(err) => <Message.Error> {React.string(err->Api.showError)} </Message.Error>
  | Idle
  | Loading =>
    <Icons.Loading variant=Icons.Dark />
  | Success({spd}) =>
    <figure className={styles["code"]}>
      <figcaption> {React.string("QR Platba: Missing dues")} </figcaption>
      // Shown for a visual check of what the code pre-fills.
      <span>
        {React.string(
          "Amount: " ++
          spdField(spd, "AM")->Option.getOr("?") ++
          " " ++
          spdField(spd, "CC")->Option.getOr(""),
        )}
      </span>
      {switch png {
      | Some(url) =>
        <>
          <img src=url alt={"QR Platba: Missing dues"} width="200" height="200" />
          <Button onClick={_ => Download.url(~filename=filename(~memberNumber), ~url)}>
            {React.string("Download PNG")}
          </Button>
        </>
      | None => <Icons.Loading variant=Icons.Dark />
      }}
    </figure>
  }
}

/* Small QR icon button that fetches the member's missing-dues code and saves
 it as a PNG, without drawing it on the page first. */
module DownloadButton = {
  @react.component
  let make = (~bankApi: Api.t, ~memberNumber: int) => {
    let onClick = _ =>
      bankApi
      ->Api.getJson(~path=qrPath(memberNumber), ~decoder=PaymentData.Decode.qr)
      ->Future.get(res =>
        switch res {
        | Ok({spd}) =>
          toPng(spd)
          ->Promise.thenResolve(url => Download.url(~filename=filename(~memberNumber), ~url))
          ->ignore
        | Error(Empty) => alert(nothingToPay)
        | Error(err) => alert(err->Api.showError)
        }
      )

    <button
      className={styles["iconButton"]}
      title="Download missing dues QR code"
      ariaLabel="Download missing dues QR code"
      onClick
    >
      <svg width="14" height="14" viewBox="0 0 16 16" fill="currentColor" ariaHidden=true>
        <path
          d="M1 1h6v6H1zm1.5 1.5v3h3v-3zM9 1h6v6H9zm1.5 1.5v3h3v-3zM1 9h6v6H1zm1.5 1.5v3h3v-3zM9 9h2v2H9zm2 2h2v2h-2zm2-2h2v2h-2zm0 4h2v2h-2zm-4 0h2v2H9z"
        />
      </svg>
    </button>
  }
}
