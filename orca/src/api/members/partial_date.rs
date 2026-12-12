use chrono::{Months, NaiveDate};
use serde::{Deserialize, Deserializer};

/// A year (`"2026"`) or a month (`"2026-05"`), as members remember when a job
/// started or ended. Stored as the first day of the period plus its precision
/// (`occupations.start_on` / `start_precision`, V40).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct PartialDate {
    first_day: NaiveDate,
    is_year: bool,
}

impl PartialDate {
    pub fn parse(val: &str) -> Option<Self> {
        let digits = |s: &str, len: usize| s.len() == len && s.bytes().all(|b| b.is_ascii_digit());
        let (year, month) = match val.split_once('-') {
            None if digits(val, 4) => (val, None),
            Some((year, month)) if digits(year, 4) && digits(month, 2) => (year, Some(month)),
            _ => return None,
        };
        let year = year.parse().ok()?;
        let first_day = NaiveDate::from_ymd_opt(year, month.map_or(Ok(1), str::parse).ok()?, 1)?;
        Some(Self {
            first_day,
            is_year: month.is_none(),
        })
    }

    pub fn first_day(self) -> NaiveDate {
        self.first_day
    }

    /// Value of the `*_precision` column
    pub fn precision(self) -> &'static str {
        if self.is_year { "year" } else { "month" }
    }

    pub fn last_day(self) -> NaiveDate {
        let months = Months::new(if self.is_year { 12 } else { 1 });
        self.first_day
            .checked_add_months(months)
            .and_then(|next| next.pred_opt())
            .expect("4-digit years are far inside chrono's range")
    }

    /// An end period overlapping the start period is fine: start 05/2026, end 2026
    pub fn ends_before(end: Self, start: Self) -> bool {
        end.last_day() < start.first_day()
    }
}

impl<'de> Deserialize<'de> for PartialDate {
    fn deserialize<D: Deserializer<'de>>(deserializer: D) -> Result<Self, D::Error> {
        let val = String::deserialize(deserializer)?;
        Self::parse(&val).ok_or_else(|| {
            serde::de::Error::custom(format!("expected YYYY or YYYY-MM, got {val:?}"))
        })
    }
}

#[cfg(test)]
mod tests {
    use super::PartialDate;
    use chrono::NaiveDate;

    fn date(y: i32, m: u32, d: u32) -> NaiveDate {
        NaiveDate::from_ymd_opt(y, m, d).unwrap()
    }

    #[test]
    fn parses_year_and_month() {
        let year = PartialDate::parse("2026").unwrap();
        assert_eq!(year.first_day(), date(2026, 1, 1));
        assert_eq!(year.last_day(), date(2026, 12, 31));
        assert_eq!(year.precision(), "year");

        let month = PartialDate::parse("2024-02").unwrap();
        assert_eq!(month.first_day(), date(2024, 2, 1));
        assert_eq!(month.last_day(), date(2024, 2, 29));
        assert_eq!(month.precision(), "month");

        assert_eq!(
            PartialDate::parse("2026-12").unwrap().last_day(),
            date(2026, 12, 31)
        );
    }

    #[test]
    fn rejects_other_formats() {
        for val in [
            "",
            "26",
            "02026",
            "2026-",
            "2026-5",
            "2026-00",
            "2026-13",
            "2026-05-12",
            "05/2026",
            "+202",
            "2026-+5",
            " 2026",
        ] {
            assert_eq!(PartialDate::parse(val), None, "{val:?}");
        }
    }

    #[test]
    fn end_compares_as_period() {
        let p = |s| PartialDate::parse(s).unwrap();
        assert!(!PartialDate::ends_before(p("2026"), p("2026-05")));
        assert!(!PartialDate::ends_before(p("2026-05"), p("2026")));
        assert!(!PartialDate::ends_before(p("2026-05"), p("2026-05")));
        assert!(PartialDate::ends_before(p("2026-04"), p("2026-05")));
        assert!(PartialDate::ends_before(p("2025"), p("2026-01")));
    }
}
