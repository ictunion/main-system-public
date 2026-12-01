//! `CiviCRM` `APIv4` client for the member sync.
//!
//! Every call is `POST {host}/civicrm/ajax/api4/{Entity}/{action}` with the
//! JSON params form-encoded as `params=<json>`.

use std::fmt;
use std::time::Duration;

use chrono::{DateTime, Utc};
use log::{error, info, warn};
use reqwest::{Client, StatusCode};
use serde_json::{Value, json};
use uuid::Uuid;

use crate::data::{Id, Member, MemberNumber};
use crate::db::DbPool;

mod query;

/// Orca's side of one member, as the sync needs it (`docs/civicrm-plan.md`, Step 3).
#[derive(Debug, sqlx::FromRow)]
#[allow(
    dead_code,
    reason = "read by the sync, Steps 5-6 of docs/civicrm-plan.md"
)]
pub(crate) struct SyncMember {
    pub(crate) member_number: MemberNumber,
    pub(crate) first_name: Option<String>,
    pub(crate) last_name: Option<String>,
    pub(crate) email: String,
    pub(crate) phone_number: Option<String>,
    pub(crate) city: Option<String>,
    pub(crate) left_at: Option<DateTime<Utc>>,
    /// All the member's workplaces, ordered by name; the first one is the default employer
    pub(crate) workplace_ids: Vec<Uuid>,
    pub(crate) first_workplace_name: Option<String>,
    /// Trimmed, non-empty `company_name`s of non-deleted occupations, newest first
    pub(crate) company_names: Vec<String>,
    /// `position` of the newest non-deleted occupation
    pub(crate) position: Option<String>,
}

#[derive(Debug, thiserror::Error)]
pub enum Error {
    #[error("civicrm {entity}.{action}: request failed: {source}")]
    Request {
        entity: String,
        action: String,
        source: reqwest::Error,
    },
    #[error("civicrm {entity}.{action}: {status}: {message}")]
    Api {
        entity: String,
        action: String,
        status: StatusCode,
        message: String,
    },
    #[error("civicrm sync: can't load member: {0}")]
    Db(#[from] sqlx::Error),
    #[error("civicrm sync: member {0} not found")]
    MemberNotFound(String),
    #[error("civicrm {entity}.{action}: response has no contact id")]
    MissingId { entity: String, action: String },
    /// Several `CiviCRM` contacts have the member's email; the member is skipped
    /// until someone merges them.
    #[error("member {member_number}: {count} contacts share email {email}, merge them in CiviCRM")]
    DuplicateEmail {
        member_number: String,
        email: String,
        count: usize,
    },
}

#[derive(Clone)]
pub struct CiviCrm {
    client: Client,
    /// Base URL without a trailing slash
    host: String,
    key: String,
}

// Manual impl so the API key never ends up in a log.
impl fmt::Debug for CiviCrm {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("CiviCrm")
            .field("host", &self.host)
            .finish_non_exhaustive()
    }
}

impl CiviCrm {
    /// `None` when the sync isn't configured (`civicrm_host` and `civicrm_api_sync_key`
    /// are always set together, `Config::get` checks it).
    ///
    /// # Panics
    ///
    /// When the HTTP client can't be built (TLS backend failure at startup)
    #[must_use]
    pub fn new(host: Option<&str>, key: Option<&str>) -> Option<Self> {
        let (host, key) = (host?, key?);
        let client = Client::builder()
            .timeout(Duration::from_secs(10))
            .build()
            .expect("civicrm HTTP client");
        Some(Self {
            client,
            host: host.trim_end_matches('/').to_string(),
            key: key.to_string(),
        })
    }

