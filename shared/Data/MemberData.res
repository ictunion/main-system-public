open Data

type summary = {
  id: Uuid.t,
  memberNumber: int,
  firstName: option<string>,
  lastName: option<string>,
  email: option<Email.t>,
  phoneNumber: option<PhoneNumber.t>,
  note: option<string>,
  city: option<string>,
  language: option<string>,
  leftAt: option<Date.t>,
  companyNames: array<option<string>>,
  createdAt: Date.t,
  workplaceIds: array<Uuid.t>,
  isRepresentative: option<bool>,
  sub: option<Uuid.t>,
}

type newMember = {
  memberNumber: option<string>, // Not really a member number until we validate the value
  firstName: string,
  lastName: string,
  // this should be able to hold invalid state as well so it's not email type
  email: string,
  // this should be able to hold invalid state as well so it's not phoneNumber type
  phoneNumber: string,
  note: option<string>,
  dateOfBirth: option<Date.t>,
  address: string,
  city: string,
  postalCode: string,
  language: string,
}

type newWorkplaceMember = {memberId: string}

type emailInfo = {
  body: string,
  subject: string,
  variables: dict<string>,
}

type detail = {
  id: Uuid.t,
  memberNumber: int,
  firstName: option<string>,
  lastName: option<string>,
  dateOfBirth: option<Date.t>,
  email: option<Email.t>,
  phoneNumber: option<PhoneNumber.t>,
  note: option<string>,
  address: option<string>,
  city: option<string>,
  postalCode: option<string>,
  language: option<string>,
  applicationId: option<Uuid.t>,
  leftAt: option<Date.t>,
  onboardingFinishAt: option<Date.t>,
  workplaceId: option<Uuid.t>,
  isRepresentative: option<bool>,
  createdAt: Date.t,
  sub: option<Uuid.t>,
}

/* Personal data as the edit form holds it: text as typed, a blank field clears
 the value. The note is not part of it, it has its own endpoint. */
type edit = {
  firstName: string,
  lastName: string,
  dateOfBirth: option<Date.t>,
  email: string,
  phoneNumber: string,
  address: string,
  city: string,
  postalCode: string,
  language: string,
}

let editOf = (d: detail): edit => {
  firstName: d.firstName->Option.getOr(""),
  lastName: d.lastName->Option.getOr(""),
  dateOfBirth: d.dateOfBirth,
  email: d.email->Option.mapOr("", Email.toString),
  phoneNumber: d.phoneNumber->Option.mapOr("", PhoneNumber.toString),
  address: d.address->Option.getOr(""),
  city: d.city->Option.getOr(""),
  postalCode: d.postalCode->Option.getOr(""),
  language: d.language->Option.getOr(""),
}

/* One row of the change log: the personal data as it was before a change. The
 values after it are in the next newer row, or the member record itself. */
type historyEntry = {
  before: edit,
  changedAt: Date.t,
  changedBy: option<Uuid.t>,
  changeSource: option<string>,
  changedByName: option<string>,
}

/* One row of `member_reminders`: when and how the member was reminded. */
type reminder = {
  id: Uuid.t,
  kind: string,
  channel: string,
  recipient: option<string>,
  remindedByName: string,
  remindedAt: Date.t,
}

let historyFields: array<(string, edit => string)> = [
  ("First Name", e => e.firstName),
  ("Last Name", e => e.lastName),
  ("Date of Birth", e => e.dateOfBirth->Option.mapOr("", Data.Day.toString)),
  ("Email", e => e.email),
  ("Phone Number", e => e.phoneNumber),
  ("Address", e => e.address),
  ("City", e => e.city),
  ("Postal Code", e => e.postalCode),
  ("Language", e => e.language),
]

/* Pairs each entry (newest first) with its changed fields as (label, old, new).
 Entries with nothing to show are dropped: an empty string turned into NULL is
 a change to the database, but both read "". */
let historyChanges = (entries: array<historyEntry>, ~current: detail) =>
  entries
  ->Array.mapWithIndex((entry, i) => {
    let after = switch entries->Array.get(i - 1) {
    | Some(newer) if i > 0 => newer.before
    | _ => editOf(current)
    }
    let changes = historyFields->Array.filterMap(((label, get)) => {
      let (old, new) = (get(entry.before), get(after))
      old == new ? None : Some((label, old, new))
    })
    (entry, changes)
  })
  ->Array.filter(((_, changes)) => changes->Array.length > 0)

// Orca stores the email trimmed and lowercased; compare the same way
let normalizeEmail = email => email->String.trim->String.toLowerCase

type occupation = {
  id: Uuid.t,
  companyName: option<string>,
  position: option<string>,
  source: string,
  createdAt: Date.t,
  // "2026" or "2026-05"; no end for an ongoing job
  start: string,
  end: option<string>,
}

// An occupation's start or end, "2026-05" shown as "05/2026"
let viewOccupationDate = date =>
  switch date->String.split("-") {
  | [year, month] => month ++ "/" ++ year
  | _ => date
  }

type newOccupation = {
  companyName: string,
  position: string,
  source: string,
}

type status =
  | NewMember
  | CurrentMember
  | PastMember

let getStatus = detail => {
  switch detail.leftAt {
  | Some(_) => PastMember
  | None =>
    switch detail.onboardingFinishAt {
    | Some(_) => CurrentMember
    | None => NewMember
    }
  }
}

module Decode = {
  open Json.Decode

