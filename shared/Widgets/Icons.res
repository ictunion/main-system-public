@module external styles: {..} = "./Icons/styles.module.scss"
// Default export: the URL with either app's webpack (melon-head file-loader, members panel asset/resource)
@module("../static/svg/profile.svg") external profileImg: string = "default"

type variant =
  | Dark
  | Light

module Hamburger = {
  @react.component
  let make = (~isOpen: bool) => {
    let classNames = styles["hamburger"] ++ (isOpen ? " " ++ styles["hamburgerOpen"] : "")

    <span className=classNames>
      <i />
    </span>
  }
}

module Profile = {
  @react.component
  let make = (~variant: variant=Dark) => {
    let className = switch variant {
    | Dark => styles["profileDark"]
    | Light => styles["profileLight"]
    }

    <span className>
      <img src=profileImg alt="profile" />
    </span>
  }
}

module Close = {
  @react.component
  let make = (~variant: variant=Dark) => {
    let className = switch variant {
    | Dark => styles["closeDark"]
    | Light => styles["closeLight"]
    }
    <span className />
  }
}

module Loading = {
  @react.component
  let make = (~variant: variant=Light) => {
    let className = switch variant {
    | Light => styles["loadingLight"]
    | Dark => styles["loadingDark"]
    }
    <div className>
      <div />
      <div />
      <div />
      <div />
    </div>
  }
}