    /// Call `{entity}/{action}` and return its `values`.
    ///
    /// # Errors
    ///
    /// When the request fails, `CiviCRM` answers with a non-success status, or the
    /// response has no `values` array.
    pub async fn call(
        &self,
        entity: &str,
        action: &str,
        params: &Value,
    ) -> Result<Vec<Value>, Error> {
        let request_error = |source| Error::Request {
            entity: entity.to_string(),
            action: action.to_string(),
            source,
        };
        let res = self
            .client
            .post(format!("{}/civicrm/ajax/api4/{entity}/{action}", self.host))
            .header("X-Civi-Auth", format!("Bearer {}", self.key))
            .header("X-Requested-With", "XMLHttpRequest")
            .form(&[("params", params.to_string())])
            .send()
            .await
            .map_err(request_error)?;
        let status = res.status();
        let text = res.text().await.map_err(request_error)?;
        parse_response(status, &text).map_err(|message| Error::Api {
            entity: entity.to_string(),
            action: action.to_string(),
            status,
            message,
        })
    }
}

impl CiviCrm {
    /// The member's `CiviCRM` contact id, `None` when there is none yet (Step 5).
    ///
    /// Looks up by member number first, then by email (any of the contact's emails,
    /// trashed contacts excluded). Never uses `APIv4` `match`: it ANDs several fields
    /// and silently creates a duplicate on 2+ hits.
    ///
    /// # Errors
    ///
    /// [`Error::DuplicateEmail`] when the email belongs to several contacts, or a
    /// failed call.
    pub(crate) async fn find_contact_id(&self, member: &SyncMember) -> Result<Option<i64>, Error> {
        if let Some(id) = self.contact_id_by_number(member.member_number).await? {
            return Ok(Some(id));
        }

        let by_email = self
            .call(
                "Email",
                "get",
                &json!({
                    "select": ["contact_id"],
                    "where": [
                        ["email", "=", member.email],
                        ["contact_id.is_deleted", "=", false],
                    ],
                    "limit": 10,
                }),
            )
            .await?;
        single_contact_id(&by_email).map_err(|count| Error::DuplicateEmail {
            member_number: member.member_number.to_string(),
            email: member.email.clone(),
            count,
        })
    }

    /// Create or rename the workplace's Organization and return its contact id (Step 5b).
    ///
    /// Keyed by `external_identifier = "workplace:<uuid>"`, so a rename in Orca keeps
    /// the link. `match` on that single unique field is safe: at most one hit.
    ///
    /// # Errors
    ///
    /// A failed call, or a response without the contact id.
    #[allow(
        dead_code,
        reason = "used by the sync, Steps 6 and 8 of docs/civicrm-plan.md"
    )]
    pub(crate) async fn save_workplace(&self, id: Uuid, name: &str) -> Result<i64, Error> {
        let saved = self
            .call(
                "Contact",
                "save",
                &json!({
                    "records": [{
                        "contact_type": "Organization",
                        "external_identifier": workplace_identifier(id),
                        "organization_name": name,
                    }],
                    "match": ["external_identifier"],
                }),
            )
            .await?;
        saved
            .first()
            .and_then(|c| c["id"].as_i64())
            .ok_or_else(|| Error::MissingId {
                entity: "Contact".into(),
                action: "save".into(),
            })
    }
}

impl CiviCrm {
    /// Add `employer_id` and `Union.Company` to `record` unless the contact's current
    /// value is one Orca also has for the member (Step 5c). `contact_id` is the
    /// contact found in Step 5; `None` for a new contact.
    ///
    /// # Errors
    ///
    /// A failed call.
    pub(crate) async fn add_employer_and_company(
        &self,
        member: &SyncMember,
        contact_id: Option<i64>,
        record: &mut serde_json::Map<String, Value>,
    ) -> Result<(), Error> {
        let (current_employer, current_company) = match contact_id {
            Some(id) => {
                let rows = self
                    .call(
                        "Contact",
                        "get",
                        &json!({
                            "select": ["employer_id.external_identifier", "Union.Company"],
                            "where": [["id", "=", id]],
                            "limit": 1,
                        }),
                    )
                    .await?;
                let row = rows.first();
                let field = |key| {
                    row.and_then(|r| r.get(key))
                        .and_then(Value::as_str)
                        .map(str::to_string)
                };
                (
                    field("employer_id.external_identifier"),
                    field("Union.Company"),
                )
            }
            None => (None, None),
        };

        match employer_change(member, current_employer.as_deref()) {
            EmployerChange::Keep => {}
            EmployerChange::Clear => {
                record.insert("employer_id".into(), Value::Null);
            }
            EmployerChange::FirstWorkplace(id, name) => {
                let org_id = self.save_workplace(id, name).await?;
                record.insert("employer_id".into(), org_id.into());
            }
        }
        if let Some(company) = company_change(member, current_company.as_deref()) {
            record.insert("Union.Company".into(), company);
        }
        Ok(())
    }
}

