// Language of the UI. Melon Head never provides one, so it stays English.
type lang =
  | En
  | Cs

// Member's `language` from Orca; anything but "cs" (none included) is English
let fromCode = (code: option<string>) =>
  switch code {
  | Some("cs") => Cs
  | _ => En
  }

let toCode = lang =>
  switch lang {
  | En => "en"
  | Cs => "cs"
  }

// For dates and month names (Intl). British English: day before month, like Czech
let locale = lang =>
  switch lang {
  | En => "en-GB"
  | Cs => "cs-CZ"
  }

let context = React.createContext(En)

module Provider = {
  let make = React.Context.provider(context)
}

let useLang = () => React.useContext(context)
