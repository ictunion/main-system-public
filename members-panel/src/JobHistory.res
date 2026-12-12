@module external styles: {..} = "./JobHistory/styles.module.scss"

// Orca's `SelfOccupation`
type occupation = {
  id: string,
  companyName: option<string>,
  position: option<string>,
  // `application`: company name fixed, can't be deleted; `member-panel`: added by the member
  source: string,
  // "2026" or "2026-05"
  start: string,
  end: option<string>,
}

let decodeOccupation = Json.Decode.object(field => {
  id: field.required("id", Json.Decode.string),
  companyName: field.required("company_name", Json.Decode.option(Json.Decode.string)),
  position: field.required("position", Json.Decode.option(Json.Decode.string)),
  source: field.required("source", Json.Decode.string),
  start: field.required("start", Json.Decode.string),
  end: field.required("end", Json.Decode.option(Json.Decode.string)),
})

let path = SelfMember.path ++ "/occupations"

let isFromApplication = (o: occupation) => o.source == "application"

// A date as the form edits it: month "" is the whole year, year "" (end only) an ongoing job
type period = {year: string, month: string}

let noPeriod = {year: "", month: ""}

let toPeriod = (date: string) =>
  switch date->String.split("-") {
  | [year, month] => {year, month}
  | _ => {year: date, month: ""}
  }

let toApi = ({year, month}) => month == "" ? year : year ++ "-" ++ month

let isYear = year => /^\d{4}$/->RegExp.test(year)

// Year and month as one number; a whole year counts from its first or to its last month
let monthNumber = ({year, month}, ~wholeYearMonth) =>
  Int.fromString(year)->Option.getOr(0) * 100 + Int.fromString(month)->Option.getOr(wholeYearMonth)

type draft = {companyName: string, position: string, start: period, end: period}

let draftOf = (o: occupation) => {
  companyName: o.companyName->Option.getOr(""),
  position: o.position->Option.getOr(""),
  start: toPeriod(o.start),
  end: o.end->Option.mapOr(noPeriod, toPeriod),
}

// Same checks as Orca, so the member gets a readable message instead of a 422
let validate = (draft, ~nameFixed, ~texts: Texts.jobHistory) =>
  if !nameFixed && draft.companyName->String.trim == "" {
    Some(texts.missingCompany)
  } else if !isYear(draft.start.year) {
    Some(texts.invalidStart)
  } else if draft.end != noPeriod && !isYear(draft.end.year) {
    Some(texts.invalidEnd)
  } else if (
    draft.end != noPeriod &&
      monthNumber(draft.end, ~wholeYearMonth=12) < monthNumber(draft.start, ~wholeYearMonth=1)
  ) {
    Some(texts.endsBeforeStart)
  } else {
    None
  }

// The application's company name is left out: Orca refuses to change it
let encode = (draft, ~nameFixed) =>
  Json.Encode.object(
    Array.concat(
      nameFixed ? [] : [("company_name", Json.Encode.string(draft.companyName->String.trim))],
      [
        (
          "position",
          switch draft.position->String.trim {
          | "" => Json.Encode.null
          | position => Json.Encode.string(position)
          },
        ),
        ("start", Json.Encode.string(toApi(draft.start))),
        ("end", draft.end == noPeriod ? Json.Encode.null : Json.Encode.string(toApi(draft.end))),
      ],
    ),
  )

// Month select (or the whole year) followed by the year
// Month select (or the whole year) followed by the year
module PeriodInput = {
  @react.component
  let make = (~label, ~value: period, ~onChange: period => unit) => {
    let texts = Texts.use().jobHistory
    let monthNames = PaymentHistory.monthNamesIn(I18n.locale(I18n.useLang()))
    <span className={styles["period"]} role="group" ariaLabel=label>
      <select
        value=value.month
        ariaLabel={label ++ ": " ++ texts.month}
        onChange={e => onChange({...value, month: ReactEvent.Form.currentTarget(e)["value"]})}
      >
        <option value=""> {React.string(texts.wholeYear)} </option>
        {monthNames
        ->Array.mapWithIndex((name, i) => {
          let month = (i + 1)->Int.toString->String.padStart(2, "0")
          <option key=month value=month> {React.string(name)} </option>
        })
        ->React.array}
      </select>
      <input
        inputMode="numeric"
        maxLength=4
        size=4
        placeholder=texts.year
        ariaLabel={label ++ ": " ++ texts.year}
        value=value.year
        onInput={e => onChange({...value, year: ReactEvent.Form.currentTarget(e)["value"]})}
      />
    </span>
  }
}