#[derive(Debug, PartialEq)]
enum EmployerChange<'a> {
    /// `CiviCRM`'s employer is one of the member's workplaces
    Keep,
    /// The member has no workplace
    Clear,
    FirstWorkplace(Uuid, &'a str),
}

fn employer_change<'a>(member: &'a SyncMember, current: Option<&str>) -> EmployerChange<'a> {
    if let Some(current) = current
        && member
            .workplace_ids
            .iter()
            .any(|&id| workplace_identifier(id) == current)
    {
        return EmployerChange::Keep;
    }
    match (member.workplace_ids.first(), &member.first_workplace_name) {
        (Some(&id), Some(name)) => EmployerChange::FirstWorkplace(id, name),
        _ => EmployerChange::Clear,
    }
}

/// `None`: keep `CiviCRM`'s company, it's one of the member's. Otherwise the value
/// to send: the newest company, or `null` when the member has none.
fn company_change(member: &SyncMember, current: Option<&str>) -> Option<Value> {
    // Names in Orca are already trimmed; case-insensitive like CiviCRM's MySQL collation
    let current = current.map(|c| c.trim().to_lowercase());
    if let Some(current) = current
        && member
            .company_names
            .iter()
            .any(|name| name.to_lowercase() == current)
    {
        return None;
    }
    Some(member.company_names.first().cloned().into())
}

/// `external_identifier` of a workplace's Organization; the prefix keeps it apart
/// from member numbers, which share the same unique index.
fn workplace_identifier(id: Uuid) -> String {
    format!("workplace:{id}")
}

/// `Former_member` tag's machine name (created by hand in `CiviCRM`)
const FORMER_MEMBER_TAG: &str = "Former_member";

/// What one member's sync did in `CiviCRM`
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum Outcome {
    Created,
    Updated,
    /// Member left: employer cleared and tagged as former member
    MarkedLeft,
    /// Member left and never had a contact; nothing to do
    LeftWithoutContact,
}

