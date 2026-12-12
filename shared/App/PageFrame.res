// White page area next to the drawer
@module external styles: {..} = "./PageFrame/styles.module.scss"

@react.component
let make = (~children: React.element) => <main className={styles["root"]}> children </main>

module Title = {
  @react.component
  let make = (~children: React.element) => <h1 className={styles["title"]}> children </h1>
}

module Loading = {
  @react.component
  let make = () =>
    <div className={styles["loading"]}>
      <Icons.Loading variant=Icons.Dark />
    </div>
}
