// Orca's `SelfMemberDetail`: the member detail (without the admins' note) plus
// the email change waiting for confirmation
type t = {
  detail: MemberData.detail,
  pendingEmail: option<string>,
}

let decode = Json.Decode.id->Json.Decode.map(json => {
  let pending = Json.Decode.object(field =>
    field.required("pending_email", Json.Decode.option(Json.Decode.string))
  )
  switch (Json.decode(json, MemberData.Decode.detail), Json.decode(json, pending)) {
  | (Ok(detail), Ok(pendingEmail)) => {detail, pendingEmail}
  | (Error(err), _) | (_, Error(err)) => throw(Json.Decode.DecodeError(err))
  }
})

let path = "/session/current/member"

/* Result of the email confirmation link: Orca redirects back here with
 `?email_change=confirmed|expired|taken|failed` */
let emailChangeMessage = (outcome: string, ~texts: Texts.personalInfo): option<React.element> =>
  switch outcome {
  | "confirmed" => Some(<Message.Info> {React.string(texts.emailConfirmed)} </Message.Info>)
  | "expired" => Some(<Message.Error> {React.string(texts.emailLinkExpired)} </Message.Error>)
  | "taken" => Some(<Message.Error> {React.string(texts.emailTaken)} </Message.Error>)
  | "failed" => Some(<Message.Error> {React.string(texts.emailChangeFailed)} </Message.Error>)
  | _ => None
  }

// Cell ids mark the fields MemberEditForm edits
let layout = (texts: Texts.fields, ~locale: string): DataGrid.t<MemberData.detail> => [
  {
    label: texts.membership,
    cells: [
      {
        label: texts.memberNumber,
        view: d => View.paddedNumber(d.memberNumber, ()),
        minmax: ("200px", "900px"),
      },
      {
        // Internal ID, so a member reporting a problem can tell us exactly which record it is
        label: texts.memberId,
        // Wraps on phones instead of being cut off by the cell
        view: d =>
          <span style={{overflowWrap: "anywhere"}}>
            {d.id->Data.Uuid.toString->React.string}
          </span>,
        minmax: ("350px", "900px"),
      },
    ],
  },
  {
    label: texts.personalInformation,
    cells: [
      {
        id: "firstName",
        label: texts.firstName,
        view: d => View.option(d.firstName, React.string),
        minmax: ("200px", "900px"),
      },
      {
        id: "lastName",
        label: texts.lastName,
        view: d => View.option(d.lastName, React.string),
        minmax: ("200px", "900px"),
      },
      {
        id: "dateOfBirth",
        label: texts.dateOfBirth,
        view: d =>
          View.option(d.dateOfBirth, a =>
            a->Date.toLocaleDateStringWithLocale(locale)->React.string
          ),
        minmax: ("250px", "250px"),
      },
    ],
  },
  {
    label: texts.contacts,
    cells: [
      {
        id: "email",
        label: texts.email,
        view: d => View.option(d.email, email => email->Data.Email.toString->React.string),
        minmax: ("300px", "900px"),
      },
      {
        id: "phoneNumber",
        label: texts.phoneNumber,
        view: d =>
          View.option(d.phoneNumber, phone => phone->Data.PhoneNumber.toString->React.string),
        minmax: ("150px", "500px"),
      },
      {
        id: "language",
        label: texts.language,
        view: d => View.option(d.language, React.string),
        minmax: ("200px", "200px"),
      },
    ],
  },
  {
    label: texts.address,
    cells: [
      {
        id: "address",
        label: texts.address,
        view: d => View.option(d.address, React.string),
        minmax: ("300px", "900px"),
      },
      {
        id: "city",
        label: texts.city,
        view: d => View.option(d.city, React.string),
        minmax: ("150px", "500px"),
      },
      {
        id: "postalCode",
        label: texts.postalCode,
        view: d => View.option(d.postalCode, React.string),
        minmax: ("150px", "150px"),
      },
    ],
  },
]