impl CiviCrm {
    /// Load the member from the DB and sync them (Steps 3–6b). Entry point for the
    /// ongoing sync (Step 8).
    ///
    /// # Errors
    ///
    /// The member can't be loaded, [`Error::DuplicateEmail`], or a failed call.
    #[allow(
        dead_code,
        reason = "called from the processing queue, Step 8 of docs/civicrm-plan.md"
    )]
    pub(crate) async fn sync_member(
        &self,
        pool: &DbPool,
        member_id: Id<Member>,
    ) -> Result<Outcome, Error> {
        let member = query::list_members(pool, Some(member_id))
            .await?
            .into_iter()
            .next()
            .ok_or_else(|| Error::MemberNotFound(member_id.to_string()))?;
        self.sync(&member).await
    }

    /// Sync one loaded member (Steps 5–6b).
    ///
    /// # Errors
    ///
    /// [`Error::DuplicateEmail`], or a failed call.
    pub(crate) async fn sync(&self, member: &SyncMember) -> Result<Outcome, Error> {
        if member.left_at.is_some() {
            return self.mark_left(member).await;
        }

        let contact_id = self.find_contact_id(member).await?;
        let mut record = contact_record(member);
        self.add_employer_and_company(member, contact_id, &mut record)
            .await?;
        if let Some(id) = contact_id {
            record.insert("id".into(), id.into());
        }
        let saved = self
            .call("Contact", "save", &json!({ "records": [record] }))
            .await?;

        let Some(id) = contact_id else {
            saved
                .first()
                .and_then(|c| c["id"].as_i64())
                .ok_or_else(|| Error::MissingId {
                    entity: "Contact".into(),
                    action: "save".into(),
                })?;
            return Ok(Outcome::Created);
        };
        // Rejoined member: drop the tag (a no-op for everyone else)
        self.call(
            "EntityTag",
            "delete",
            &json!({ "where": former_member_tag_where(id) }),
        )
        .await?;
        Ok(Outcome::Updated)
    }

    /// Step 6b: clear the employer and add the `Former_member` tag. A former member
    /// is only looked up by member number and never created.
    async fn mark_left(&self, member: &SyncMember) -> Result<Outcome, Error> {
        let Some(id) = self.contact_id_by_number(member.member_number).await? else {
            return Ok(Outcome::LeftWithoutContact);
        };
        self.call(
            "Contact",
            "save",
            &json!({ "records": [{ "id": id, "employer_id": null }] }),
        )
        .await?;

        // get + create instead of `match`: it's unverified whether `match` resolves
        // `tag_id:name`, and a duplicate tag row would be the result if not.
        let tagged = self
            .call(
                "EntityTag",
                "get",
                &json!({ "select": ["id"], "where": former_member_tag_where(id), "limit": 1 }),
            )
            .await?;
        if tagged.is_empty() {
            self.call(
                "EntityTag",
                "create",
                &json!({ "values": {
                    "entity_table": "civicrm_contact",
                    "entity_id": id,
                    "tag_id:name": FORMER_MEMBER_TAG,
                }}),
            )
            .await?;
        }
        Ok(Outcome::MarkedLeft)
    }

    /// Contact with this member number in `external_identifier`
    async fn contact_id_by_number(
        &self,
        member_number: MemberNumber,
    ) -> Result<Option<i64>, Error> {
        let found = self
            .call(
                "Contact",
                "get",
                &json!({
                    "select": ["id"],
                    "where": [["external_identifier", "=", member_number.to_string()]],
                    "limit": 1,
                }),
            )
            .await?;
        Ok(found.first().and_then(|c| c["id"].as_i64()))
    }
}

/// Counts of one backfill run (Step 7)
#[derive(Debug, Default)]
pub struct Summary {
    pub created: usize,
    pub updated: usize,
    /// Email shared by several contacts; merge them in `CiviCRM` and re-run
    pub skipped: usize,
    pub failed: usize,
}

impl CiviCrm {
    /// Sync all current members, or only those with the given member numbers,
    /// one after another (Step 7). One member failing never stops the run.
    ///
    /// # Errors
    ///
    /// Only when the members can't be loaded from the DB.
    pub(crate) async fn backfill(
        &self,
        pool: &DbPool,
        member_numbers: &[i32],
    ) -> Result<Summary, Error> {
        let mut members = query::list_members(pool, None).await?;
        if !member_numbers.is_empty() {
            members.retain(|m| member_numbers.iter().any(|&n| m.member_number == n.into()));
            for &n in member_numbers {
                if !members.iter().any(|m| m.member_number == n.into()) {
                    warn!("CiviCRM backfill: {n} is not a current member, skipped");
                }
            }
        }
        info!("CiviCRM backfill: syncing {} members", members.len());

        let mut summary = Summary::default();
        for member in &members {
            let number = member.member_number;
            match self.sync(member).await {
                Ok(Outcome::Created) => {
                    summary.created += 1;
                    info!("CiviCRM backfill: member {number} created");
                }
                // Only current members are loaded, so the leaving outcomes can't occur
                Ok(outcome) => {
                    summary.updated += 1;
                    info!("CiviCRM backfill: member {number} {outcome:?}");
                }
                Err(err @ Error::DuplicateEmail { .. }) => {
                    summary.skipped += 1;
                    warn!("CiviCRM backfill: skipped, {err}");
                }
                Err(err) => {
                    summary.failed += 1;
                    error!("CiviCRM backfill: member {number} failed: {err}");
                }
            }
        }
        Ok(summary)
    }
}

