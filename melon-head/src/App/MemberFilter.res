@module external styles: {..} = "./MemberFilter/styles.module.scss"

// Lowercase and drop diacritics (decompose, strip combining marks), so `Král` matches `kral`.
let fold = s =>
  s->String.toLowerCase->String.normalizeByForm(#NFD)->String.replaceRegExp(/[\u0300-\u036f]/g, "")

/* Text filter over already-loaded members. A query of digits matches the
   member number exactly, ignoring leading zeros (`0000007` finds 7, not 17).
   Anything else is a case- and diacritics-insensitive substring of the first,
   last or full name. Takes the query first so it is cleaned once, not per member.
   `matchesPerson` is the same test for any record carrying those fields; one
   without a member number (an application) matches names only. */
let matchesPerson = query => {
  let q = query->String.trim->fold
  if RegExp.test(/^\d+$/, q) {
    let number = q->String.replaceRegExp(/^0+/, "")
    (~memberNumber, ~firstName as _, ~lastName as _) =>
      memberNumber->Option.mapOr(false, n => number == Int.toString(n))
  } else {
    (~memberNumber as _, ~firstName, ~lastName) =>
      [firstName, lastName]
      ->Array.filterMap(x => x)
      ->Array.joinUnsafe(" ")
      ->fold
      ->String.includes(q)
  }
}

let matches = query => {
  let matchesQuery = matchesPerson(query)
  (m: MemberData.summary) =>
    matchesQuery(~memberNumber=Some(m.memberNumber), ~firstName=m.firstName, ~lastName=m.lastName)
}

// The query lives in the URL (`?q=`), so a filtered view can be shared by link.
let useQuery = () => UrlParams.get(RescriptReactRouter.useUrl().search, "q")->Option.getOr("")
let setQuery = q => UrlParams.replace("q", q == "" ? None : Some(q))

@react.component
let make = (
  ~value,
  ~onChange: string => unit,
  ~placeholder="Member Number or Name",
  ~ariaLabel="Filter by member number or name",
) =>
  <input
    className={styles["input"]}
    type_="search"
    placeholder
    ariaLabel
    value
    onChange={e => onChange(ReactEvent.Form.currentTarget(e)["value"])}
  />

// Table empty state: `children` when not filtering, otherwise a no-match message.
module Empty = {
  @react.component
  let make = (~query, ~noMatch="No matching member found", ~children) =>
    if String.trim(query) == "" {
      children
    } else {
      <p> {React.string(noMatch)} </p>
    }
}
