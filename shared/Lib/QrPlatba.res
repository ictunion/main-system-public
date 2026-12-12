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