fn former_member_tag_where(contact_id: i64) -> Value {
    json!([
        ["entity_table", "=", "civicrm_contact"],
        ["entity_id", "=", contact_id],
        ["tag_id:name", "=", FORMER_MEMBER_TAG],
    ])
}

/// The one distinct `contact_id` in `Email/get` rows, `None` for no rows,
/// otherwise the number of distinct contacts.
fn single_contact_id(emails: &[Value]) -> Result<Option<i64>, usize> {
    let mut ids: Vec<i64> = emails
        .iter()
        .filter_map(|e| e["contact_id"].as_i64())
        .collect();
    ids.sort_unstable();
    ids.dedup();
    match ids[..] {
        [] => Ok(None),
        [id] => Ok(Some(id)),
        _ => Err(ids.len()),
    }
}

/// `values` of a successful response, otherwise the error message to report.
fn parse_response(status: StatusCode, text: &str) -> Result<Vec<Value>, String> {
    let body: Option<Value> = serde_json::from_str(text).ok();
    if status.is_success()
        && let Some(Value::Array(values)) = body.as_ref().and_then(|b| b.get("values"))
    {
        return Ok(values.clone());
    }
    match body.as_ref().and_then(|b| b.get("error_message")) {
        Some(Value::String(message)) => Err(message.clone()),
        // Not CiviCRM's JSON (proxy error page, login redirect, …): show the start of it
        _ => Err(text.chars().take(256).collect()),
    }
}

/// The member's Individual record for `Contact/save` (Step 4), without `id`,
/// `employer_id` and `Union.Company`; Steps 5–5c add those.
///
/// Orca wins, but blank Orca values are left out for names, email, phone and city:
/// sending `null`/`""` there may blank or create empty records in `CiviCRM`.
/// `job_title` is the exception and is cleared (`null`) when Orca has no position.
fn contact_record(member: &SyncMember) -> serde_json::Map<String, Value> {
    let mut record = serde_json::Map::new();
    record.insert("contact_type".into(), "Individual".into());
    record.insert(
        "external_identifier".into(),
        member.member_number.to_string().into(),
    );
    let optional = [
        ("first_name", member.first_name.as_deref()),
        ("last_name", member.last_name.as_deref()),
        ("email_primary.email", Some(member.email.as_str())),
        ("phone_primary.phone", member.phone_number.as_deref()),
        ("address_primary.city", member.city.as_deref()),
    ];
    for (key, value) in optional {
        if let Some(value) = value.map(str::trim).filter(|v| !v.is_empty()) {
            record.insert(key.into(), value.into());
        }
    }
    record.insert(
        "job_title".into(),
        member
            .position
            .as_deref()
            .map(str::trim)
            .filter(|p| !p.is_empty())
            .into(),
    );
    record
}

#[cfg(test)]
mod tests {
    use super::*;

    const WORKPLACE_A: Uuid = Uuid::from_u128(0xa);
    const WORKPLACE_B: Uuid = Uuid::from_u128(0xb);

    fn with_workplaces_and_companies() -> SyncMember {
        SyncMember {
            workplace_ids: vec![WORKPLACE_A, WORKPLACE_B],
            first_workplace_name: Some("Acme".into()),
            company_names: vec!["Newer s.r.o.".into(), "Acme s.r.o.".into()],
            ..member()
        }
    }

    #[test]
    fn employer_kept_when_civicrm_has_any_member_workplace() {
        let member = with_workplaces_and_companies();
        let current = workplace_identifier(WORKPLACE_B);
        assert_eq!(
            employer_change(&member, Some(&current)),
            EmployerChange::Keep
        );
    }

    #[test]
    fn employer_set_to_first_workplace_otherwise() {
        let member = with_workplaces_and_companies();
        let expected = EmployerChange::FirstWorkplace(WORKPLACE_A, "Acme");
        assert_eq!(employer_change(&member, None), expected);
        assert_eq!(employer_change(&member, Some("workplace:other")), expected);
    }

