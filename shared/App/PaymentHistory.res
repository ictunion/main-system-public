@module external styles: {..} = "./PaymentHistory/styles.module.scss"

module Intl = {
  type dateTimeFormat

  @new @scope("Intl")
  external makeDateTimeFormat: (Nullable.t<string>, {"month": string}) => dateTimeFormat =
    "DateTimeFormat"

  @send external format: (dateTimeFormat, Date.t) => string = "format"
}

// Month names in the UI's language (I18n.locale), January first
let monthNamesIn = (locale: string) => {
  let formatter = Intl.makeDateTimeFormat(Nullable.make(locale), {"month": "long"})
  Array.fromInitializer(~length=12, month =>
    Intl.format(formatter, Date.makeWithYM(~year=2000, ~month))
  )
}

@get external scrollWidth: Dom.element => int = "scrollWidth"
@set external setScrollLeft: (Dom.element, int) => unit = "scrollLeft"

// Dues are owed from the month onboarding finished, or creation if it never did.
let joinDateOf = (detail: MemberData.detail) =>
  detail.onboardingFinishAt->Option.getOr(detail.createdAt)

let yearOf = (date: Date.t): int => date->Date.getFullYear
let monthOf = (date: Date.t): int => date->Date.getMonth + 1

let findTransactions = (transactions: array<PaymentData.transaction>, ~year, ~month) =>
  transactions->Array.filter(t =>
    t.coveredMonths->Array.some(cm => cm.year == year && cm.month == month)
  )

/* One transaction can cover several months at once (a member catching up
   on arrears). We show the amount only on the most recent of those months
   and point the other rows at it, instead of repeating the same amount on
   every covered row. */
let mostRecentCoveredMonth = (t: PaymentData.transaction): option<PaymentData.coveredMonth> =>
  t.coveredMonths->Array.reduce(None, (acc, cm) =>
    switch acc {
    | None => Some(cm)
    | Some(best) if cm.year > best.year || (cm.year == best.year && cm.month > best.month) =>
      Some(cm)
    | Some(_) as best => best
    }
  )

let viewAmount = (t: PaymentData.transaction) => t.amount ++ " " ++ t.currency

// Decimal places written in an amount string ("150.50" -> 2).
let decimalsOf = (amount: string) =>
  switch amount->String.indexOf(".") {
  | -1 => 0
  | i => amount->String.length - i - 1
  }

/* Several transactions can land on the same month, so they are summed per
   currency (50 + 150 + 100 + 40 shows as 340), keeping the precision the
   bank sent. If any amount isn't a plain number, the raw amounts are listed
   instead of guessing. */
let viewAmounts = (ts: array<PaymentData.transaction>) =>
  switch ts {
  | [t] => viewAmount(t)
  | _ if ts->Array.some(t => t.amount->Float.fromString->Option.isNone) =>
    ts->Array.map(viewAmount)->Array.joinUnsafe(" + ")
  | _ =>
    ts
    ->Array.reduce([], (acc, t) =>
      acc->Array.includes(t.currency) ? acc : acc->Array.concat([t.currency])
    )
    ->Array.map(currency => {
      let inCurrency = ts->Array.filter(t => t.currency == currency)
      let total =
        inCurrency->Array.reduce(0.0, (sum, t) =>
          sum +. t.amount->Float.fromString->Option.getOr(0.0)
        )
      let decimals = inCurrency->Array.reduce(0, (d, t) => max(d, decimalsOf(t.amount)))
      total->Float.toFixed(~digits=decimals) ++ " " ++ currency
    })
    ->Array.joinUnsafe(" + ")
  }

/* A member owes dues starting the month they joined, and a given month's
   due is paid the month after it (a payment landing in September covers
   August), with that whole following month as the deadline -- September is
   payable until the end of October. So the previous calendar month (Due),
   the current one, and anything after it (Future) are not yet missing. A real
   transaction match always wins over both of those, though, in case a
   member paid ahead. */
type cellStatus =
  | NotMember
  | Future
  | Due
  | Paid(string)
  | Waived
  | PaidElsewhere(PaymentData.coveredMonth)
  | Missing
  | LoadingCell

