// Every text of the members panel. Shared components have theirs in SharedTexts.

type pages = {
  dashboard: string,
  personalInfo: string,
  membershipDues: string,
  newsletters: string,
  jobHistory: string,
  notFound: string,
}

type dashboard = {
  // The member's first name, none while loading or when the record has none
  hello: option<string> => string,
  // "You have" / "no missing dues" on two lines, the second in bold
  noMissingDuesBefore: string,
  noMissingDues: string,
  // followed by the amount in bold on the next line
  missingDuesOf: string,
  checkPersonalInfo: string,
  // The number of newsletters the member is subscribed to
  subscribedNewsletters: int => string,
  // The company of the member's latest job, which has no end date
  latestJobOngoing: string => string,
  readWiki: string,
  // followed by the support email
  needHelp: string,
}

type dues = {
  introStrong: string,
  introUse: string,
  // followed by the budget link and "."
  introBudget: string,
  budgetLink: string,
  howToPay: string,
  payInstructions: string,
  bankAccount: string,
  variableSymbol: string,
  constantSymbol: string,
  // followed by the fees FAQ link and "."
  amountLink: string,
  feesFaqUrl: string,
  // "... contact the Treasurer at <email> or <email>."
  questions: string,
  or: string,
  qrError: string,
  payMissingQr: string,
  // followed by the amount in bold and "."
  qrScan: string,
  paymentsNotSynced: string,
}

type newsletters = {
  // the member's email, None while it loads
  intro: option<string> => string,
  notLinkedYet: string,
  internalTitle: string,
  publicTitle: string,
  noLists: string,
  // followed by the error
  changeFailed: string,
}

type jobHistory = {
  intro: string,
  add: string,
  edit: string,
  delete: string,
  // the company name
  noJobs: string,
  // end of an ongoing job
  now: string,
  unknownCompany: string,
  company: string,
  position: string,
  nameFromApplication: string,
  start: string,
  end: string,
  endHint: string,
  // month select option for a date known only to the year
  wholeYear: string,
  month: string,
  year: string,
  missingCompany: string,
  invalidStart: string,
  invalidEnd: string,
  endsBeforeStart: string,
  // followed by the error
  saveFailed: string,
  deleteFailed: string,
}

type personalInfo = {
  // "We sent a confirmation link to <email>. Your email changes once you open it."
  confirmationSentTo: string,
  confirmationSentAfter: string,
  cancelFailed: string,
  cancelEmailChange: string,
  emailChangeNote: string,
  emailChangeButton: string,
  edit: string,
  emailConfirmed: string,
  emailLinkExpired: string,
  emailTaken: string,
  emailChangeFailed: string,
}

type fields = {
  membership: string,
  memberNumber: string,
  memberId: string,
  personalInformation: string,
  firstName: string,
  lastName: string,
  dateOfBirth: string,
  contacts: string,
  email: string,
  phoneNumber: string,
  language: string,
  address: string,
  city: string,
  postalCode: string,
}

type t = {
  appTitle: string,
  signOut: string,
  pages: pages,
  notLinked: string,
  dashboard: dashboard,
  dues: dues,
  newsletters: newsletters,
  jobHistory: jobHistory,
  personalInfo: personalInfo,
  fields: fields,
}