  let summary = object(field => {
    id: field.required("id", Uuid.decode),
    memberNumber: field.required("member_number", int),
    firstName: field.required("first_name", option(string)),
    lastName: field.required("last_name", option(string)),
    email: field.required("email", option(Email.decode)),
    phoneNumber: field.required("phone_number", option(PhoneNumber.decode)),
    note: field.required("note", option(string)),
    city: field.required("city", option(string)),
    language: field.required("language", option(string)),
    leftAt: field.required("left_at", option(date)),
    companyNames: field.required("company_names", array(option(string))),
    createdAt: field.required("created_at", date),
    workplaceIds: field.required("workplace_ids", array(Uuid.decode)),
    isRepresentative: field.required("is_representative", option(bool)),
    sub: field.required("sub", option(Uuid.decode)),
  })

  let detail = object(field => {
    id: field.required("id", Uuid.decode),
    memberNumber: field.required("member_number", int),
    firstName: field.required("first_name", option(string)),
    lastName: field.required("last_name", option(string)),
    dateOfBirth: field.required("date_of_birth", option(Data.Decode.day)),
    email: field.required("email", option(Email.decode)),
    phoneNumber: field.required("phone_number", option(PhoneNumber.decode)),
    note: field.required("note", option(string)),
    address: field.required("address", option(string)),
    city: field.required("city", option(string)),
    postalCode: field.required("postal_code", option(string)),
    language: field.required("language", option(string)),
    applicationId: field.required("application_id", option(Uuid.decode)),
    leftAt: field.required("left_at", option(date)),
    onboardingFinishAt: field.required("onboarding_finished_at", option(date)),
    workplaceId: field.required("workplace_id", option(Uuid.decode)),
    isRepresentative: field.required("is_representative", option(bool)),
    createdAt: field.required("created_at", date),
    sub: field.required("sub", option(Uuid.decode)),
  })

  let historyEntry = object(field => {
    let text = name => field.required(name, option(string))->Option.getOr("")
    {
      before: {
        firstName: text("first_name"),
        lastName: text("last_name"),
        dateOfBirth: field.required("date_of_birth", option(Data.Decode.day)),
        email: text("email"),
        phoneNumber: text("phone_number"),
        address: text("address"),
        city: text("city"),
        postalCode: text("postal_code"),
        language: text("language"),
      },
      changedAt: field.required("changed_at", date),
      changedBy: field.required("changed_by", option(Uuid.decode)),
      changeSource: field.required("change_source", option(string)),
      changedByName: field.required("changed_by_name", option(string)),
    }
  })

  let reminder = object(field => {
    id: field.required("id", Uuid.decode),
    kind: field.required("kind", string),
    channel: field.required("channel", string),
    recipient: field.required("recipient", option(string)),
    remindedByName: field.required("reminded_by_name", string),
    remindedAt: field.required("reminded_at", date),
  })

  let occupation = object(field => {
    id: field.required("id", Uuid.decode),
    companyName: field.required("company_name", option(string)),
    position: field.required("position", option(string)),
    source: field.required("source", string),
    createdAt: field.required("created_at", date),
    start: field.required("start", string),
    end: field.required("end", option(string)),
  })
}

module Encode = {
  open! Json.Encode

  let strOption = str => {
    if str == "" {
      null
    } else {
      string(str)
    }
  }

  let newMember = (newMember: newMember) =>
    object([
      (
        "member_number",
        option(int)(newMember.memberNumber->Option.flatMap(s => Int.fromString(s))),
      ),
      ("first_name", strOption(newMember.firstName)),
      ("last_name", strOption(newMember.lastName)),
      ("email", strOption(newMember.email)),
      ("phone_number", strOption(newMember.phoneNumber)),
      // there is no option to set note in Modal dialog
      ("note", null),
      ("date_of_birth", option(Data.Encode.day)(newMember.dateOfBirth)),
      ("address", strOption(newMember.address)),
      ("city", strOption(newMember.city)),
      ("postal_code", strOption(newMember.postalCode)),
      ("language", string(newMember.language)),
    ])

  let edit = (edit: edit) =>
    object([
      ("first_name", strOption(edit.firstName)),
      ("last_name", strOption(edit.lastName)),
      ("date_of_birth", option(Data.Encode.day)(edit.dateOfBirth)),
      ("email", string(edit.email)),
      ("phone_number", strOption(edit.phoneNumber)),
      ("address", strOption(edit.address)),
      ("city", strOption(edit.city)),
      ("postal_code", strOption(edit.postalCode)),
      ("language", string(edit.language)),
    ])

  let newWorkplaceMember = (newWorkplaceMember: newWorkplaceMember) =>
    object([("member_id", string(newWorkplaceMember.memberId))])

  let newOccupation = (newOccupation: newOccupation) =>
    object([
      ("company_name", string(newOccupation.companyName)),
      ("position", string(newOccupation.position)),
      ("source", string(newOccupation.source)),
    ])

  let dict = (encoder, d) => JSON.Encode.object(Dict.mapValues(d, v => encoder(v)))

  // `extra`: more fields of the request, e.g. the missing dues email's `qr_png`
  let emailInfo = (~extra=[], emailInfo: emailInfo) =>
    object(
      [
        ("body", string(emailInfo.body)),
        ("subject", string(emailInfo.subject)),
        ("variables", dict(string, emailInfo.variables)),
      ]->Array.concat(extra),
    )
}
