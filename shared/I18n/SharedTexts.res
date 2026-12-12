/* Texts of the shared components the members panel shows. Melon Head stays in
 English: it never provides another language, so it always gets `en`. */

type editForm = {
  invalidEmail: string,
  pickLanguage: string,
  futureDateOfBirth: string,
  // "Change the email from <old> to <new>" around the two addresses
  changeEmailFrom: string,
  changeEmailTo: string,
  back: string,
  cancel: string,
  save: string,
}

type languages = {
  unknown: string,
  czech: string,
  english: string,
}

type payments = {
  notMember: string,
  future: string,
  due: string,
  waived: string,
  // The month a payment shows its amount on: its name in the UI's language, its number (1–12), the year
  paidIn: (~monthName: string, ~month: int, ~year: int) => string,
  missing: string,
}

type t = {
  editForm: editForm,
  languages: languages,
  dataGridError: string,
  payments: payments,
}

let en = {
  editForm: {
    invalidEmail: "Enter a valid email address.",
    pickLanguage: "Pick Czech or English as the language.",
    futureDateOfBirth: "Date of birth can't be in the future.",
    changeEmailFrom: "Change the email from ",
    changeEmailTo: " to ",
    back: "Back",
    cancel: "Cancel",
    save: "Save",
  },
  languages: {
    unknown: "[unknown]",
    czech: "Czech",
    english: "English",
  },
  dataGridError: "[error]",
  payments: {
    notMember: "NOT MEMBER",
    future: "FUTURE",
    due: "DUE",
    waived: "Waived",
    paidIn: (~monthName, ~month as _, ~year) => `Paid in ${monthName} ${year->Int.toString}`,
    missing: "MISSING",
  },
}

let cs = {
  editForm: {
    invalidEmail: "Zadej platnou e-mailovou adresu.",
    pickLanguage: "Vyber jako jazyk češtinu nebo angličtinu.",
    futureDateOfBirth: "Datum narození nemůže být v budoucnosti.",
    changeEmailFrom: "Změnit e-mail z ",
    changeEmailTo: " na ",
    back: "Zpět",
    cancel: "Zrušit",
    save: "Uložit",
  },
  languages: {
    unknown: "[neznámý]",
    czech: "Čeština",
    english: "Angličtina",
  },
  dataGridError: "[chyba]",
  payments: {
    notMember: "NEBYL ČLEN*KA",
    future: "BUDOUCÍ",
    due: "SPLATNÉ",
    waived: "Prominuto",
    paidIn: (~monthName as _, ~month, ~year) =>
      `Zaplaceno ${month->Int.toString->String.padStart(2, "0")}/${year->Int.toString}`,
    missing: "CHYBÍ",
  },
}

let use = () =>
  switch I18n.useLang() {
  | En => en
  | Cs => cs
  }
