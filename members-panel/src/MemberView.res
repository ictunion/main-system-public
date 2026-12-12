type urlSearchParams
@new external urlSearchParams: string => urlSearchParams = "URLSearchParams"
@send external getParam: (urlSearchParams, string) => Nullable.t<string> = "get"
@val external locationSearch: string = "window.location.search"
@val external locationPathname: string = "window.location.pathname"
@scope(("window", "history")) @val
external replaceState: (Nullable.t<'a>, string, string) => unit = "replaceState"

// The member's own data and its edit form (Personal Information page)
@react.component
let make = (~api: Api.t) => {
  let texts = Texts.use()
  let locale = I18n.locale(I18n.useLang())
  let (member: Api.webData<SelfMember.t>, setMember) = React.useState(RemoteData.init)
  let (editing, setEditing) = React.useState(() => false)
  // Result of the confirmation link, read once; the URL is cleaned so a reload doesn't repeat it
  let (emailChange, _) = React.useState(() =>
    urlSearchParams(locationSearch)->getParam("email_change")->Nullable.toOption
  )

  React.useEffect0(() => {
    if emailChange->Option.isSome {
      replaceState(Nullable.null, "", locationPathname)
    }
    setMember(RemoteData.setLoading)
    let req = api->Api.getJson(~path=SelfMember.path, ~decoder=SelfMember.decode)
    req->Future.get(res => setMember(_ => RemoteData.fromResult(res)))
    Some(() => Future.cancel(req))
  })

  let (cancelState: Api.webData<unit>, setCancelState) = React.useState(RemoteData.init)
  // Drops the pending email change; the email itself never changed
  let cancelEmailChange = _ => {
    setCancelState(RemoteData.setLoading)
    api
    ->Api.deleteJson(
      ~path=SelfMember.path ++ "/email-change",
      ~decoder=SelfMember.decode,
      ~body=None,
    )
    ->Future.get(res =>
      switch res {
      | Ok(saved) =>
        setMember(_ => RemoteData.Success(saved))
        setCancelState(_ => RemoteData.Idle)
      | Error(err) => setCancelState(_ => RemoteData.Failure(err))
      }
    )
  }

  let save = edit =>
    api
    ->Api.patchJson(
      ~path=SelfMember.path,
      ~decoder=SelfMember.decode,
      ~body=MemberData.Encode.edit(edit),
    )
    ->Future.mapOk(saved => {
      setMember(_ => RemoteData.Success(saved))
      setEditing(_ => false)
    })

  <>
    {emailChange
    ->Option.flatMap(SelfMember.emailChangeMessage(~texts=texts.personalInfo, ...))
    ->Option.getOr(React.null)}
    // Shown in edit mode too, so the form doesn't jump
    {switch member {
    | Success({pendingEmail: Some(email)}) =>
      <Message.Warning>
        <p>
          {React.string(texts.personalInfo.confirmationSentTo)}
          <strong> {React.string(email)} </strong>
          {React.string(texts.personalInfo.confirmationSentAfter)}
        </p>
        {switch cancelState {
        | Failure(err) =>
          <p> {React.string(texts.personalInfo.cancelFailed ++ Api.showError(err))} </p>
        | _ => React.null
        }}
        <Button.Panel>
          <Button onClick=cancelEmailChange disabled={cancelState == Loading}>
            {React.string(texts.personalInfo.cancelEmailChange)}
          </Button>
        </Button.Panel>
      </Message.Warning>
    | _ => React.null
    }}
    {switch (editing, member) {
    | (true, Success({detail})) =>
      <MemberEditForm
        detail
        layout={SelfMember.layout(texts.fields, ~locale)}
        onSave=save
        onCancel={() => setEditing(_ => false)}
        emailChangeNote=texts.personalInfo.emailChangeNote
        emailChangeButton=texts.personalInfo.emailChangeButton
      />
    | (_, Failure(Api.ApiError({code: 404}))) =>
      <Message.Error> {React.string(texts.notLinked)} </Message.Error>
    | (_, Failure(err)) => <Message.Error> {React.string(Api.showError(err))} </Message.Error>
    | _ =>
      <>
        <DataGrid
          layout={SelfMember.layout(texts.fields, ~locale)}
          data={member->RemoteData.map(({detail}) => detail)}
        />
        {switch member {
        | Success(_) =>
          <Button.Panel>
            <Button onClick={_ => setEditing(_ => true)}>
              {React.string(texts.personalInfo.edit)}
            </Button>
          </Button.Panel>
        | _ => React.null
        }}
      </>
    }}
  </>
}