// A job row turned into inputs: the same two lines, Save and Cancel beside them
module Editor = {
  @react.component
  let make = (
    ~initial: draft,
    ~nameFixed: bool,
    ~onSave: JSON.t => Future.t<result<unit, Api.error>>,
    ~onCancel: unit => unit,
  ) => {
    let texts = Texts.use().jobHistory
    let formTexts = SharedTexts.use().editForm
    let (draft, setDraft) = React.useState(() => initial)
    let (error, setError) = React.useState(() => None)
    let (saving, setSaving) = React.useState(() => false)

    let submit = e => {
      ReactEvent.Form.preventDefault(e)
      switch validate(draft, ~nameFixed, ~texts) {
      | Some(msg) => setError(_ => Some(msg))
      | None =>
        setSaving(_ => true)
        setError(_ => None)
        onSave(encode(draft, ~nameFixed))->Future.get(res =>
          switch res {
          | Ok() => ()
          | Error(err) =>
            setSaving(_ => false)
            setError(_ => Some(texts.saveFailed ++ Api.showError(err)))
          }
        )
      }
    }

    // Member data lives in Orca, not in the browser: no form history suggestions
    <form className={styles["row"]} onSubmit=submit autoComplete="off">
      <div className={styles["fields"]}>
        <div className={styles["line"]}>
          <input
            value=draft.companyName
            disabled=nameFixed
            placeholder=texts.company
            ariaLabel=texts.company
            onInput={e => {
              let companyName = ReactEvent.Form.currentTarget(e)["value"]
              setDraft(d => {...d, companyName})
            }}
          />
          {React.string("–")}
          <input
            value=draft.position
            placeholder=texts.position
            ariaLabel=texts.position
            onInput={e => {
              let position = ReactEvent.Form.currentTarget(e)["value"]
              setDraft(d => {...d, position})
            }}
          />
        </div>
        <div className={styles["line"]}>
          <PeriodInput
            label=texts.start value=draft.start onChange={start => setDraft(d => {...d, start})}
          />
          {React.string("–")}
          <PeriodInput
            label=texts.end value=draft.end onChange={end => setDraft(d => {...d, end})}
          />
        </div>
        {nameFixed ? <small> {React.string(texts.nameFromApplication)} </small> : React.null}
        <small> {React.string(texts.endHint)} </small>
        {error->Option.mapOr(React.null, msg =>
          <Message.Error> {React.string(msg)} </Message.Error>
        )}
      </div>
      <Button.Panel>
        <Button onClick={_ => onCancel()} disabled=saving>
          {React.string(formTexts.cancel)}
        </Button>
        <Button type_="submit" variant=Button.Cta disabled=saving>
          {React.string(formTexts.save)}
        </Button>
      </Button.Panel>
    </form>
  }
}

// Where the Add job button was clicked; the new job's editor opens there
type place =
  | Top
  | Bottom

type editing =
  | NotEditing
  | Adding(place)
  | Editing(string)

