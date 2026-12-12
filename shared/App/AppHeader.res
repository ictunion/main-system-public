@module external styles: {..} = "./AppHeader/styles.module.scss"

@react.component
let make = (
  ~toggleNav: JsxEvent.Mouse.t => unit,
  ~isNavOpen: bool,
  ~title: string,
  ~logo: option<string>=?,
  ~openProfile: option<JsxEvent.Mouse.t => unit>=?,
  // Controls at the right end, e.g. the members panel's language switch
  ~actions: option<React.element>=?,
  // Narrow screens show no title text (logo stays); the h1 keeps its grid column
  ~hideTitleWhenNarrow=false,
) => {
  let openHome = _ => RescriptReactRouter.push("/")
  let rootClass = styles["root"] ++ (isNavOpen ? " " ++ styles["withNav"] : "")
  let navBtnClass = styles["navBtn"] ++ (isNavOpen ? " " ++ styles["navBtnClose"] : "")
  <header className=rootClass>
    <button className=navBtnClass onClick=toggleNav>
      <div className={styles["navBtnInner"]}>
        <Icons.Hamburger isOpen=isNavOpen />
      </div>
    </button>
    <h1 className={styles["appTitle"]} onClick=openHome>
      {logo->Option.mapOr(React.null, src => <img src className={styles["logo"]} />)}
      {hideTitleWhenNarrow
        ? <span className={styles["wideOnly"]}> {React.string(title)} </span>
        : React.string(title)}
    </h1>
    {switch openProfile {
    | Some(onClick) =>
      <button className={styles["profileBtn"]} onClick>
        <Icons.Profile />
      </button>
    | None => React.null
    }}
    {actions->Option.mapOr(React.null, actions =>
      <div className={styles["actions"]}> actions </div>
    )}
  </header>
}
