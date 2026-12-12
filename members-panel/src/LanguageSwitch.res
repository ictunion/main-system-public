@module external styles: {..} = "./LanguageSwitch/styles.module.scss"
// SVG, not emoji: Windows draws flag emoji as the letters "CZ" and "GB".
// The default export is the URL; the module object itself is not a string.
@module("./LanguageSwitch/flag-cz.svg") external flagCz: string = "default"
@module("./LanguageSwitch/flag-gb.svg") external flagGb: string = "default"

// Each language named in itself, so a member who can't read the current one still finds theirs
let languages = [(I18n.Cs, flagCz, "CS", "Čeština"), (I18n.En, flagGb, "EN", "English")]

// The two languages side by side in the header; the current one is marked
@react.component
let make = (~onChange: I18n.lang => unit) => {
  let current = I18n.useLang()
  let texts = Texts.use()

  <div role="group" ariaLabel=texts.fields.language className={styles["root"]}>
    {languages
    ->Array.map(((lang, flag, short, name)) =>
      <button
        key=short
        type_="button"
        lang={I18n.toCode(lang)}
        title=name
        ariaPressed={lang == current ? #"true" : #"false"}
        className={styles["option"] ++ (lang == current ? " " ++ styles["current"] : "")}
        onClick={_ => onChange(lang)}
      >
        // Decoration: the code next to it names the language
        <img src=flag alt="" className={styles["flag"]} />
        {React.string(short)}
      </button>
    )
    ->React.array}
  </div>
}