let cellStatus = (
  ~year,
  ~month,
  ~joinYear,
  ~joinMonth,
  ~currentYear,
  ~currentMonth,
  ~leftYearMonth: option<(int, int)>,
  ~paymentsData: Api.webData<array<PaymentData.transaction>>,
) => {
  let matches = switch paymentsData {
  | Success(transactions) => findTransactions(transactions, ~year, ~month)
  | Idle
  | Loading
  | Failure(_) => []
  }

  /* Transactions whose amount is shown on this month; the rest of the
   matches cover it but show their amount on a later month. */
  let (waivedHere, paidHere) =
    matches
    ->Array.filter(t =>
      switch mostRecentCoveredMonth(t) {
      | Some(recent) => recent.year == year && recent.month == month
      | None => true
      }
    )
    ->Array.partition(t => t.amount == "Waived")

  // Oldest month still inside its payment window: the previous calendar month.
  let (graceYear, graceMonth) =
    currentMonth == 1 ? (currentYear - 1, 12) : (currentYear, currentMonth - 1)

  switch (paidHere, waivedHere, matches->Array.get(0)->Option.flatMap(mostRecentCoveredMonth)) {
  | ([], [], Some(recent)) => PaidElsewhere(recent)
  | ([], _, _) if waivedHere->Array.length > 0 => Waived
  | (_, _, _) if paidHere->Array.length > 0 => Paid(viewAmounts(paidHere))
  | _ =>
    let afterLeaving = switch leftYearMonth {
    | Some((leftYear, leftMonth)) => year > leftYear || (year == leftYear && month >= leftMonth)
    | None => false
    }

    if year < joinYear || year == joinYear && month < joinMonth || afterLeaving {
      NotMember
    } else if year > graceYear || (year == graceYear && month >= graceMonth) {
      year == graceYear && month == graceMonth ? Due : Future
    } else {
      switch paymentsData {
      | Loading => LoadingCell
      | Success(_)
      | Idle
      | Failure(_) =>
        Missing
      }
    }
  }
}

let viewCellStatus = (status: cellStatus, ~texts: SharedTexts.payments, ~monthNames) =>
  switch status {
  | NotMember => <span className={styles["notDue"]}> {React.string(texts.notMember)} </span>
  | Future => <span className={styles["notDue"]}> {React.string(texts.future)} </span>
  | Due => <span className={styles["notDue"]}> {React.string(texts.due)} </span>
  | Paid(amount) => <span className={styles["paid"]}> {React.string(amount)} </span>
  | Waived => <span className={styles["notDue"]}> {React.string(texts.waived)} </span>
  | PaidElsewhere(recent) =>
    let monthName = monthNames->Array.get(recent.month - 1)->Option.getOr("")
    <span className={styles["paid"]}>
      {React.string(texts.paidIn(~monthName, ~month=recent.month, ~year=recent.year))}
    </span>
  | Missing => <span className={styles["missing"]}> {React.string(texts.missing)} </span>
  | LoadingCell => <span> {React.string("...")} </span>
  }

/* Year and month (1-12) of every month since joining that reads as Missing in
   the payment history, oldest first. Only a loaded history counts: while
   loading, or after a failure, there is nothing to say the member owes anything. */
let missingMonths = (
  ~joinDate: Date.t,
  ~leftAt: option<Date.t>,
  ~paymentsData: Api.webData<array<PaymentData.transaction>>,
) =>
  switch paymentsData {
  | Success(_) =>
    let joinYear = yearOf(joinDate)
    let joinMonth = monthOf(joinDate)
    let now = Date.make()
    let currentYear = now->yearOf
    let currentMonth = now->monthOf
    let leftYearMonth = leftAt->Option.map(d => (yearOf(d), monthOf(d)))

    Array.fromInitializer(~length=max(currentYear - joinYear + 1, 1), i =>
      joinYear + i
    )->Array.flatMap(year =>
      Array.fromInitializer(~length=12, i => i + 1)->Array.filterMap(month =>
        switch cellStatus(
          ~year,
          ~month,
          ~joinYear,
          ~joinMonth,
          ~currentYear,
          ~currentMonth,
          ~leftYearMonth,
          ~paymentsData,
        ) {
        | Missing => Some((year, month))
        | _ => None
        }
      )
    )
  | Idle
  | Loading
  | Failure(_) => []
  }

