@module external styles: {..} = "./MemberDetail/styles.module.scss"

open Data

type welcomeEmailPreferences = {
  csSubject: string,
  enSubject: string,
  csTemplate: string,
  enTemplate: string,
  variables: MemberData.detail => dict<string>,
}

module Actions = {
  module Send = {
    @react.component
    let make = (~modal, ~api, ~id, ~body, ~subject, ~variables, ~sendPath, ~extra, ~modalText) => {
      let (error, setError) = React.useState(() => None)
      let sendEmail = (_: JsxEvent.Mouse.t) => {
        let req =
          api->Api.postJson(
            ~path="/members/" ++ Uuid.toString(id) ++ sendPath,
            ~decoder=Api.Decode.acceptedResponse,
            ~body=MemberData.Encode.emailInfo(~extra, {body, subject, variables}),
          )

        req->Future.get(res => {
          switch res {
          | Ok(_) => Modal.Interface.closeModal(modal)
          | Error(e) => setError(_ => Some(e))
          }
        })
      }

      <Modal.Content>
        <div className={styles["modalBody"]}>
          <p> {React.string(modalText)} </p>
          {switch error {
          | None => React.null
          | Some(err) => <Message.Error> {React.string(err->Api.showError)} </Message.Error>
          }}
        </div>
        <Button.Panel>
          <Button onClick={_ => modal->Modal.Interface.closeModal}>
            {React.string("Cancel")}
          </Button>
          <Button variant=Button.Cta onClick=sendEmail> {React.string("Send email")} </Button>
        </Button.Panel>
      </Modal.Content>
    }
  }

  let sendModal = (
    ~modal,
    ~api,
    ~id,
    ~body,
    ~subject,
    ~variables,
    ~sendPath,
    ~extra,
    ~modalText,
  ): Modal.modalContent => {
    title: "Send email",
    content: <Send modal api id body subject variables sendPath extra modalText />,
  }
}

module Header = {
  @react.component
  let make = (~id, ~detail: Api.webData<MemberData.detail>) =>
    <header className={styles["header"]}>
      <h1 className={styles["title"]}>
        {React.string("Member ")}
        <span className={styles["titleId"]}>
          {switch detail {
          | Success(d) => d.id->Uuid.toString->React.string
          | _ => React.string("...")
          }}
        </span>
      </h1>
      <Page.BackButton name="members" path={"/members/" ++ Uuid.toString(id)} />
    </header>
}

/* Editable MJML body in the member's language and the Send button. The
 template is picked once, when the editor is first shown. */
module Editor = {
  @react.component
  let make = (
    ~api,
    ~modal,
    ~detail: MemberData.detail,
    ~preferences: welcomeEmailPreferences,
    ~canSend,
    ~modalText,
    ~sendPath="/send_email",
    ~extra=[],
    // Shown under the variables, inside the collapsed info box
    ~collapsedVariablesExtra: option<React.element>=?,
  ) => {
    let isCs = detail.language->Option.getOr("en") == "cs"
    let (text, setText) = React.useState(_ =>
      isCs ? preferences.csTemplate : preferences.enTemplate
    )
    let onChange = evt => {
      let emailTxt = ReactEvent.Form.target(evt)["value"]
      setText(_prev => emailTxt)
    }
    let subject = isCs ? preferences.csSubject : preferences.enSubject
    let variables = preferences.variables(detail)
    let id = detail.id

    // Values the `{{name}}` placeholders in the text are filled with when sent
    let variableList =
      <dl className={styles["variables"]}>
        {variables
        ->Dict.toArray
        ->Array.map(((name, value)) =>
          <React.Fragment key=name>
            <dt> {React.string("{{" ++ name ++ "}}")} </dt>
            <dd> {React.string(value)} </dd>
          </React.Fragment>
        )
        ->React.array}
      </dl>

    <>
      <Message.Info>
        <details className={styles["variablesToggle"]}>
          <summary>
            <span className={styles["showLabel"]}> {React.string("Show variables")} </span>
            <span className={styles["hideLabel"]}> {React.string("Hide variables")} </span>
          </summary>
          variableList
          {collapsedVariablesExtra->Option.getOr(React.null)}
        </details>
      </Message.Info>
      <textarea onChange name="body" value=text rows=40 />
      {if canSend {
        <Button.Panel>
          <Button
            variant=Button.Cta
            onClick={_ =>
              modal->Modal.Interface.openModal(
                Actions.sendModal(
                  ~modal,
                  ~api,
                  ~id,
                  ~body=text,
                  ~subject,
                  ~variables,
                  ~sendPath,
                  ~extra,
                  ~modalText,
                ),
              )}
          >
            {React.string("Send")}
          </Button>
        </Button.Panel>
      } else {
        React.null
      }}
    </>
  }
}

@react.component
let make = (~api, ~id, ~modal, ~preferences: welcomeEmailPreferences) => {
  let (detail: Api.webData<MemberData.detail>, _, _) =
    api->Hook.getData(~path="/members/" ++ Uuid.toString(id), ~decoder=MemberData.Decode.detail)

  <Page requireAnyRole=[ListMembers] mainResource=detail>
    <Header id detail />
    {switch detail {
    | Success(d) =>
      <Editor
        api
        modal
        detail=d
        preferences
        canSend={MemberData.getStatus(d) == MemberData.NewMember}
        modalText="Send email to the new member"
      />
    | _ => React.null
    }}
  </Page>
}
