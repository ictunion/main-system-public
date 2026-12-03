@module external styles: {..} = "./MemberFilter/styles.module.scss"

// Lowercase and drop diacritics (decompose, strip combining marks), so `Král` matches `kral`.
let fold = s =>
  s->String.toLowerCase->String.normalizeByForm(#NFD)->String.replaceRegExp(/[\u0300-\u036f]/g, "")

/* Text filter over already-loaded members. A query of digits matches the
   member number exactly, ignoring leading zeros (`0000007` finds 7, not 17).
   Anything else is a case- and diacritics-insensitive substring of the first,
   last or full name. Takes the query first so it is cleaned once, not per member. */
let matches = query => {
  let q = query->String.trim->fold
  if RegExp.test(/^\d+$/, q) {
    let number = q->String.replaceRegExp(/^0+/, "")
    (m: MemberData.summary) => number == Int.toString(m.memberNumber)
  } else {
    (m: MemberData.summary) =>
      [m.firstName, m.lastName]
      ->Array.filterMap(x => x)
      ->Array.joinUnsafe(" ")
      ->fold
      ->String.includes(q)
  }
}

@react.component
let make = (~value, ~onChange: string => unit) =>
  <input
    className={styles["input"]}
    type_="search"
    placeholder="Member Number or Name"
    ariaLabel="Filter by member number or name"
    value
    onChange={e => onChange(ReactEvent.Form.currentTarget(e)["value"])}
  />

// Table empty state: `children` when not filtering, otherwise a no-match message.
module Empty = {
  @react.component
  let make = (~query, ~children) =>
    if String.trim(query) == "" {
      children
    } else {
      <p> {React.string("No matching member found")} </p>
    }
}