// True when any month since joining reads as Missing, see `missingMonths`.
let hasMissingMonth = (~joinDate, ~leftAt, ~paymentsData) =>
  missingMonths(~joinDate, ~leftAt, ~paymentsData)->Array.length > 0

/* Month-by-month dues grid for one member, from the month they joined
 (`joinDate`) to now. Months from `leftAt` on read as NOT MEMBER. */
@react.component
let make = (
  ~paymentsData: Api.webData<array<PaymentData.transaction>>,
  ~joinDate: Date.t,
  ~leftAt: option<Date.t>,
) => {
  let texts = SharedTexts.use().payments
  let locale = I18n.locale(I18n.useLang())
  let monthNames = React.useMemo1(() => monthNamesIn(locale), [locale])
  let joinYear = yearOf(joinDate)
  let joinMonth = monthOf(joinDate)
  let now = Date.make()
  let currentYear = now->yearOf
  let currentMonth = now->monthOf
  let leftYearMonth = leftAt->Option.map(d => (yearOf(d), monthOf(d)))

  let years = Array.fromInitializer(~length=max(currentYear - joinYear + 1, 1), i => joinYear + i)

  let statusOf = (~year, ~month) =>
    cellStatus(
      ~year,
      ~month,
      ~joinYear,
      ~joinMonth,
      ~currentYear,
      ~currentMonth,
      ~leftYearMonth,
      ~paymentsData,
    )

  let yearHandlers = Tabbed.make(currentYear)

  /* The wide grid lists years oldest to newest, so keep it scrolled to the
     right edge where the current year is. Re-run when the data arrives,
     since filled-in cells can widen the columns. */
  let wideRef = React.useRef(Nullable.null)
  React.useEffect1(() => {
    wideRef.current->Nullable.toOption->Option.forEach(el => el->setScrollLeft(el->scrollWidth))
    None
  }, [paymentsData])

  <div className={styles["payments"]}>
    {switch paymentsData {
    | Failure(err) => <Message.Error> {React.string(err->Api.showError)} </Message.Error>
    | _ => React.null
    }}

    /* Narrow screens: one year at a time, picked by tab. */
    <div className={styles["paymentsNarrow"]}>
      <Tabbed.Tabs>
        {years
        ->Array.map(year =>
          <Tabbed.Tab key={year->Int.toString} value=year handlers=yearHandlers>
            {React.string(year->Int.toString)}
          </Tabbed.Tab>
        )
        ->React.array}
      </Tabbed.Tabs>
      {years
      ->Array.map(year =>
        <Tabbed.Content key={year->Int.toString} tab=year handlers=yearHandlers>
          <table className={styles["paymentsTable"]}>
            <tbody>
              {monthNames
              ->Array.mapWithIndex((name, index) =>
                <tr key={index->Int.toString}>
                  <td> {React.string(name)} </td>
                  <td>
                    {viewCellStatus(statusOf(~year, ~month=index + 1), ~texts, ~monthNames)}
                  </td>
                </tr>
              )
              ->React.array}
            </tbody>
          </table>
        </Tabbed.Content>
      )
      ->React.array}
    </div>

    /* Wide screens: every year side by side, scrolling horizontally. */
    <div className={styles["paymentsWide"]} ref={ReactDOM.Ref.domRef(wideRef)}>
      <table className={styles["paymentsGrid"]}>
        <thead>
          <tr>
            <th />
            {years
            ->Array.map(year =>
              <th key={year->Int.toString}> {React.string(year->Int.toString)} </th>
            )
            ->React.array}
          </tr>
        </thead>
        <tbody>
          {monthNames
          ->Array.mapWithIndex((name, index) =>
            <tr key={index->Int.toString}>
              <td> {React.string(name)} </td>
              {years
              ->Array.map(year =>
                <td key={year->Int.toString}>
                  {viewCellStatus(statusOf(~year, ~month=index + 1), ~texts, ~monthNames)}
                </td>
              )
              ->React.array}
            </tr>
          )
          ->React.array}
        </tbody>
      </table>
    </div>
  </div>
}
