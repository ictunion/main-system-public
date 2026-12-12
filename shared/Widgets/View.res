@module external styles: {..} = "./View/styles.module.scss"

@scope("window") @val external window_open: (string, string) => unit = "open"

let option = (o: option<'a>, view: 'a => React.element): React.element => {
  switch o {
  | Some(v) => view(v)
  | None => React.string("---")
  }
}

// Member number left-padded to 7 digits with dimmed zeros; ★ marks a workplace representative
let paddedNumber = (n: int, ~isRepresentative: option<bool>=None, ()): React.element => {
  let stringified = Int.toString(n)
  let prefix = "0000000"
  let shortenedPrefix =
    prefix->String.slice(~start=0, ~end=Math.Int.max(0, 7 - String.length(stringified)))
  let style: ReactDOM.Style.t = {color: "rgba(var(--rgb_color1), 0.7)"}

  <span>
    <span style> {React.string(shortenedPrefix)} </span>
    {React.string(stringified)}
    {switch isRepresentative {
    | Some(true) =>
      <span title="Workplace representative" style={{color: "#E8B322"}}>
        {React.string(" ★")}
      </span>
    | _ => React.null
    }}
  </span>
}

let fileRow = (~api: Api.t, file: Data.file): React.element => {
  open Data
  let fileName = file.name ++ "." ++ file.fileType

  let openFile = _ => {
    let fileUrl = api.host ++ "/files/" ++ file.id->Uuid.toString ++ "?token=" ++ Api.getToken(api)

    window_open(fileUrl, "_blank")
  }

  <tr key={Uuid.toString(file.id)}>
    <td>
      <a onClick=openFile> {React.string(fileName)} </a>
    </td>
    <td> {file.createdAt->Date.toLocaleString->React.string} </td>
  </tr>
}

let filesTable = (~api: Api.t, ~files: array<Data.file>): React.element => {
  <table className={styles["filesTable"]}>
    <thead>
      <tr>
        <th> {React.string("File Name")} </th>
        <th> {React.string("Created at")} </th>
      </tr>
    </thead>
    <tbody> {files->Array.map(fileRow(~api, ...))->React.array} </tbody>
  </table>
}
