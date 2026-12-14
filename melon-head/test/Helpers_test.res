open Vitest

@module("react-dom/server")
external renderToStaticMarkup: React.element => string = "renderToStaticMarkup"

// Visible text of an element, markup stripped.
let text = el => el->renderToStaticMarkup->String.replaceRegExp(/<[^>]*>/g, "")

describe("MemberSummaryTable.viewPaddedNumber", () => {
  test("pads to 7 digits", t => {
    t->expect(MemberSummaryTable.viewPaddedNumber(42, ())->text)->Expect.toBe("0000042")
    t->expect(MemberSummaryTable.viewPaddedNumber(1234567, ())->text)->Expect.toBe("1234567")
  })

  test("does not cut numbers longer than 7 digits", t => {
    t->expect(MemberSummaryTable.viewPaddedNumber(12345678, ())->text)->Expect.toBe("12345678")
  })

  test("marks representatives with a star", t => {
    let view = isRepresentative =>
      MemberSummaryTable.viewPaddedNumber(42, ~isRepresentative, ())->text
    t->expect(view(Some(true)))->Expect.toBe("0000042 ★")
    t->expect(view(Some(false)))->Expect.toBe("0000042")
    t->expect(view(None))->Expect.toBe("0000042")
  })
})

describe("YearMonthFilter.fromSearch", () => {
  let parse = search => YearMonthFilter.fromSearch(~search, ~currentYear=2026)

  test("reads year and month", t => {
    t->expect(parse("year=2024&month=3"))->Expect.toEqual((2024, Some(3)))
  })

  test("defaults to the current year and all months", t => {
    t->expect(parse(""))->Expect.toEqual((2026, None))
    t->expect(parse("month=all"))->Expect.toEqual((2026, None))
  })

  test("refuses years outside firstYear..currentYear", t => {
    t->expect(parse("year=2019"))->Expect.toEqual((2026, None))
    t->expect(parse("year=2027"))->Expect.toEqual((2026, None))
    t->expect(parse("year=2020"))->Expect.toEqual((2020, None))
  })

  test("refuses months outside 1..12", t => {
    t->expect(parse("month=0"))->Expect.toEqual((2026, None))
    t->expect(parse("month=13"))->Expect.toEqual((2026, None))
    t->expect(parse("month=x"))->Expect.toEqual((2026, None))
    t->expect(parse("month=12"))->Expect.toEqual((2026, Some(12)))
  })

  test("does not mix up keys that share a prefix", t => {
    t->expect(parse("yearly=2024&year=2023"))->Expect.toEqual((2023, None))
  })
})

describe("Data.Day", () => {
  test("round-trips a calendar day without a timezone shift", t => {
    t->expect(Data.Day.fromString("2026-01-31")->Data.Day.toString)->Expect.toBe("2026-01-31")
    t->expect(Data.Day.fromString("2026-01-31")->Date.getDate)->Expect.toBe(31)
  })
})

describe("OfficeData", () => {
  test("every title round-trips through its API text", t => {
    OfficeData.allTitles->Array.forEach(
      title =>
        t
        ->expect(title->OfficeData.titleToString->OfficeData.titleFromString)
        ->Expect.toEqual(Some(title)),
    )
    t->expect(OfficeData.titleFromString("Secretary"))->Expect.toEqual(None)
  })

  test("addYears rolls 29 February over to 1 March", t => {
    let d = Data.Day.fromString("2024-02-29")->OfficeData.addYears(1)
    t->expect(d->Data.Day.toString)->Expect.toBe("2025-03-01")
  })
})

describe("PaymentQr.filename", () => {
  test("adds the zero-padded local date", t => {
    t
    ->expect(
      PaymentQr.filename(~memberNumber=42, ~now=Date.makeWithYMD(~year=2026, ~month=0, ~day=5)),
    )
    ->Expect.toBe("qr-42-missing-dues-2026-01-05.png")
  })
})

describe("PaymentQr.spdField", () => {
  let spd = "SPD*1.0*ACC:CZ6508000000001122334455*AM:1200.00*CC:CZK*X-VS:42"

  test("reads a key's value", t => {
    t->expect(PaymentQr.spdField(spd, "AM"))->Expect.toEqual(Some("1200.00"))
    t->expect(PaymentQr.spdField(spd, "CC"))->Expect.toEqual(Some("CZK"))
  })

  test("is None for a missing key", t => {
    t->expect(PaymentQr.spdField(spd, "FRQ"))->Expect.toEqual(None)
  })
})

describe("QrPlatba.localAccount", () => {
  test("turns a Czech IBAN into prefix-account/bank", t => {
    t->expect(QrPlatba.localAccount("CZ6508000000192000145399"))->Expect.toBe("19-2000145399/0800")
  })

  test("leaves out an empty prefix and drops the BIC", t => {
    t
    ->expect(QrPlatba.localAccount("CZ0020100000002802034324+FIOBCZPPXXX"))
    ->Expect.toBe("2802034324/2010")
  })

  test("returns other accounts as they are", t => {
    t
    ->expect(QrPlatba.localAccount("SK3112000000198742637541"))
    ->Expect.toBe("SK3112000000198742637541")
  })
})

describe("PaymentHistory.missingMonths", () => {
  // Four months ago; the previous month is still within its deadline.
  let now = Date.make()
  let joinDate = Date.makeWithYMD(
    ~year=now->Date.getFullYear,
    ~month=now->Date.getMonth - 4,
    ~day=1,
  )
  let yearMonth = monthsAgo => {
    let d = Date.makeWithYMD(
      ~year=now->Date.getFullYear,
      ~month=now->Date.getMonth - monthsAgo,
      ~day=1,
    )
    (d->Date.getFullYear, d->Date.getMonth + 1)
  }

  test("lists the unpaid months past their deadline, oldest first", t => {
    t
    ->expect(
      PaymentHistory.missingMonths(~joinDate, ~leftAt=None, ~paymentsData=RemoteData.Success([])),
    )
    ->Expect.toEqual([yearMonth(4), yearMonth(3), yearMonth(2)])
  })

  test("is empty until the history is loaded", t => {
    t
    ->expect(
      PaymentHistory.missingMonths(~joinDate, ~leftAt=None, ~paymentsData=RemoteData.Loading),
    )
    ->Expect.toEqual([])
  })
})

describe("MemberMissingDuesEmail.viewMonthCount", () => {
  test("uses the English plural", t => {
    t->expect(MemberMissingDuesEmail.viewMonthCount(1, ~isCs=false))->Expect.toBe("1 month")
    t->expect(MemberMissingDuesEmail.viewMonthCount(3, ~isCs=false))->Expect.toBe("3 months")
  })

  test("uses the three Czech forms", t => {
    t->expect(MemberMissingDuesEmail.viewMonthCount(1, ~isCs=true))->Expect.toBe("1 měsíc")
    t->expect(MemberMissingDuesEmail.viewMonthCount(4, ~isCs=true))->Expect.toBe("4 měsíce")
    t->expect(MemberMissingDuesEmail.viewMonthCount(5, ~isCs=true))->Expect.toBe("5 měsíců")
    t->expect(MemberMissingDuesEmail.viewMonthCount(12, ~isCs=true))->Expect.toBe("12 měsíců")
  })
})
