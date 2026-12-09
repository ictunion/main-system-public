@module external styles: {..} = "./MemberEditForm/styles.module.scss"

/* Inline edit of a member's personal data inside the page's own read-only
   layout. Knows nothing about the API or the session: the page passes `layout`
   and `onSave`, so the members panel can reuse it for self-service. */

let emailPattern = /^[^\s@]+@[^\s@]+$/

/* First problem the server would refuse with a 422, so the user sees it in words:
 (cell label of the field, message) */
let validate = (edit: MemberData.edit, ~today: Date.t): option<(string, string)> =>
  if !(emailPattern->RegExp.test(edit.email->String.trim)) {
    Some(("Email", "Enter a valid email address."))
  } else if !(["cs", "en"]->Array.includes(edit.language)) {
    Some(("Language", "Pick Czech or English as the language."))
  } else {
    switch edit.dateOfBirth {
    | Some(date) if date->Date.getTime > today->Date.getTime =>
      Some(("Date of Birth", "Date of birth can't be in the future."))
    | _ => None
    }
  }

/* Field a server refusal is about. Both conflicts PATCH /members/{id} answers
 (current member or Keycloak account has the email) are about the email. */
let serverErrorField = (err: Api.error): option<string> =>
  switch err {
  | ApiError({code: 409}) => Some("Email")
  | _ => None
  }

/* The page's read-only layout with editable cells swapped for inputs: same rows,
 cells and widths, so nothing moves when switching to edit mode. */
let editLayout = (
  ~layout: DataGrid.t<MemberData.detail>,
  ~detail: MemberData.detail,
  ~editorFor: string => option<MemberData.edit => React.element>,
): DataGrid.t<MemberData.edit> =>
  layout->Array.map((row): DataGrid.row<MemberData.edit> => {
    label: row.label,
    cells: row.cells->Array.map((cell): DataGrid.cell<MemberData.edit> => {
      label: cell.label,
      minmax: cell.minmax,
      view: switch editorFor(cell.label) {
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
) => {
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
    switch validate(edit, ~today=Date.make()) {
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

  // Inputs by cell label; cells without one stay as the read-only view shows them
  let editorFor = (label): option<MemberData.edit => React.element> =>
    switch label {
    | "Language" =>
      Some(
        e =>
          <Form.LanguageSelect
            value=e.language onChange={language => setEdit(prev => {...prev, language})}
          />,
      )
    | "First Name" =>
      Some(
        e => textInput(~label, ~value=e.firstName, ~set=(prev, firstName) => {...prev, firstName}),
      )
    | "Last Name" =>
      Some(e => textInput(~label, ~value=e.lastName, ~set=(prev, lastName) => {...prev, lastName}))
    | "Date of Birth" =>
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
          />,
      )
    | "Email" =>
      Some(
        e =>
          textInput(~label, ~type_="email", ~value=e.email, ~set=(prev, email) => {...prev, email}),
      )
    | "Phone Number" =>
      Some(
        e =>
          textInput(~label, ~type_="tel", ~value=e.phoneNumber, ~set=(prev, phoneNumber) => {
            ...prev,
            phoneNumber,
          }),
      )
    | "Address" =>
      Some(
        _ =>
          <StreetTextBox
            label initial=initial.address onChange={address => setEdit(prev => {...prev, address})}
          />,
      )
    | "City" => Some(e => textInput(~label, ~value=e.city, ~set=(prev, city) => {...prev, city}))
    | "Postal Code" =>
      Some(
        e =>
          textInput(~label, ~value=e.postalCode, ~set=(prev, postalCode) => {...prev, postalCode}),
      )
    | _ => None
    }

  let invalidField = error->Option.flatMap(((field, _)) => field)

  // Red frame around the field the error message is about
  let markInvalid = label =>
    editorFor(label)->Option.map(view =>
      if invalidField == Some(label) {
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
      <Message.Warning>
        {React.string("Change the email from ")}
        <strong> {React.string(initial.email)} </strong>
        {React.string(" to ")}
        <strong> {React.string(MemberData.normalizeEmail(edit.email))} </strong>
        {React.string(
          "? It is the member's login, so they will log in with the new address from now on. Both addresses get a notice.",
        )}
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
          <Button onClick={_ => setConfirmingEmail(_ => false)}> {React.string("Back")} </Button>
          <Button variant=Button.Cta disabled=saving onClick={_ => save()}>
            {React.string("Change email and save")}
          </Button>
        </>
      } else {
        <>
          <Button onClick={_ => onCancel()}> {React.string("Cancel")} </Button>
          <Button type_="submit" variant=Button.Cta disabled=saving>
            {React.string("Save")}
          </Button>
        </>
      }}
    </Button.Panel>
  </Form>
}