// The member's jobs, newest start first, each editable in place (Job History page)
@react.component
let make = (~api: Api.t) => {
  let allTexts = Texts.use()
  let texts = allTexts.jobHistory
  let (jobs: Api.webData<array<occupation>>, setJobs) = React.useState(RemoteData.init)
  let (editing, setEditing) = React.useState(() => NotEditing)
  let (deleteError, setDeleteError) = React.useState(() => None)

  // Re-read after every change: Orca sorts
  let load = () => {
    let req = api->Api.getJson(~path, ~decoder=Json.Decode.array(decodeOccupation))
    req->Future.get(res => setJobs(_ => RemoteData.fromResult(res)))
    req
  }

  React.useEffect0(() => {
    setJobs(RemoteData.setLoading)
    let req = load()
    Some(() => Future.cancel(req))
  })

  let saved = req =>
    req->Future.mapOk(_ => {
      setEditing(_ => NotEditing)
      load()->ignore
    })

  let create = body => api->Api.postJson(~path, ~decoder=decodeOccupation, ~body)->saved
  let update = (id, body) =>
    api->Api.patchJson(~path=path ++ "/" ++ id, ~decoder=decodeOccupation, ~body)->saved

  let delete = (job: occupation) => {
    setDeleteError(_ => None)
    api
    ->Api.deleteJson(~path=path ++ "/" ++ job.id, ~decoder=Json.Decode.id, ~body=None)
    ->Future.get(res =>
      switch res {
      | Ok(_) | Error(Empty) => load()->ignore
      | Error(err) => setDeleteError(_ => Some(texts.deleteFailed ++ Api.showError(err)))
      }
    )
  }

  let cancel = () => setEditing(_ => NotEditing)

  <div className={styles["root"]}>
    <p className={styles["intro"]}> {React.string(texts.intro)} </p>
    {deleteError->Option.mapOr(React.null, msg =>
      <Message.Error> {React.string(msg)} </Message.Error>
    )}
    {switch jobs {
    | Failure(Api.ApiError({code: 404})) =>
      <Message.Error> {React.string(allTexts.notLinked)} </Message.Error>
    | Failure(err) => <Message.Error> {React.string(Api.showError(err))} </Message.Error>
    | Success(jobs) =>
      let addJob = place =>
        if editing == Adding(place) {
          <section className={styles["job"]}>
            <Editor
              initial={companyName: "", position: "", start: noPeriod, end: noPeriod}
              nameFixed=false
              onSave=create
              onCancel=cancel
            />
          </section>
        } else {
          <div className={styles["add"]}>
            <Button variant=Button.Cta onClick={_ => setEditing(_ => Adding(place))}>
              {React.string(texts.add)}
            </Button>
          </div>
        }
      // One block: no page gap between the buttons and the jobs
      <div>
        {addJob(Top)}
        {if jobs == [] {
          <p> {React.string(texts.noJobs)} </p>
        } else {
          <>
            <ul className={styles["jobs"]}>
              {jobs
              ->Array.map(job =>
                <li key=job.id className={styles["job"]}>
                  {if editing == Editing(job.id) {
                    <Editor
                      initial={draftOf(job)}
                      nameFixed={isFromApplication(job)}
                      onSave={body => update(job.id, body)}
                      onCancel=cancel
                    />
                  } else {
                    <div className={styles["row"]}>
                      <div>
                        <strong>
                          {job.companyName->Option.getOr(texts.unknownCompany)->React.string}
                        </strong>
                        {job.position->Option.mapOr(React.null, position =>
                          React.string(" – " ++ position)
                        )}
                        <p>
                          {React.string(
                            MemberData.viewOccupationDate(job.start) ++
                            " – " ++
                            job.end->Option.mapOr(texts.now, MemberData.viewOccupationDate),
                          )}
                        </p>
                      </div>
                      <Button.Panel>
                        <Button onClick={_ => setEditing(_ => Editing(job.id))}>
                          {React.string(texts.edit)}
                        </Button>
                        {isFromApplication(job)
                          ? React.null
                          : <Button variant=Button.Danger onClick={_ => delete(job)}>
                              {React.string(texts.delete)}
                            </Button>}
                      </Button.Panel>
                    </div>
                  }}
                </li>
              )
              ->React.array}
            </ul>
            // A second one at the end of a long list
            {addJob(Bottom)}
          </>
        }}
      </div>
    | Idle | Loading => <Icons.Loading variant=Icons.Dark />
    }}
  </div>
}
