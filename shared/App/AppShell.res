// Theme (colors, :root variables) and the app frame: drawer on the left, header
// and page on the right. Shared by Melon Head and the members panel.
@module external styles: {..} = "./AppShell/styles.module.scss"

@react.component
let make = (~nav: React.element, ~header: React.element, ~children: React.element) =>
  <div className={styles["root"]}>
    nav
    <div className={styles["mainContainer"]}>
      header
      children
    </div>
  </div>
