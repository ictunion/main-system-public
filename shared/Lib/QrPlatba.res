// Drawing a "QR Platba" (SPD) payment string; bank-system builds the string itself.

@module("qrcode")
external toDataURL: (string, {"width": int, "margin": int}) => promise<string> = "toDataURL"

// PNG data URL of the code; the same image is shown and downloaded.
let toPng = spd => toDataURL(spd, {"width": 200, "margin": 2})

// Value of one SPD key, e.g. spdField(spd, "AM") == Some("1200.00").
let spdField = (spd, key) =>
  spd
  ->String.split("*")
  ->Array.find(part => part->String.startsWith(key ++ ":"))
  ->Option.map(part => part->String.slice(~start=String.length(key) + 1))

/* Czech IBAN (CZkk BBBB PPPPPP AAAAAAAAAA) in the local `prefix-account/bank`
   form, e.g. "CZ6508000000192000145399" -> "19-2000145399/0800". An optional
   "+BIC" suffix, as in the SPD `ACC` field, is dropped; any other value is
   returned as is. */
let localAccount = acc => {
  let iban = acc->String.split("+")->Array.get(0)->Option.getOr(acc)
  if iban->String.startsWith("CZ") && iban->String.length == 24 {
    let noLeadingZeros = s => s->String.replaceRegExp(/^0+/, "")
    let bank = iban->String.slice(~start=4, ~end=8)
    let prefix = iban->String.slice(~start=8, ~end=14)->noLeadingZeros
    let account = iban->String.slice(~start=14, ~end=24)->noLeadingZeros
    (prefix == "" ? "" : prefix ++ "-") ++ account ++ "/" ++ bank
  } else {
    iban
  }
}
