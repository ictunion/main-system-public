@module external styles: {..} = "./DataTable/styles.module.scss"

type direction = Asc | Desc

/* `id` is the column's stable name in saved state (URL sort, stored column
 visibility), so renaming a header doesn't break links or settings.
 `compare` (negative/zero/positive, as for Array.toSorted) makes the header
 cycle ascending, descending, unsorted. `hidden` is the column's default
 visibility in the column picker (see `configurable`). */
type column<'t> = {
  id: string,
  name: string,
  minMax: (string, string),
  view: 't => React.element,
  compare?: ('t, 't) => float,
  hidden?: bool,
}

module HeadCell = {
  @react.component
  let make = (~column: column<'t>, ~sorted: option<direction>, ~onSort: unit => unit) => {
    let sortButton = (~active, ~label, ~onClick) =>
      <button
        className={styles["sortBtn"] ++ (active ? " " ++ styles["sortBtnActive"] : "")}
        ariaPressed={active ? #"true" : #"false"}
        onClick
      >
        {React.string(label)}
      </button>

    <div className={styles["headCell"]}>
      {switch column.compare {
      | Some(_) =>
        let arrow = switch sorted {
        | Some(Asc) => " ▲"
        | Some(Desc) => " ▼"
        | None => ""
        }
        sortButton(~active=sorted->Option.isSome, ~label=column.name ++ arrow, ~onClick=_ =>
          onSort()
        )
      | None => React.string(column.name)
      }}
    </div>
  }
}

// Column visibility the user chose (column id -> shown), kept in localStorage.
module StoredColumns = {
  @scope("localStorage") @val @return(nullable)
  external getItem: string => option<string> = "getItem"
  @scope("localStorage") @val external setItem: (string, string) => unit = "setItem"

  let storageId = key => "columns:" ++ key

  // Anything unreadable (no storage, bad JSON, wrong shape) counts as no choice made.
  let load = (key: string): dict<bool> =>
    try {
      switch getItem(storageId(key))->Option.map(s => JSON.parseOrThrow(s)) {
      | Some(Object(d)) =>
        d
        ->Dict.toArray
        ->Array.filterMap(((id, v)) =>
          switch v {
          | Boolean(b) => Some((id, b))
          | _ => None
          }
        )
        ->Dict.fromArray
      | _ => Dict.make()
      }
    } catch {
    | _ => Dict.make()
    }

  /* Tables sharing a key (e.g. the Elected Offices groups) listen for this,
   so a change made through one picker shows in all of them at once. */
  let changedEvent = "datatable-columns-changed"
  @new external makeEvent: string => Dom.event = "Event"
  @scope("window") @val external dispatchEvent: Dom.event => bool = "dispatchEvent"
  @scope("window") @val
  external addEventListener: (string, Dom.event => unit) => unit = "addEventListener"
  @scope("window") @val
  external removeEventListener: (string, Dom.event => unit) => unit = "removeEventListener"

