@module external styles: {..} = "./MemberEditForm/styles.module.scss"

/* Inline edit of a member's personal data inside the page's own read-only
   layout. Knows nothing about the API or the session: the page passes `layout`
   and `onSave`, so the members panel can reuse it for self-service. */

let emailPattern = /^[^\s@]+@[^\s@]+$/

/* Editable fields are found by cell id (DataGrid.cell.id), not by the label,
 which is translated: firstName, lastName, dateOfBirth, email, phoneNumber,
 language, address, city, postalCode. A page's layout sets these ids on its cells. */

/* First problem the server would refuse with a 422, so the user sees it in words:
 (cell id of the field, message) */
let validate = (edit: MemberData.edit, ~today: Date.t, ~texts: SharedTexts.editForm): option<(
  string,
  string,
)> =>
  if !(emailPattern->RegExp.test(edit.email->String.trim)) {
    Some(("email", texts.invalidEmail))
  } else if !(["cs", "en"]->Array.includes(edit.language)) {
    Some(("language", texts.pickLanguage))
  } else {
    switch edit.dateOfBirth {
    | Some(date) if date->Date.getTime > today->Date.getTime =>
      Some(("dateOfBirth", texts.futureDateOfBirth))
    | _ => None
    }
  }

/* Field a server refusal is about. Both conflicts PATCH /members/{id} answers
 (current member or Keycloak account has the email) are about the email. */
let serverErrorField = (err: Api.error): option<string> =>
  switch err {
  | ApiError({code: 409}) => Some("email")
  | _ => None
  }

/* The page's read-only layout with editable cells swapped for inputs: same rows,
 cells and widths, so nothing moves when switching to edit mode. */
let editLayout = (
  ~layout: DataGrid.t<MemberData.detail>,
  ~detail: MemberData.detail,
  ~editorFor: (~id: string, ~label: string) => option<MemberData.edit => React.element>,
): DataGrid.t<MemberData.edit> =>
  layout->Array.map((row): DataGrid.row<MemberData.edit> => {
    label: row.label,
    cells: row.cells->Array.map((cell): DataGrid.cell<MemberData.edit> => {
      id: ?cell.id,
      label: cell.label,
      minmax: cell.minmax,
      view: switch cell.id->Option.flatMap(id => editorFor(~id, ~label=cell.label)) {
      | Some(input) => input
      | None => _ => cell.view(detail)
      },
    }),
  })

/* The street address is edited in a plain-text box, not an <input>. Firefox
   offers to save an address only when the form has a street-address input, and
   it ignores autocomplete="off", so it would ask on every save. It looks only at
   form controls, so without that input it never asks. Keep this field out of
   <input>, and don't give it a <label> or name. */
module StreetTextBox = {
  @send external setAttribute: (Dom.element, string, string) => unit = "setAttribute"
  @set external setTextContent: (Dom.element, string) => unit = "textContent"

  @react.component
  let make = (~label: string, ~initial: string, ~onChange: string => unit) => {
    let ref = React.useRef(Nullable.null)

    // Filled once: React must not re-render the text it doesn't own, or the caret jumps
    React.useEffect0(() => {
      ref.current
      ->Nullable.toOption
      ->Option.forEach(el => {
        el->setAttribute("contenteditable", "plaintext-only")
        el->setTextContent(initial)
      })
      None
    })

    <div
      ref={ReactDOM.Ref.domRef(ref)}
      role="textbox"
      ariaLabel=label
      className={styles["textBox"]}
      onInput={event => {
        let text: string = ReactEvent.Form.currentTarget(event)["textContent"]
        onChange(text->String.replaceRegExp(/\s*\n\s*/g, " "))
      }}
      onKeyDown={event =>
        // One line, like the other fields
        if ReactEvent.Keyboard.key(event) == "Enter" {
          ReactEvent.Keyboard.preventDefault(event)
        }}
    />
  }
}

// react-datepicker calls onChange with null when the date is cleared
let nullableDate: Date.t => option<Date.t> = date => date->Obj.magic->Nullable.toOption

