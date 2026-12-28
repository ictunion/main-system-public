/* Query-string state: read from `RescriptReactRouter.useUrl().search`,
   written with `replace` so typing in a filter doesn't pile up history
   entries. Other params and the hash (Members tabs) are kept. */

type params
@new external make: string => params = "URLSearchParams"
@send @return(nullable) external get: (params, string) => option<string> = "get"
@send external set: (params, string, string) => unit = "set"
@send external delete: (params, string) => unit = "delete"
@send external toString: params => string = "toString"

let get = (search: string, key: string): option<string> => make(search)->get(key)

// The current URL with `updates` applied to its query; `None` removes a param.
let withParams = (updates: array<(string, option<string>)>) => {
  let url = RescriptReactRouter.dangerouslyGetInitialUrl()
  let params = make(url.search)
  updates->Array.forEach(((key, value)) =>
    switch value {
    | Some(v) => params->set(key, v)
    | None => params->delete(key)
    }
  )
  let search = params->toString
  let path = "/" ++ url.path->List.toArray->Array.join("/")
  let hash = url.hash == "" ? "" : "#" ++ url.hash
  path ++ (search == "" ? "" : "?" ++ search) ++ hash
}

let replace = (key: string, value: option<string>) =>
  RescriptReactRouter.replace(withParams([(key, value)]))
