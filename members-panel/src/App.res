@scope("document") @val external documentElement: Dom.element = "documentElement"
@set external setHtmlLang: (Dom.element, string) => unit = "lang"
@scope("localStorage") @val external getStored: string => Nullable.t<string> = "getItem"
@scope("localStorage") @val external store: (string, string) => unit = "setItem"

// The language picked with the switch, kept in the browser across reloads
let storageKey = "members-panel-language"
let storedLang = () =>
  switch getStored(storageKey)->Nullable.toOption {
  | Some("cs") => Some(I18n.Cs)
  | Some("en") => Some(I18n.En)
  | _ => None
  }

// The panel itself, inside the language provider so its texts follow the language
module Panel = {
  @react.component
  let make = (
    ~oidc: Oidc.t,
    ~api: Api.t,
    ~bankApi: option<Api.t>,
    ~newsletterApi: option<Api.t>,
    ~unionBankAccount: option<string>,
    ~budgetUrl: option<string>,
    ~setLang: I18n.lang => unit,
  ) => {
    let texts = Texts.use()
    let (isNavOpen, setIsNavOpen) = Nav.useOpen()
    let url = RescriptReactRouter.useUrl()

    let nav =
      <Nav isOpen=isNavOpen>
        <Nav.List>
          <Nav.Item path="/" text=texts.pages.dashboard withSeparator=false />
          <Nav.Item path="/personal-info" text=texts.pages.personalInfo />
          {bankApi->Option.isSome
            ? <Nav.Item path="/membership-dues" text=texts.pages.membershipDues />
            : React.null}
          {newsletterApi->Option.isSome
            ? <Nav.Item path="/newsletters" text=texts.pages.newsletters />
            : React.null}
          <Nav.Item path="/job-history" text=texts.pages.jobHistory />
          <Nav.Action text=texts.signOut onClick={() => Oidc.signinOut(oidc)} />
        </Nav.List>
      </Nav>

    let header =
      <AppHeader
        toggleNav={_ => setIsNavOpen(v => !v)}
        isNavOpen
        title=texts.appTitle
        hideTitleWhenNarrow=true
        actions={<LanguageSwitch onChange=setLang />}
      />

    <AppShell nav header>
      {switch url.path {
      | list{} => <Dashboard api bankApi newsletterApi />
      | list{"personal-info"} =>
        <PageFrame>
          <PageFrame.Title> {React.string(texts.pages.personalInfo)} </PageFrame.Title>
          <MemberView api />
        </PageFrame>
      | list{"membership-dues"} =>
        <PageFrame>
          <PageFrame.Title> {React.string(texts.pages.membershipDues)} </PageFrame.Title>
          {bankApi->Option.mapOr(React.null, bankApi =>
            <Dues api bankApi unionBankAccount budgetUrl />
          )}
        </PageFrame>
      | list{"newsletters"} =>
        <PageFrame>
          <PageFrame.Title> {React.string(texts.pages.newsletters)} </PageFrame.Title>
          {newsletterApi->Option.mapOr(React.null, newsletterApi =>
            <Newsletters api newsletterApi />
          )}
        </PageFrame>
      | list{"job-history"} =>
        <PageFrame>
          <PageFrame.Title> {React.string(texts.pages.jobHistory)} </PageFrame.Title>
          <JobHistory api />
        </PageFrame>
      | _ =>
        <PageFrame>
          <PageFrame.Title> {React.string(texts.pages.notFound)} </PageFrame.Title>
        </PageFrame>
      }}
    </AppShell>
  }
}

@react.component
let make = (
  ~oidc: Oidc.t,
  ~apiUrl: string,
  ~bankApiUrl: option<string>,
  ~newsletterApiUrl: option<string>,
  ~unionBankAccount: option<string>,
  ~budgetUrl: option<string>,
) => {
  let api = React.useMemo0(() => Api.make(~host=apiUrl, ~oidc))
  // bank-system serves everything under /api; None when the bank feature isn't configured
  let bankApi = React.useMemo0(() =>
    bankApiUrl->Option.map(url => Api.make(~host=url ++ "/api", ~oidc))
  )
  // newsletter-system too; None hides the Newsletters page
  let newsletterApi = React.useMemo0(() =>
    newsletterApiUrl->Option.map(url => Api.make(~host=url ++ "/api", ~oidc))
  )

  /* The member's language from Orca until they pick one with the switcher; the pick
   is kept in this browser. English while the member loads or without one. */
  let (memberLang, setMemberLang) = React.useState(() => I18n.En)
  let (pickedLang, setPickedLang) = React.useState(storedLang)
  let lang = pickedLang->Option.getOr(memberLang)

  React.useEffect0(() => {
    let req = api->Api.getJson(~path=SelfMember.path, ~decoder=SelfMember.decode)
    req->Future.get(res =>
      switch res {
      | Ok({detail}) => setMemberLang(_ => I18n.fromCode(detail.language))
      | Error(_) => ()
      }
    )
    Some(() => Future.cancel(req))
  })

  // Screen readers pronounce the page in its language
  React.useEffect1(() => {
    documentElement->setHtmlLang(I18n.toCode(lang))
    None
  }, [lang])

  <I18n.Provider value=lang>
    <Panel
      oidc
      api
      bankApi
      newsletterApi
      unionBankAccount
      budgetUrl
      setLang={lang => {
        store(storageKey, I18n.toCode(lang))
        setPickedLang(_ => Some(lang))
      }}
    />
  </I18n.Provider>
}