let en = {
  appTitle: "Member panel",
  signOut: "Sign Out",
  pages: {
    dashboard: "Dashboard",
    personalInfo: "Personal Information",
    membershipDues: "Membership Dues",
    newsletters: "Newsletters",
    jobHistory: "Job History",
    notFound: "Page not found",
  },
  notLinked: "Your account is not linked to a current union membership.",
  dashboard: {
    hello: name => name->Option.mapOr("Hello!", name => `Hello ${name}!`),
    noMissingDuesBefore: "You have",
    noMissingDues: "no missing dues",
    missingDuesOf: "You are missing dues of",
    checkPersonalInfo: "Check that your personal information is correct",
    subscribedNewsletters: n =>
      `You are subscribed to ${Int.toString(n)} ${n == 1
          ? "newsletter"
          : "newsletters"}. Do you want to review them?`,
    latestJobOngoing: company =>
      `Is your latest employment with ${company} still ongoing? If not, you can add your current job.`,
    readWiki: "Learn more about our union by reading our wiki",
    needHelp: "Do you need help with something? Contact us at ",
  },
  dues: {
    // Wording from the welcome email (melon-head/raw/welcome_email_en.mjml)
    introStrong: "Dues are a way to keep unions independent, well-organized, and therefore strong.",
    introUse: " We use the dues to pay our organizers and lawyers.",
    introBudget: " See how we spend them in our ",
    budgetLink: "budget",
    howToPay: "How to pay your dues",
    payInstructions: "Please send your dues to the union's bank account by the 20th of each month. We recommend setting up a standing order.",
    bankAccount: "Bank account: ",
    variableSymbol: "Variable symbol: ",
    constantSymbol: "Constant symbol: ",
    amountLink: "The amount to pay is described in this link: ",
    feesFaqUrl: "https://ictunion.cz/en/faq/#09-union-fees",
    questions: "If you have any questions about the dues, contact the Treasurer at ",
    or: " or ",
    qrError: "The QR code for missing dues could not be loaded: ",
    payMissingQr: "QR code to pay missing dues",
    qrScan: "Scan it in your banking app. It fills in the account, symbols and the missing amount: ",
    paymentsNotSynced: "Your payments are not available yet. They show up here the day after your account is linked to your membership.",
  },
  newsletters: {
    intro: email =>
      email->Option.mapOr("Choose which union newsletters you get by email.", email =>
        `Choose which union newsletters you get by email to your inbox ${email}.`
      ),
    notLinkedYet: "Your newsletter settings are not available yet. They show up here once your account is linked to your membership.",
    internalTitle: "Internal newsletters",
    publicTitle: "Public newsletters",
    noLists: "There are no newsletters to subscribe to.",
    changeFailed: "The change could not be saved: ",
  },
  jobHistory: {
    intro: "Where you have worked. The job from your application is listed already; fix its dates and add your other jobs.",
    add: "Add job",
    edit: "Edit",
    delete: "Delete",
    noJobs: "No jobs yet.",
    now: "now",
    unknownCompany: "[unknown company]",
    company: "Company",
    position: "Position",
    nameFromApplication: "The company name from your application can't be changed.",
    start: "Start",
    end: "End",
    endHint: "Leave the year empty if you still work there.",
    wholeYear: "Month unknown",
    month: "Month",
    year: "Year",
    missingCompany: "Enter the company name.",
    invalidStart: "Enter the start year, like 2024.",
    invalidEnd: "Enter the end year, like 2024, or leave it empty.",
    endsBeforeStart: "The end can't be before the start.",
    saveFailed: "The job could not be saved: ",
    deleteFailed: "The job could not be deleted: ",
  },
  personalInfo: {
    confirmationSentTo: "We sent a confirmation link to ",
    confirmationSentAfter: ". Your email changes once you open it.",
    cancelFailed: "The change could not be cancelled: ",
    cancelEmailChange: "Cancel email change",
    emailChangeNote: "? We send a confirmation link to the new address. Until you open it, we keep using the current one.",
    emailChangeButton: "Save and send confirmation",
    edit: "Edit",
    emailConfirmed: "Your new email address is confirmed and saved.",
    emailLinkExpired: "The confirmation link has expired or was already used. Change the email again to get a new one.",
    emailTaken: "The new email address is already used by another account. Nothing was changed.",
    emailChangeFailed: "The email could not be changed right now. Try the link again later.",
  },
  fields: {
    membership: "Membership",
    memberNumber: "Member Number",
    memberId: "Member ID",
    personalInformation: "Personal Information",
    firstName: "First Name",
    lastName: "Last Name",
    dateOfBirth: "Date of Birth",
    contacts: "Contacts",
    email: "Email",
    phoneNumber: "Phone Number",
    language: "Language",
    address: "Address",
    city: "City",
    postalCode: "Postal Code",
  },
}

