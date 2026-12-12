@module external styles: {..} = "./Newsletters/styles.module.scss"

// One list from newsletter-system's `GET /api/me/lists`
type list = {
  id: string,
  name: string,
  description: option<string>,
  // `private`, `members` or `public`
  visibility: string,
  // `subscribed`, `unsubscribed`, `removed`, or None when never on the list
  status: option<string>,
}

let decode = Json.Decode.object(field =>
  field.required(
    "lists",
    Json.Decode.array(
      Json.Decode.object(field => {
        id: field.required("id", Json.Decode.string),
        name: field.required("name", Json.Decode.string),
        description: field.required("description", Json.Decode.option(Json.Decode.string)),
        visibility: field.required("visibility", Json.Decode.string),
        status: field.required("status", Json.Decode.option(Json.Decode.string)),
      }),
    ),
  )
)

/* newsletter-system knows the account only after orca sent its `keycloak_sub`.
 The only 404 of the list call; its body may not have the shape Api decodes. */
let notLinkedYet = (err: Api.error) =>
  switch err {
  | ApiError({code: 404}) => true
  | DecodingError(_, json) => JSON.stringify(json)->String.includes("no member linked")
  | _ => false
  }

// The member's newsletters, each subscribed or not with a checkbox (Newsletters page)
@react.component
let make = (~api: Api.t, ~newsletterApi: Api.t) => {
  let texts = Texts.use().newsletters
  let (lists: Api.webData<array<list>>, setLists) = React.useState(RemoteData.init)
  // The list being changed: further clicks wait for it
  let (pending, setPending) = React.useState(() => None)
  let (changeError, setChangeError) = React.useState(() => None)
  // Orca's email for the intro; the intro goes without it until it loads or if it fails
  let (email, setEmail) = React.useState(() => None)

  let load = () => {
    let req = newsletterApi->Api.getJson(~path="/me/lists", ~decoder=decode)
    req->Future.get(res => setLists(_ => RemoteData.fromResult(res)))
    req
  }

  React.useEffect0(() => {
    setLists(RemoteData.setLoading)
    let req = load()
    let memberReq = api->Api.getJson(~path=SelfMember.path, ~decoder=SelfMember.decode)
    memberReq->Future.get(res =>
      switch res {
      | Ok({detail}) => setEmail(_ => detail.email->Option.map(Data.Email.toString))
      | Error(_) => ()
      }
    )
    Some(
      () => {
        Future.cancel(req)
        Future.cancel(memberReq)
      },
    )
  })

  let toggle = (list: list) =>
    if pending->Option.isNone {
      setPending(_ => Some(list.id))
      setChangeError(_ => None)
      let path = "/me/lists/" ++ list.id
      // Both answer 204, which Api reports as `Error(Empty)`
      let decoder = Json.Decode.id
      let req = if list.status == Some("subscribed") {
        newsletterApi->Api.deleteJson(~path, ~decoder, ~body=None)
      } else {
        newsletterApi->Api.put(~path, ~decoder)
      }
      req->Future.get(res => {
        switch res {
        | Ok(_) | Error(Empty) => ()
        | Error(err) => setChangeError(_ => Some(texts.changeFailed ++ Api.showError(err)))
        }
        // Re-read instead of guessing the new status
        load()->Future.get(_ => setPending(_ => None))
      })
    }

  <div className={styles["root"]}>
    <p className={styles["intro"]}> {React.string(texts.intro(email))} </p>
    {changeError->Option.mapOr(React.null, msg =>
      <Message.Error> {React.string(msg)} </Message.Error>
    )}
    {switch lists {
    | Failure(err) if notLinkedYet(err) =>
      <Message.Info> {React.string(texts.notLinkedYet)} </Message.Info>
    | Failure(err) => <Message.Error> {React.string(Api.showError(err))} </Message.Error>
    | Success(lists) =>
      let subscribed = (list: list) => list.status == Some("subscribed")
      let withVisibility = visibility => lists->Array.filter(list => list.visibility == visibility)
      // Private lists show only to their subscribers, who cannot leave them here (the API allows it)
      let internal = Array.concat(
        withVisibility("private")->Array.filter(subscribed),
        withVisibility("members"),
      )
      let column = (title, lists) =>
        <section className={styles["column"]}>
          <h2> {React.string(title)} </h2>
          {if lists == [] {
            <p> {React.string(texts.noLists)} </p>
          } else {
            <ul className={styles["lists"]}>
              {lists
              ->Array.map(list =>
                <li key={list.id}>
                  <Form.CheckboxButton
                    checked={subscribed(list)}
                    disabled={list.visibility == "private"}
                    onChange={_ => toggle(list)}
                  >
                    {React.string(list.name)}
                  </Form.CheckboxButton>
                  {switch list.description {
                  | Some(text) if text != "" => <p> {React.string(text)} </p>
                  | _ => React.null
                  }}
                </li>
              )
              ->React.array}
            </ul>
          }}
        </section>
      <div className={styles["columns"]}>
        {column(texts.internalTitle, internal)}
        {column(texts.publicTitle, withVisibility("public"))}
      </div>
    | Idle | Loading => <Icons.Loading variant=Icons.Dark />
    }}
  </div>
}