@react.component
let make = (
  ~detail: MemberData.detail,
  ~layout: DataGrid.t<MemberData.detail>,
  ~onSave: MemberData.edit => Future.t<result<unit, Api.error>>,
  ~onCancel: unit => unit,
  // Admin edit by default; the members panel sends a confirmation link instead
  ~emailChangeNote="? It is the member's login, so they will log in with the new address from now on. Both addresses get a notice.",
  ~emailChangeButton="Change email and save",
) => {
  let texts = SharedTexts.use().editForm
  let lang = I18n.useLang()
  let initial = MemberData.editOf(detail)
  let (edit, setEdit) = React.useState(() => initial)
  let (confirmingEmail, setConfirmingEmail) = React.useState(() => false)
  let (saving, setSaving) = React.useState(() => false)
  let (error, setError) = React.useState(() => None)

  let emailChanged =
    MemberData.normalizeEmail(edit.email) != MemberData.normalizeEmail(initial.email)

  let save = () => {
    setSaving(_ => true)
    onSave(edit)->Future.get(res => {
      setSaving(_ => false)
      switch res {
      | Ok() => ()
      | Error(err) => {
          setConfirmingEmail(_ => false)
          setError(_ => Some((serverErrorField(err), Api.showError(err))))
        }
      }
    })
  }

  let onSubmit = _ =>
    switch validate(edit, ~today=Date.make(), ~texts) {
    | Some((field, message)) => setError(_ => Some((Some(field), message)))
    | None => {
        setError(_ => None)

        // The email is the member's login: one extra step before changing it
        if emailChanged {
          setConfirmingEmail(_ => true)
        } else {
          save()
        }
      }
    }

  let textInput = (~label, ~value, ~set, ~type_="text") =>
    <input
      type_
      ariaLabel=label
      value
      onChange={event => {
        let value = ReactEvent.Form.currentTarget(event)["value"]
        setEdit(prev => set(prev, value))
      }}
    />

  // Inputs by cell id; cells without one stay as the read-only view shows them
  let editorFor = (~id, ~label): option<MemberData.edit => React.element> =>
    switch id {
    | "language" =>
      Some(
        e =>
          <Form.LanguageSelect
            value=e.language onChange={language => setEdit(prev => {...prev, language})}
          />,
      )
    | "firstName" =>
      Some(
        e => textInput(~label, ~value=e.firstName, ~set=(prev, firstName) => {...prev, firstName}),
      )
    | "lastName" =>
      Some(e => textInput(~label, ~value=e.lastName, ~set=(prev, lastName) => {...prev, lastName}))
    | "dateOfBirth" =>
      Some(
        e =>
          <Form.DatePicker
            selected=e.dateOfBirth
            onChange={date => setEdit(prev => {...prev, dateOfBirth: nullableDate(date)})}
            placeholderText="1988/01/31"
            dateFormat="yyyy/MM/dd"
            dropdownMode="select"
            peekNextMonth=Some()
            showMonthDropdown=Some()
            showYearDropdown=Some()
            isClearable=Some()
            locale=?{lang == I18n.Cs ? Some(Form.czechDates) : None}
          />,
      )
    | "email" =>
      Some(
        e =>
          textInput(~label, ~type_="email", ~value=e.email, ~set=(prev, email) => {...prev, email}),
      )
    | "phoneNumber" =>
      Some(
        e =>
          textInput(~label, ~type_="tel", ~value=e.phoneNumber, ~set=(prev, phoneNumber) => {
            ...prev,
            phoneNumber,
          }),
      )
    | "address" =>
      Some(
        _ =>
          <StreetTextBox
            label initial=initial.address onChange={address => setEdit(prev => {...prev, address})}
          />,
      )
    | "city" => Some(e => textInput(~label, ~value=e.city, ~set=(prev, city) => {...prev, city}))
    | "postalCode" =>
      Some(
        e =>
          textInput(~label, ~value=e.postalCode, ~set=(prev, postalCode) => {...prev, postalCode}),
      )
    | _ => None
    }

  let invalidField = error->Option.flatMap(((field, _)) => field)

  // Red frame around the field the error message is about
  let markInvalid = (~id, ~label) =>
    editorFor(~id, ~label)->Option.map(view =>
      if invalidField == Some(id) {
        e => <div className={styles["invalid"]}> {view(e)} </div>
      } else {
        view
      }
    )

  <Form onSubmit>
    <div className={styles["grid"]}>
      <DataGrid
        layout={editLayout(~layout, ~detail, ~editorFor=markInvalid)}
        data={RemoteData.Success(edit)}
      />
    </div>
    {if confirmingEmail {
      /* One <p>: Message is a flex column, so loose text and <strong> would each get their own line */
      <Message.Warning>
        <p>
          {React.string(texts.changeEmailFrom)}
          <strong> {React.string(initial.email)} </strong>
          {React.string(texts.changeEmailTo)}
          <strong> {React.string(MemberData.normalizeEmail(edit.email))} </strong>
          {React.string(emailChangeNote)}
        </p>
      </Message.Warning>
    } else {
      React.null
    }}
    {switch error {
    | None => React.null
    | Some((_, message)) => <Message.Error> {React.string(message)} </Message.Error>
    }}
    <Button.Panel>
      {if confirmingEmail {
        <>
          <Button onClick={_ => setConfirmingEmail(_ => false)}>
            {React.string(texts.back)}
          </Button>
          <Button variant=Button.Cta disabled=saving onClick={_ => save()}>
            {React.string(emailChangeButton)}
          </Button>
        </>
      } else {
        <>
          <Button onClick={_ => onCancel()}> {React.string(texts.cancel)} </Button>
          <Button type_="submit" variant=Button.Cta disabled=saving>
            {React.string(texts.save)}
          </Button>
        </>
      }}
    </Button.Panel>
  </Form>
}
