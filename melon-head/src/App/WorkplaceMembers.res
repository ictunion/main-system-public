@module external styles: {..} = "./Members/styles.module.scss"

open Data

@react.component
let make = (~api: Api.t, ~id, ~modal) => {
  let (currentWorkplace, _, _) =
    api->Hook.getData(
      ~path="/workplaces/" ++ Uuid.toString(id),
      ~decoder=WorkplaceData.Decode.summary,
    )

  let (workplaceMembers, _, refreshWorkplaceMembers) =
    api->Hook.getData(
      ~path="/workplaces/" ++ Uuid.toString(id) ++ "/members",
      ~decoder=Json.Decode.array(MemberData.Decode.summary),
    )

  let (query, setQuery) = React.useState(_ => "")

  let displayedMembers =
    workplaceMembers->RemoteData.map(Array.filter(_, MemberFilter.matches(query)))

  let openNewNoteModal = (uuid, note) =>
    Modal.Interface.openModal(
      modal,
      NewNote.Member.modal(~api, ~modal, ~refresh=refreshWorkplaceMembers, uuid, note),
    )

  <Page requireAnyRole=[ListWorkplaces]>
    <Page.Title>
      {React.string(
        "Members from " ++
        currentWorkplace->RemoteData.unwrap(~default="cannot happen", s => s.name),
      )}
    </Page.Title>
    <SessionContext.RequireRole anyOf=[Session.ListWorkplaces]>
      <Page.BackButton name="workplaces" path="/workplaces" />
    </SessionContext.RequireRole>
    <Button.Panel>
      <MemberFilter value=query onChange={q => setQuery(_ => q)} />
    </Button.Panel>
    <MemberSummaryTable
      data=displayedMembers
      onNoteClick={(id, note) => openNewNoteModal(id, note)}
      columns=MemberSummaryTable.defaultColumns
    >
      <MemberFilter.Empty query>
        <p> {React.string("There are no members yet.")} </p>
      </MemberFilter.Empty>
    </MemberSummaryTable>
  </Page>
}
