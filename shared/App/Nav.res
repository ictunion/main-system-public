// The closeable drawer with links on the left
@module external styles: {..} = "./Nav/styles.module.scss"

type mediaQueryList = {matches: bool}
@val @scope("window") external matchMedia: string => mediaQueryList = "matchMedia"

// Phone width: the 200px drawer beside the page would leave the page too little room
let isNarrow = () => matchMedia("(max-width: 620px)").matches

/* Drawer open state: open on wide screens; on phones closed at start and again
 after every page change, so a tap on a menu item shows the page. */
let useOpen = () => {
  let (isOpen, setIsOpen) = React.useState(() => !isNarrow())
  let path = RescriptReactRouter.useUrl().path
  React.useEffect1(() => {
    if isNarrow() {
      setIsOpen(_ => false)
    }
    None
  }, [path])
  (isOpen, setIsOpen)
}

module Separator = {
  @react.component
  let make = () => <li className={styles["separator"]} />
}

module Item = {
  @react.component
  let make = (~path: string, ~text: string, ~withSeparator=true) => {
    let isOpen = switch RescriptReactRouter.useUrl().path {
    | list{} => path == "/"
    | list{route} => "/" ++ route == path
    | list{route, _} => "/" ++ route == path
    | _ => false
    }

    let className = styles["navItem"] ++ (isOpen ? " " ++ styles["navItemOpen"] : "")

    <>
      {withSeparator ? <Separator /> : React.null}
      <li className onClick={_ => RescriptReactRouter.push(path)}>
        <a> {React.string(text)} </a>
      </li>
    </>
  }
}

// A drawer entry that runs an action instead of opening a page (e.g. sign out)
module Action = {
  @react.component
  let make = (~text: string, ~onClick: unit => unit, ~withSeparator=true) => <>
    {withSeparator ? <Separator /> : React.null}
    <li className={styles["navItem"]} onClick={_ => onClick()}>
      <a> {React.string(text)} </a>
    </li>
  </>
}

module List = {
  @react.component
  let make = (~children: React.element) => <ul className={styles["navList"]}> children </ul>
}

module Loading = {
  @react.component
  let make = () =>
    <div className={styles["loading"]}>
      <Icons.Loading />
    </div>
}

@react.component
let make = (~isOpen: bool, ~children: React.element) =>
  if isOpen {
    <nav className={styles["root"]}> children </nav>
  } else {
    React.null
  }