  let save = (key: string, shown: dict<bool>) =>
    try {
      setItem(
        storageId(key),
        shown->Dict.mapValues(JSON.Encode.bool)->JSON.Encode.object->JSON.stringify,
      )
      let _ = dispatchEvent(makeEvent(changedEvent))
    } catch {
    | _ => ()
    }
}

let shownIn = (overrides, c: column<'t>) =>
  overrides->Dict.get(c.id)->Option.getOr(!(c.hidden->Option.getOr(false)))

/* Which columns are shown: `(isShown, toggle)`. With a `storageKey` the choice
   is stored and kept in step with every other table using the same key;
   without one it lasts while the table is mounted. Only columns the user
   toggled are recorded; others use their `hidden` default. */
let useShownColumns = (storageKey: option<string>) => {
  let (overrides, setOverrides) = React.useState(() =>
    storageKey->Option.mapOr(Dict.make(), StoredColumns.load)
  )
  React.useEffect1(() =>
    storageKey->Option.map(key => {
      let reload = _ => setOverrides(_ => StoredColumns.load(key))
      StoredColumns.addEventListener(StoredColumns.changedEvent, reload)
      () => StoredColumns.removeEventListener(StoredColumns.changedEvent, reload)
    })
  , [storageKey])

  let toggle = (c: column<'t>) => {
    let next = Dict.copy(overrides)
    next->Dict.set(c.id, !shownIn(overrides, c))
    // Set locally too, in case storage is unavailable and no event fires.
    setOverrides(_ => next)
    storageKey->Option.forEach(key => StoredColumns.save(key, next))
  }
  (c => shownIn(overrides, c), toggle)
}

// Missing values sort after present ones.
let byOption = (get: 't => option<'a>, compare: ('a, 'a) => float) =>
  (a: 't, b: 't) =>
    switch (get(a), get(b)) {
    | (Some(x), Some(y)) => compare(x, y)
    | (Some(_), None) => -1.0
    | (None, Some(_)) => 1.0
    | (None, None) => 0.0
    }

let byString = get => byOption(get, (x, y) => String.localeCompare(x, y))
let byDate = get => byOption(get, (x, y) => Date.getTime(x) -. Date.getTime(y))
let byInt = (get: 't => int) => (a: 't, b: 't) => Int.toFloat(get(a) - get(b))

/* Lists columns with a checkbox each. Unnamed columns (e.g. row actions)
 can't be told apart in a list, so they always stay shown. */
module ColumnPicker = {
  @react.component
  let make = (
    ~columns: array<column<'t>>,
    ~isShown: column<'t> => bool,
    ~onToggle: column<'t> => unit,
  ) =>
    <details className={styles["columnPicker"]}>
      <summary> {React.string("Columns")} </summary>
      <div className={styles["columnMenu"]}>
        {columns
        ->Array.filter(c => c.name != "")
        ->Array.map(c =>
          <Form.HorizontalLabel key={c.id}>
            <Form.Checkbox checked={isShown(c)} onChange={_ => onToggle(c)} />
            {React.string(c.name)}
          </Form.HorizontalLabel>
        )
        ->React.array}
      </div>
    </details>
}

/* The row of filters (after a "Filters:" title) and column picker. Rendered
 by DataTable itself, or by a page that drives several tables with it. */
module Toolbar = {
  @react.component
  let make = (~filters: option<React.element>=?, ~picker: option<React.element>=?) =>
    <div className={styles["toolbar"]}>
      {filters->Option.mapOr(React.null, filters =>
        <>
          <span className={styles["toolbarTitle"]}> {React.string("Filters:")} </span>
          filters
        </>
      )}
      {picker->Option.getOr(React.null)}
    </div>
}

/* Sort in the URL: `id` ascending, `-id` descending. */
let parseSort = (value: string): (string, direction) =>
  value->String.startsWith("-") ? (value->String.slice(~start=1), Desc) : (value, Asc)

let showSort = ((id, direction)) =>
  switch direction {
  | Asc => id
  | Desc => "-" ++ id
  }

// A sort on an unknown, hidden or unsortable column (e.g. from a shared link) is ignored.
let resolveSort = (visibleColumns: array<column<'t>>, requested: option<(string, direction)>) =>
  requested->Option.flatMap(((id, direction)) =>
    visibleColumns
    ->Array.find(c => c.id == id)
    ->Option.flatMap(c => c.compare)
    ->Option.map(compare => (id, compare, direction))
  )

module Td = {
  @react.component
  let make = (~column: column<'t>, ~row: 't) => {
    let element = column.view(row)
    <div className={styles["td"]}> element </div>
  }
}

module Tr = {
  @react.component
  let make = (~columns: array<column<'t>>, ~row: 't) => {
    <div className={styles["tr"]}>
      {React.array(
        Array.mapWithIndex(columns, (column, index) => <Td key={Int.toString(index)} column row />),
      )}
    </div>
  }
}

/* `rowKey` gives each row a stable identity. Without it rows are keyed by
   position, so after a re-sort a row's state (e.g. an already-fetched cell
   preview) stays put and ends up showing on a different record.

   `toolbar` is rendered in a row above the header (e.g. filters);
   `configurable` adds a picker there to show and hide columns.
   `storageKey` keeps the user's column choice in localStorage, shared by every
   table with the same key (one per record type).
   `sortParam` keeps the sort in that URL query param instead of local state;
   tables on one page given the same param sort together.
   `sortedRowsRef` receives the rows in their displayed order (e.g. for an
   export that should match the table). */
@react.component
let make = (
  ~data: Api.webData<array<'t>>,
  ~columns: array<column<'t>>,
  ~rowKey: option<'t => string>=?,
  ~toolbar: option<React.element>=?,
  ~configurable=false,
  ~storageKey: option<string>=?,
  ~sortParam: option<string>=?,
  ~sortedRowsRef: option<React.ref<array<'t>>>=?,
  ~children=React.null,
) => {
  let (isShown, toggleShown) = useShownColumns(storageKey)
  let visibleColumns = columns->Array.filter(isShown)

  let url = RescriptReactRouter.useUrl()
  let (localSort, setLocalSort) = React.useState((): option<(string, direction)> => None)
  let requestedSort = switch sortParam {
  | Some(param) => UrlParams.get(url.search, param)->Option.map(parseSort)
  | None => localSort
  }
  let sortedBy = resolveSort(visibleColumns, requestedSort)
  let cycleSort = id => {
    let next = switch sortedBy {
    | Some((current, _, Asc)) if current == id => Some((id, Desc))
    | Some((current, _, Desc)) if current == id => None
    | _ => Some((id, Asc))
    }
    switch sortParam {
    | Some(param) => UrlParams.replace(param, next->Option.map(showSort))
    | None => setLocalSort(_ => next)
    }
  }
  let sortRows = rows =>
    switch sortedBy {
    | None => rows
    | Some((_, compare, Asc)) => rows->Array.toSorted(compare)
    | Some((_, compare, Desc)) => rows->Array.toSorted((a, b) => compare(b, a))
    }

  let sortedRows = switch data {
  | Success(rows) => sortRows(rows)
  | _ => []
  }
  sortedRowsRef->Option.forEach(ref => ref.current = sortedRows)

  let gridTemplate: string = Array.map(visibleColumns, r => {
    let (min, max) = r.minMax
    "minmax(" ++ min ++ "," ++ max ++ ") "
  })->Array.join("")

  let style = ReactDOM.Style.unsafeAddProp({}, "--grid-template-columns", gridTemplate)

  <div className={styles["root"]} style>
    {if configurable || toolbar->Option.isSome {
      <Toolbar
        filters=?toolbar
        picker=?{configurable ? Some(<ColumnPicker columns isShown onToggle=toggleShown />) : None}
      />
    } else {
      React.null
    }}
    <div className={styles["scrollContainer"]}>
      <div className={styles["thead"]}>
        {visibleColumns
        ->Array.map(column =>
          <HeadCell
            key={column.id}
            column
            sorted={switch sortedBy {
            | Some((id, _, direction)) if id == column.id => Some(direction)
            | _ => None
            }}
            onSort={() => cycleSort(column.id)}
          />
        )
        ->React.array}
      </div>
      {switch data {
      | Success(rows) =>
        if Array.length(rows) == 0 {
          <div className={styles["emptyContainer"]}> children </div>
        } else {
          React.array(
            sortedRows->Array.mapWithIndex((row, index) => {
              let key = rowKey->Option.mapOr(Int.toString(index), f => f(row))
              <Tr key columns=visibleColumns row />
            }),
          )
        }
      | Failure(err) => <div className={styles["error"]}> {React.string(err->Api.showError)} </div>
      | Loading =>
        <div className={styles["loadingContainer"]}>
          <Icons.Loading variant=Icons.Dark />
        </div>
      | _ => React.null
      }}
    </div>
  </div>
}