    #[test]
    fn employer_cleared_without_workplace() {
        let current = workplace_identifier(WORKPLACE_A);
        assert_eq!(
            employer_change(&member(), Some(&current)),
            EmployerChange::Clear
        );
    }

    #[test]
    fn company_kept_when_civicrm_has_any_member_company() {
        let member = with_workplaces_and_companies();
        assert_eq!(company_change(&member, Some(" ACME S.R.O. ")), None);
    }

    #[test]
    fn company_set_to_newest_otherwise() {
        let member = with_workplaces_and_companies();
        let newest = Some(json!("Newer s.r.o."));
        assert_eq!(company_change(&member, None), newest);
        assert_eq!(company_change(&member, Some("Other")), newest);
    }

    #[test]
    fn company_cleared_without_occupation() {
        assert_eq!(company_change(&member(), Some("Acme")), Some(Value::Null));
    }

    #[test]
    fn single_contact_id_dedups_emails_of_one_contact() {
        let rows = [json!({"contact_id": 7}), json!({"contact_id": 7})];
        assert_eq!(single_contact_id(&rows), Ok(Some(7)));
    }

    #[test]
    fn single_contact_id_none_without_rows() {
        assert_eq!(single_contact_id(&[]), Ok(None));
    }

    #[test]
    fn single_contact_id_refuses_several_contacts() {
        let rows = [
            json!({"contact_id": 7}),
            json!({"contact_id": 9}),
            json!({"contact_id": 7}),
        ];
        assert_eq!(single_contact_id(&rows), Err(2));
    }

    fn member() -> SyncMember {
        SyncMember {
            member_number: 834.into(),
            first_name: Some("Jan".into()),
            last_name: Some("Novák".into()),
            email: "jan@example.org".into(),
            phone_number: Some("+420 600 000 000".into()),
            city: Some("Brno".into()),
            left_at: None,
            workplace_ids: vec![],
            first_workplace_name: None,
            company_names: vec![],
            position: Some("Developer".into()),
        }
    }

    #[test]
    fn contact_record_maps_all_fields() {
        assert_eq!(
            Value::Object(contact_record(&member())),
            json!({
                "contact_type": "Individual",
                "external_identifier": "834",
                "first_name": "Jan",
                "last_name": "Novák",
                "email_primary.email": "jan@example.org",
                "phone_primary.phone": "+420 600 000 000",
                "address_primary.city": "Brno",
                "job_title": "Developer",
            })
        );
    }

    #[test]
    fn contact_record_leaves_out_blanks_but_clears_job_title() {
        let member = SyncMember {
            first_name: None,
            phone_number: Some("  ".into()),
            city: None,
            position: Some(String::new()),
            ..member()
        };
        assert_eq!(
            Value::Object(contact_record(&member)),
            json!({
                "contact_type": "Individual",
                "external_identifier": "834",
                "last_name": "Novák",
                "email_primary.email": "jan@example.org",
                "job_title": null,
            })
        );
    }

    #[test]
    fn success_returns_values() {
        let values = parse_response(StatusCode::OK, r#"{"values":[{"id":42}],"count":1}"#);
        assert_eq!(values, Ok(vec![json!({"id": 42})]));
    }

    #[test]
    fn error_status_returns_error_message() {
        let res = parse_response(
            StatusCode::BAD_REQUEST,
            r#"{"error_code":0,"error_message":"DB Error: already exists"}"#,
        );
        assert_eq!(res, Err("DB Error: already exists".to_string()));
    }

    #[test]
    fn success_without_values_is_an_error() {
        let res = parse_response(StatusCode::OK, "<html>login</html>");
        assert_eq!(res, Err("<html>login</html>".to_string()));
    }

    #[test]
    fn long_non_json_body_is_truncated() {
        let res = parse_response(StatusCode::BAD_GATEWAY, &"x".repeat(500));
        assert_eq!(res.map_err(|m| m.len()), Err(256));
    }
}