// Informal "ty", like the Czech welcome email (melon-head/raw/welcome_email_cs.mjml)
let cs = {
  appTitle: "Členský panel",
  signOut: "Odhlásit se",
  pages: {
    dashboard: "Přehled",
    personalInfo: "Osobní údaje",
    membershipDues: "Členské příspěvky",
    newsletters: "Newslettery",
    jobHistory: "Moje práce",
    notFound: "Stránka nenalezena",
  },
  notLinked: "Tvůj účet není propojený s aktuálním členstvím v odborech.",
  dashboard: {
    hello: name => name->Option.mapOr("Ahoj!", name => `Ahoj ${name}!`),
    noMissingDuesBefore: "Neevidujeme",
    noMissingDues: "žádné chybějící platby",
    missingDuesOf: "Dlužíš na příspěvcích",
    checkPersonalInfo: "Zkontroluj, že máš správně osobní údaje",
    subscribedNewsletters: n =>
      `Odebíráš ${Int.toString(n)} ${switch n {
        | 1 => "newsletter"
        | 2 | 3 | 4 => "newslettery"
        | _ => "newsletterů"
        }}. Chceš je zkontrolovat?`,
    latestJobOngoing: company =>
      `Pracuješ pořád v ${company}? Pokud ne, tak přidej aktuální práci.`,
    readWiki: "Zjisti víc o naší odborové organizaci na naší wiki",
    needHelp: "Potřebuješ s něčím pomoct? Napiš nám na ",
  },
  dues: {
    introStrong: "Příspěvky jsou způsob, jak mít odbory nezávislé a dobře organizované, a tedy silné.",
    introUse: " Z příspěvků platíme naše organizátory*ky a právníky*čky.",
    introBudget: " Jak je používáme, uvidíš v našem ",
    budgetLink: "rozpočtu",
    howToPay: "Jak platit příspěvky",
    payInstructions: "Příspěvky posílej na bankovní účet odborové organizace vždy do 20. dne v měsíci. Doporučujeme nastavit trvalý příkaz.",
    bankAccount: "Bankovní účet: ",
    variableSymbol: "Variabilní symbol: ",
    constantSymbol: "Konstantní symbol: ",
    amountLink: "Kolik platit, se dozvíš na tomto odkazu: ",
    feesFaqUrl: "https://ictunion.cz/cs/caste-dotazy/#09-union-fees",
    questions: "Pokud máš k příspěvkům otázky, napiš pokladníkovi*ci na ",
    or: " nebo ",
    qrError: "QR kód k zaplacení dlužných příspěvků se nepodařilo načíst: ",
    payMissingQr: "QR kód k zaplacení dlužných příspěvků",
    qrScan: "Naskenuj ho v bankovní aplikaci. Vyplní účet, symboly i dlužnou částku: ",
    paymentsNotSynced: "Tvoje platby tu zatím nejsou. Objeví se den po tom, co se tvůj účet propojí s členstvím.",
  },
  newsletters: {
    intro: email =>
      email->Option.mapOr(
        "Vyber si, které odborové newslettery ti budou chodit e-mailem.",
        email =>
          `Vyber si, které odborové newslettery ti budou chodit e-mailem do schránky ${email}.`,
      ),
    notLinkedYet: "Nastavení newsletterů tu zatím není. Objeví se, až se tvůj účet propojí s členstvím.",
    internalTitle: "Interní newslettery",
    publicTitle: "Veřejné newslettery",
    noLists: "Nejsou tu žádné newslettery k odběru.",
    changeFailed: "Změnu se nepodařilo uložit: ",
  },
  jobHistory: {
    intro: "Kde jsi pracoval*a. Zaměstnání z tvé přihlášky už tu je; oprav mu data a přidej svoje další zaměstnání.",
    add: "Přidat práci",
    edit: "Upravit",
    delete: "Smazat",
    noJobs: "Zatím tu není žádné zaměstnání.",
    now: "dosud",
    unknownCompany: "[neznámá firma]",
    company: "Firma",
    position: "Pozice",
    nameFromApplication: "Název firmy z přihlášky nejde změnit.",
    start: "Od",
    end: "Do",
    endHint: "Pokud tam pořád pracuješ, nech rok prázdný.",
    wholeYear: "Měsíc nevím",
    month: "Měsíc",
    year: "Rok",
    missingCompany: "Vyplň název firmy.",
    invalidStart: "Vyplň rok začátku, třeba 2024.",
    invalidEnd: "Vyplň rok konce, třeba 2024, nebo ho nech prázdný.",
    endsBeforeStart: "Konec nemůže být před začátkem.",
    saveFailed: "Zaměstnání se nepodařilo uložit: ",
    deleteFailed: "Zaměstnání se nepodařilo smazat: ",
  },
  personalInfo: {
    confirmationSentTo: "Na adresu ",
    confirmationSentAfter: " jsme poslali potvrzovací odkaz. E-mail se změní, až ho otevřeš.",
    cancelFailed: "Změnu se nepodařilo zrušit: ",
    cancelEmailChange: "Zrušit změnu e-mailu",
    // Follows "Změnit e-mail z <old> na <new>"
    emailChangeNote: "? Na novou adresu pošleme potvrzovací odkaz. Dokud ho neotevřeš, používáme dál tu současnou.",
    emailChangeButton: "Uložit a poslat potvrzení",
    edit: "Upravit",
    emailConfirmed: "Nová e-mailová adresa je potvrzená a uložená.",
    emailLinkExpired: "Potvrzovací odkaz vypršel nebo už byl použitý. Změň e-mail znovu a přijde ti nový.",
    emailTaken: "Nová e-mailová adresa už patří jinému účtu. Nic se nezměnilo.",
    emailChangeFailed: "E-mail teď nejde změnit. Zkus odkaz později znovu.",
  },
  fields: {
    membership: "Členství",
    memberNumber: "Členské číslo",
    memberId: "ID člena",
    personalInformation: "Osobní údaje",
    firstName: "Jméno",
    lastName: "Příjmení",
    dateOfBirth: "Datum narození",
    contacts: "Kontakty",
    email: "E-mail",
    phoneNumber: "Telefon",
    language: "Jazyk",
    address: "Adresa",
    city: "Město",
    postalCode: "PSČ",
  },
}

let use = () =>
  switch I18n.useLang() {
  | En => en
  | Cs => cs
  }
