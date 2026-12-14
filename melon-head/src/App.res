@module external melonLogo: string = "/static/svg/melon-head.svg"
let styles = AppShell.styles

module ConfiguredApp = {
  @react.component
  let make = (~oidc: Oidc.t, ~config: Config.t) => {
    let oidcUser = Oidc.getUser(oidc)
    let api = Api.make(~host=config.apiUrl, ~oidc)
    // The bank API serves everything under an /api prefix; request paths stay
    // prefix-free (e.g. "/payments/..."). When bank_api_url is unset the host
    // is meaningless -- callers must gate requests on Config.bankEnabled
    // instead of relying on this falling back to a dead URL.
    let bankApi = Api.make(~host=config.bankApiUrl->Option.getOr("") ++ "/api", ~oidc)
    let bankEnabled = config->Config.bankEnabled

    let (sessionState: Api.webData<Session.t>, setSessionState) = React.useState(RemoteData.init)

    let (isNavOpen, setIsNavOpen) = Nav.useOpen()
    let (isProfileOpen, setIsProfileOpen) = React.useState(_ => false)

    let url = RescriptReactRouter.useUrl()

    let modal = Modal.use()

    React.useEffect1(() => {
      let req = api->Api.getJson(~path="/session/current", ~decoder=Session.Decode.session)
      setSessionState(RemoteData.setLoading)

      req->Future.get(res => {
        setSessionState(_ => RemoteData.fromResult(res))
      })
      Some(() => Future.cancel(req))
    }, [oidcUser])

    <SessionContext.Provider value=sessionState>
      <div className={styles["root"]}>
        <AppNavigation isOpen=isNavOpen session=sessionState />
        <div className={styles["mainContainer"]}>
          <AppHeader
            toggleNav={_ => setIsNavOpen(v => !v)}
            isNavOpen
            title="Orca / Melon Head"
            logo=melonLogo
            openProfile={_ => setIsProfileOpen(_ => true)}
          />

          /* Routing to pages */
          {switch url.path {
          | list{} =>
            <Dashboard session=sessionState setSessionState api bankApi bankEnabled modal />
          | list{"applications"} => <Applications api modal />
          | list{"my-workplace-applications"} =>
            <Applications api modal scope=Applications.Workplace />
          | list{"applications", id} =>
            <ApplicationDetail id={Data.Uuid.unsafeFromString(id)} api modal />
          | list{"members"} => <Members api modal />
          | list{"members", id} =>
            <MemberDetail api bankApi bankEnabled id={Data.Uuid.unsafeFromString(id)} modal />
          | list{"members", id, "welcome"} =>
            <MemberWelcome api id={Data.Uuid.unsafeFromString(id)} modal />
          | list{"members", id, "workplacewelcome"} =>
            <MemberWorkplaceWelcome api id={Data.Uuid.unsafeFromString(id)} modal />
          | list{"members", id, "missing-dues-email"} =>
            <MemberMissingDuesEmail
              api bankApi bankEnabled id={Data.Uuid.unsafeFromString(id)} modal
            />
          | list{"elected-offices"} => <ElectedOffices api modal />
          | list{"settings"} => <Settings api session=sessionState modal config />
          | list{"workplaces"} => <Workplaces api modal />
          | list{"workplaces", id} =>
            <WorkplaceDetail api id={Data.Uuid.unsafeFromString(id)} modal />
          | list{"workplaces", id, "members"} =>
            <WorkplaceMembers api id={Data.Uuid.unsafeFromString(id)} modal />
          | list{"my-workplace"} => <MyWorkplace api />
          | list{"my-workplace-settings"} => <MyWorkplaceSettings api modal />
          | list{"missing-dues"} =>
            <MissingDues api bankApi bankEnabled bankAccount=config.unionBankAccount />
          | list{"my-workplace-missing-dues"} =>
            <MyWorkplaceMissingDues api bankApi bankEnabled bankAccount=config.unionBankAccount />
          | _ =>
            <Page>
              <ErrorPage.NotFound />
            </Page>
          }}
        </div>
        {if isProfileOpen {
          <Profile
            closeProfile={_ => setIsProfileOpen(_ => false)} session=sessionState config oidc
          />
        } else {
          React.null
        }}
      </div>
      {switch Modal.Interface.state(modal) {
      | Some(data) =>
        <Modal title=data.title close={_ => Modal.Interface.closeModal(modal)}>
          {data.content}
        </Modal>
      | None => React.null
      }}
    </SessionContext.Provider>
  }
}

module App = {
  @react.component
  let make = (~oidc: Oidc.t, ~config: JSON.t) => {
    switch Config.make(config) {
    | Ok(config) => <ConfiguredApp oidc config={config} />
    | Error(err) =>
      <div className={styles["root"]}>
        <div className={styles["appError"]}>
          <ErrorPage.Unauthorized error=err />
        </div>
      </div>
    }
  }
}
