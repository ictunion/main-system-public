use uuid::Uuid;

use super::partial_date::PartialDate;
use super::{
    MemberDetail, MemberHistoryEntry, MemberOffice, MemberOfficePatch, MemberReminder,
    MemberStatusData, MemberSummary, NewMember, NewMemberOffice, Note, Occupation, SelfOccupation,
    UpdateMember,
};
use crate::api::files::FileInfo;
use crate::data::{FileType, Id, Member, MemberNumber, Office};
use crate::db::DbPool;

pub async fn list_summaries(pool: &DbPool) -> sqlx::Result<Vec<MemberSummary>> {
    sqlx::query_as!(
        MemberSummary,
        r#"
SELECT m.id
    , m.member_number
    , m.first_name
    , m.last_name
    , m.email
    , m.phone_number
    , m.note
    , m.city
    , m.language
    , m.left_at
    , array_agg(o.company_name ORDER BY o.created_at DESC) AS "company_names!: Vec<Option<String>>"
    , m.created_at
    , ARRAY(SELECT mw.workplace_id FROM members_workplaces mw WHERE mw.member_id = m.id) AS "workplace_ids!: Vec<Uuid>"
    , (SELECT bool_or(mw.became_representative_at IS NOT NULL) FROM members_workplaces mw WHERE mw.member_id = m.id) AS "is_representative?"
    , m.sub
FROM members AS m
LEFT JOIN occupations o ON o.member_id = m.id
GROUP BY m.id
    , m.member_number
    , m.first_name
    , m.last_name
    , m.email
    , m.phone_number
    , m.note
    , m.city
    , m.language
    , m.left_at
    , m.created_at
    , m.sub
ORDER BY m.member_number DESC
"#
    )
    .fetch_all(pool)
    .await
}

pub async fn list_past_summaries(pool: &DbPool) -> sqlx::Result<Vec<MemberSummary>> {
    sqlx::query_as!(
        MemberSummary,
        r#"
SELECT m.id AS "id!"
    , m.member_number AS "member_number!"
    , m.first_name
    , m.last_name
    , m.email
    , m.phone_number
    , m.note
    , m.city
    , m.language
    , m.left_at
    , array_agg(o.company_name ORDER BY o.created_at DESC) AS "company_names!: Vec<Option<String>>"
    , m.created_at AS "created_at!"
    , ARRAY(SELECT mw.workplace_id FROM members_workplaces mw WHERE mw.member_id = m.id) AS "workplace_ids!: Vec<Uuid>"
    , (SELECT bool_or(mw.became_representative_at IS NOT NULL) FROM members_workplaces mw WHERE mw.member_id = m.id) AS "is_representative?"
    , m.sub
FROM members_past AS m
LEFT JOIN occupations o ON o.member_id = m.id
GROUP BY m.id
    , m.member_number
    , m.first_name
    , m.last_name
    , m.email
    , m.phone_number
    , m.note
    , m.city
    , m.language
    , m.left_at
    , m.created_at
    , m.sub
ORDER BY m.member_number DESC
"#
    )
    .fetch_all(pool)
    .await
}

pub async fn list_new_summaries(pool: &DbPool) -> sqlx::Result<Vec<MemberSummary>> {
    sqlx::query_as!(
        MemberSummary,
        r#"
SELECT m.id AS "id!"
    , m.member_number AS "member_number!"
    , m.first_name
    , m.last_name
    , m.email
    , m.phone_number
    , m.note
    , m.city
    , m.language
    , m.left_at
    , array_agg(o.company_name ORDER BY o.created_at DESC) AS "company_names!: Vec<Option<String>>"
    , m.created_at AS "created_at!"
    , ARRAY(SELECT mw.workplace_id FROM members_workplaces mw WHERE mw.member_id = m.id) AS "workplace_ids!: Vec<Uuid>"
    , (SELECT bool_or(mw.became_representative_at IS NOT NULL) FROM members_workplaces mw WHERE mw.member_id = m.id) AS "is_representative?"
    , m.sub
FROM members_new AS m
LEFT JOIN occupations o ON o.member_id = m.id
GROUP BY m.id
    , m.member_number
    , m.first_name
    , m.last_name
    , m.email
    , m.phone_number
    , m.note
    , m.city
    , m.language
    , m.left_at
    , m.created_at
    , m.sub
ORDER BY m.member_number DESC
"#
    )
    .fetch_all(pool)
    .await
}

pub async fn list_current_summaries(pool: &DbPool) -> sqlx::Result<Vec<MemberSummary>> {
    sqlx::query_as!(
        MemberSummary,
        r#"
SELECT m.id AS "id!"
    , m.member_number AS "member_number!"
    , m.first_name
    , m.last_name
    , m.email
    , m.note
    , m.phone_number
    , m.city
    , m.language
    , m.left_at
    , array_agg(o.company_name ORDER BY o.created_at DESC) AS "company_names!: Vec<Option<String>>"
    , m.created_at AS "created_at!"
    , ARRAY(SELECT mw.workplace_id FROM members_workplaces mw WHERE mw.member_id = m.id) AS "workplace_ids!: Vec<Uuid>"
    , (SELECT bool_or(mw.became_representative_at IS NOT NULL) FROM members_workplaces mw WHERE mw.member_id = m.id) AS "is_representative?"
    , m.sub
FROM members_current AS m
LEFT JOIN occupations o ON o.member_id = m.id
GROUP BY m.id
    , m.member_number
    , m.first_name
    , m.last_name
    , m.email
    , m.phone_number
    , m.note
    , m.city
    , m.language
    , m.left_at
    , m.created_at
    , m.sub
ORDER BY m.member_number DESC
"#
    )
    .fetch_all(pool)
    .await
}

pub async fn create_member<'a, E>(
    executor: E,
    member_number: MemberNumber,
    new_member: &NewMember,
) -> sqlx::Result<MemberSummary>
where
    E: sqlx::Executor<'a, Database = sqlx::Postgres>,
{
    sqlx::query_as!(
        MemberSummary,
        r#"
INSERT INTO members
    ( member_number
    , email
    , first_name
    , last_name
    , language
    , date_of_birth
    , address
    , city
    , postal_code
    , phone_number
    )
VALUES
    ( $1, $2, $3, $4, $5, $6, $7, $8, $9, $10 )
RETURNING id
    , member_number
    , first_name
    , last_name
    , email
    , phone_number
    , note
    , city
    , language
    , left_at
    , created_at
    , ARRAY[]::text[] AS "company_names!: Vec<Option<String>>"
    , ARRAY[]::uuid[] AS "workplace_ids!: Vec<Uuid>"
    , NULL::boolean AS "is_representative?"
    , sub
"#,
        member_number as _,
        new_member.email.as_deref(),
        new_member.first_name.as_deref(),
        new_member.last_name.as_deref(),
        new_member.language as _,
        new_member.date_of_birth,
        new_member.address.as_deref(),
        new_member.city.as_deref(),
        new_member.postal_code.as_deref(),
        new_member.phone_number.as_deref(),
    )
    .fetch_one(executor)
    .await
}

pub async fn detail<'a, E>(executor: E, id: Id<Member>) -> sqlx::Result<MemberDetail>
where
    E: sqlx::Executor<'a, Database = sqlx::Postgres>,
{
    sqlx::query_as!(
        MemberDetail,
        r#"
SELECT id
    , member_number
    , first_name
    , last_name
    , date_of_birth
    , email
    , phone_number
    , note
    , address
    , city
    , postal_code
    , language
    , registration_request_id as application_id
    , left_at
    , onboarding_finished_at
    , created_at
    , (SELECT workplace_id FROM members_workplaces WHERE member_id = members.id) AS "workplace_id?"
    , (SELECT became_representative_at IS NOT NULL FROM members_workplaces WHERE member_id = members.id) AS "is_representative?"
    , sub
FROM members
WHERE members.id = $1
"#,
        id as _
    )
    .fetch_one(executor)
    .await
}

pub async fn get_next_member_number<'a, E>(executor: E) -> sqlx::Result<MemberNumber>
where
    E: sqlx::Executor<'a, Database = sqlx::Postgres>,
{
    sqlx::query_scalar!(
        r#"
SELECT COALESCE
    (1 + (
        SELECT member_number FROM members m
        ORDER BY member_number DESC
        LIMIT 1)
    , 1) AS "value!"
"#
    )
    .fetch_one(executor)
    .await
    .map(MemberNumber::from)
}

pub async fn list_member_files<'a, E>(executor: E, id: Id<Member>) -> sqlx::Result<Vec<FileInfo>>
where
    E: sqlx::Executor<'a, Database = sqlx::Postgres>,
{
    sqlx::query_as!(
        FileInfo,
        r#"
SELECT f.id
, f.name
, f.file_type AS "file_type: FileType"
, f.created_at
FROM members_files AS mf
INNER JOIN files AS f ON f.id = mf.file_id
WHERE mf.member_id = $1
ORDER BY f.created_at DESC
"#,
        id as _
    )
    .fetch_all(executor)
    .await
}

pub async fn list_occupations<'a, E>(executor: E, id: Id<Member>) -> sqlx::Result<Vec<Occupation>>
where
    E: sqlx::Executor<'a, Database = sqlx::Postgres>,
{
    sqlx::query_as!(
        Occupation,
        r#"
SELECT id
, company_name
, position
, source
, created_at
, to_char(start_on, CASE start_precision WHEN 'year' THEN 'YYYY' ELSE 'YYYY-MM' END) AS "start!"
, to_char(end_on, CASE end_precision WHEN 'year' THEN 'YYYY' ELSE 'YYYY-MM' END) AS "end"
FROM occupations
WHERE member_id = $1
AND deleted_at IS NULL
ORDER BY start_on DESC, created_at DESC
"#,
        id as _
    )
    .fetch_all(executor)
    .await
}

pub async fn list_history<'a, E>(
    executor: E,
    id: Id<Member>,
) -> sqlx::Result<Vec<MemberHistoryEntry>>
where
    E: sqlx::Executor<'a, Database = sqlx::Postgres>,
{
    sqlx::query_as!(
        MemberHistoryEntry,
        r#"
SELECT h.first_name
, h.last_name
, h.date_of_birth
, h.email
, h.phone_number
, h.address
, h.city
, h.postal_code
, h.language
, h.changed_at
, h.changed_by
, h.change_source
, (SELECT NULLIF(concat_ws(' ', m.first_name, m.last_name), '')
   FROM members AS m
   WHERE m.sub = h.changed_by
   LIMIT 1) AS "changed_by_name?"
FROM members_history AS h
WHERE h.member_id = $1
ORDER BY h.changed_at DESC
"#,
        id as _
    )
    .fetch_all(executor)
    .await
}

/// Only the member's current occupation (ongoing first, then latest start,
/// same rule as the `CiviCRM` sync). Served to workplace
/// executives, who may see where a member works now but not their full
/// employment history.
pub async fn latest_occupation<'a, E>(executor: E, id: Id<Member>) -> sqlx::Result<Vec<Occupation>>
where
    E: sqlx::Executor<'a, Database = sqlx::Postgres>,
{
    sqlx::query_as!(
        Occupation,
        r#"
SELECT id
, company_name
, position
, source
, created_at
, to_char(start_on, CASE start_precision WHEN 'year' THEN 'YYYY' ELSE 'YYYY-MM' END) AS "start!"
, to_char(end_on, CASE end_precision WHEN 'year' THEN 'YYYY' ELSE 'YYYY-MM' END) AS "end"
FROM occupations
WHERE member_id = $1
AND deleted_at IS NULL
ORDER BY (end_on IS NULL) DESC, start_on DESC, created_at DESC
LIMIT 1
"#,
        id as _
    )
    .fetch_all(executor)
    .await
}

pub async fn create_occupation<'a, E>(
    executor: E,
    member_id: Id<Member>,
    company_name: &str,
    position: &str,
    source: &str,
) -> sqlx::Result<Occupation>
where
    E: sqlx::Executor<'a, Database = sqlx::Postgres>,
{
    sqlx::query_as!(
        Occupation,
        r#"
INSERT INTO occupations
    ( member_id
    , company_name
    , position
    , source
    )
VALUES
    ( $1, $2, $3, $4 )
RETURNING id
    , company_name
    , position
    , source
    , created_at
    , to_char(start_on, CASE start_precision WHEN 'year' THEN 'YYYY' ELSE 'YYYY-MM' END) AS "start!"
    , to_char(end_on, CASE end_precision WHEN 'year' THEN 'YYYY' ELSE 'YYYY-MM' END) AS "end"
"#,
        member_id as _,
        company_name,
        position,
        source,
    )
    .fetch_one(executor)
    .await
}

pub async fn delete_occupation<'a, E>(
    executor: E,
    member_id: Id<Member>,
    occupation_id: Id<Occupation>,
) -> sqlx::Result<()>
where
    E: sqlx::Executor<'a, Database = sqlx::Postgres>,
{
    sqlx::query!(
        r#"
UPDATE occupations
SET deleted_at = now()
WHERE id = $1
AND member_id = $2
AND deleted_at IS NULL
RETURNING id
"#,
        occupation_id as _,
        member_id as _,
    )
    .fetch_one(executor)
    .await?;

    Ok(())
}

// Occupations as the member sees them in the members panel: only the ones from
// their application and the ones they added themselves, never the admins' ones
// (source `orca`). Keep the `source IN (...)` lists below in step.

pub async fn list_self_occupations(
    pool: &DbPool,
    member_id: Id<Member>,
) -> sqlx::Result<Vec<SelfOccupation>> {
    sqlx::query_as!(
        SelfOccupation,
        r#"
SELECT id
, company_name
, position
, source
, to_char(start_on, CASE start_precision WHEN 'year' THEN 'YYYY' ELSE 'YYYY-MM' END) AS "start!"
, to_char(end_on, CASE end_precision WHEN 'year' THEN 'YYYY' ELSE 'YYYY-MM' END) AS "end"
FROM occupations
WHERE member_id = $1
AND deleted_at IS NULL
AND source IN ('application', 'member-panel')
ORDER BY start_on DESC, created_at DESC
"#,
        member_id as _,
    )
    .fetch_all(pool)
    .await
}

/// Source of the member's visible occupation, row locked for the change.
/// A hidden, deleted or someone else's occupation is `RowNotFound` (404).
pub async fn lock_self_occupation_source<'a, E>(
    executor: E,
    member_id: Id<Member>,
    occupation_id: Id<Occupation>,
) -> sqlx::Result<String>
where
    E: sqlx::Executor<'a, Database = sqlx::Postgres>,
{
    sqlx::query_scalar!(
        r#"
SELECT source
FROM occupations
WHERE id = $1
AND member_id = $2
AND deleted_at IS NULL
AND source IN ('application', 'member-panel')
FOR UPDATE
"#,
        occupation_id as _,
        member_id as _,
    )
    .fetch_one(executor)
    .await
}

pub async fn create_self_occupation(
    pool: &DbPool,
    member_id: Id<Member>,
    company_name: &str,
    position: Option<&str>,
    source: &str,
    start: PartialDate,
    end: Option<PartialDate>,
) -> sqlx::Result<SelfOccupation> {
    sqlx::query_as!(
        SelfOccupation,
        r#"
INSERT INTO occupations
    ( member_id
    , company_name
    , position
    , source
    , start_on
    , start_precision
    , end_on
    , end_precision
    )
VALUES
    ( $1, $2, $3, $4, $5, $6, $7, $8 )
RETURNING id
    , company_name
    , position
    , source
    , to_char(start_on, CASE start_precision WHEN 'year' THEN 'YYYY' ELSE 'YYYY-MM' END) AS "start!"
    , to_char(end_on, CASE end_precision WHEN 'year' THEN 'YYYY' ELSE 'YYYY-MM' END) AS "end"
"#,
        member_id as _,
        company_name,
        position,
        source,
        start.first_day(),
        start.precision(),
        end.map(PartialDate::first_day),
        end.map(PartialDate::precision),
    )
    .fetch_one(pool)
    .await
}

/// `company_name` `None` keeps the stored one (the application's name is fixed)
pub async fn update_self_occupation<'a, E>(
    executor: E,
    occupation_id: Id<Occupation>,
    company_name: Option<&str>,
    position: Option<&str>,
    start: PartialDate,
    end: Option<PartialDate>,
) -> sqlx::Result<SelfOccupation>
where
    E: sqlx::Executor<'a, Database = sqlx::Postgres>,
{
    sqlx::query_as!(
        SelfOccupation,
        r#"
UPDATE occupations
SET company_name = COALESCE($2, company_name)
  , position = $3
  , start_on = $4
  , start_precision = $5
  , end_on = $6
  , end_precision = $7
WHERE id = $1
RETURNING id
    , company_name
    , position
    , source
    , to_char(start_on, CASE start_precision WHEN 'year' THEN 'YYYY' ELSE 'YYYY-MM' END) AS "start!"
    , to_char(end_on, CASE end_precision WHEN 'year' THEN 'YYYY' ELSE 'YYYY-MM' END) AS "end"
"#,
        occupation_id as _,
        company_name,
        position,
        start.first_day(),
        start.precision(),
        end.map(PartialDate::first_day),
        end.map(PartialDate::precision),
    )
    .fetch_one(executor)
    .await
}

/// Offices whose term hasn't ended yet. `term_ends_on` is the last day in
/// office, so an office ending today is still current.
pub async fn list_active_offices(pool: &DbPool) -> sqlx::Result<Vec<MemberOffice>> {
    sqlx::query_as!(
        MemberOffice,
        r#"
SELECT o.id
    , o.member_id
    , m.member_number
    , m.first_name
    , m.last_name
    , o.title
    , o.elected_by
    , o.elected_on
    , o.term_ends_on
    , o.created_at
    , o.updated_at
FROM member_offices AS o
INNER JOIN members AS m ON m.id = o.member_id
WHERE o.deleted_at IS NULL
AND (o.term_ends_on IS NULL OR o.term_ends_on >= CURRENT_DATE)
ORDER BY o.elected_on DESC, m.member_number
"#
    )
    .fetch_all(pool)
    .await
}

pub async fn list_past_offices(pool: &DbPool) -> sqlx::Result<Vec<MemberOffice>> {
    sqlx::query_as!(
        MemberOffice,
        r#"
SELECT o.id
    , o.member_id
    , m.member_number
    , m.first_name
    , m.last_name
    , o.title
    , o.elected_by
    , o.elected_on
    , o.term_ends_on
    , o.created_at
    , o.updated_at
FROM member_offices AS o
INNER JOIN members AS m ON m.id = o.member_id
WHERE o.deleted_at IS NULL
AND o.term_ends_on < CURRENT_DATE
ORDER BY o.term_ends_on DESC, m.member_number
"#
    )
    .fetch_all(pool)
    .await
}

pub async fn get_office<'a, E>(executor: E, id: Id<Office>) -> sqlx::Result<MemberOffice>
where
    E: sqlx::Executor<'a, Database = sqlx::Postgres>,
{
    sqlx::query_as!(
        MemberOffice,
        r#"
SELECT o.id
    , o.member_id
    , m.member_number
    , m.first_name
    , m.last_name
    , o.title
    , o.elected_by
    , o.elected_on
    , o.term_ends_on
    , o.created_at
    , o.updated_at
FROM member_offices AS o
INNER JOIN members AS m ON m.id = o.member_id
WHERE o.id = $1
AND o.deleted_at IS NULL
"#,
        id as _
    )
    .fetch_one(executor)
    .await
}

/// Ends the member's current offices today, e.g. when they leave the union.
/// Offices elected for a future date are left alone.
pub async fn end_current_offices<'a, E>(executor: E, member_id: Id<Member>) -> sqlx::Result<()>
where
    E: sqlx::Executor<'a, Database = sqlx::Postgres>,
{
    sqlx::query!(
        r#"
UPDATE member_offices
SET term_ends_on = CURRENT_DATE
    , updated_at = NOW()
WHERE member_id = $1
AND deleted_at IS NULL
AND elected_on <= CURRENT_DATE
AND (term_ends_on IS NULL OR term_ends_on > CURRENT_DATE)
"#,
        member_id as _,
    )
    .execute(executor)
    .await?;

    Ok(())
}

/// Selecting from `members` makes an unknown member id, or one who left the
/// union, come back as `RowNotFound` (404) rather than a foreign key violation
/// (500).
pub async fn create_office<'a, E>(executor: E, office: &NewMemberOffice) -> sqlx::Result<Id<Office>>
where
    E: sqlx::Executor<'a, Database = sqlx::Postgres>,
{
    sqlx::query_scalar!(
        r#"
INSERT INTO member_offices
    ( member_id
    , title
    , elected_by
    , elected_on
    , term_ends_on
    )
SELECT id, $2, $3, $4, $5
FROM members
WHERE id = $1
AND left_at IS NULL
RETURNING id
"#,
        office.member_id as _,
        office.title,
        office.elected_by,
        office.elected_on,
        office.term_ends_on,
    )
    .fetch_one(executor)
    .await
    .map(Id::from)
}

/// Only a current office can be updated; a past or deleted one comes back as
/// `RowNotFound`. `member_id` and `deleted_at` are never changed here.
pub async fn update_office<'a, E>(
    executor: E,
    id: Id<Office>,
    patch: &MemberOfficePatch,
) -> sqlx::Result<()>
where
    E: sqlx::Executor<'a, Database = sqlx::Postgres>,
{
    sqlx::query!(
        r#"
UPDATE member_offices
SET title = COALESCE($2, title)
    , elected_by = COALESCE($3, elected_by)
    , elected_on = COALESCE($4, elected_on)
    , term_ends_on = CASE WHEN $5::BOOLEAN THEN $6::DATE ELSE term_ends_on END
    , updated_at = NOW()
WHERE id = $1
AND deleted_at IS NULL
AND (term_ends_on IS NULL OR term_ends_on >= CURRENT_DATE)
RETURNING id
"#,
        id as _,
        patch.title,
        patch.elected_by,
        patch.elected_on,
        patch.term_ends_on.is_some(),
        patch.term_ends_on.flatten(),
    )
    .fetch_one(executor)
    .await?;

    Ok(())
}

/// Soft delete; an already deleted record comes back as `RowNotFound`.
pub async fn delete_office<'a, E>(executor: E, id: Id<Office>) -> sqlx::Result<()>
where
    E: sqlx::Executor<'a, Database = sqlx::Postgres>,
{
    sqlx::query!(
        r#"
UPDATE member_offices
SET deleted_at = NOW()
WHERE id = $1
AND deleted_at IS NULL
RETURNING id
"#,
        id as _,
    )
    .fetch_one(executor)
    .await?;

    Ok(())
}

pub async fn assign_member_oid_sub<'a, E>(
    executor: E,
    id: Id<Member>,
    uuid: Uuid,
) -> sqlx::Result<MemberDetail>
where
    E: sqlx::Executor<'a, Database = sqlx::Postgres>,
{
    sqlx::query_as!(
        MemberDetail,
        r#"
UPDATE members
SET sub = $2
WHERE members.id = $1
RETURNING members.id
, member_number
, first_name
, last_name
, date_of_birth
, email
, phone_number
, note
, address
, city
, postal_code
, language
, registration_request_id as application_id
, left_at
, onboarding_finished_at
, created_at
, (SELECT workplace_id FROM members_workplaces WHERE member_id = members.id) AS "workplace_id?"
, (SELECT became_representative_at IS NOT NULL FROM members_workplaces WHERE member_id = members.id) AS "is_representative?"
, sub
"#,
        id as _,
        uuid,
    )
    .fetch_one(executor)
    .await
}

pub async fn get_status_data<'a, E>(executor: E, id: Id<Member>) -> sqlx::Result<MemberStatusData>
where
    E: sqlx::Executor<'a, Database = sqlx::Postgres>,
{
    sqlx::query_as!(
        MemberStatusData,
        r#"
SELECT sub, left_at, onboarding_finished_at
FROM members
WHERE id = $1
"#,
        id as _
    )
    .fetch_one(executor)
    .await
}

pub async fn set_onboarding_finished<'a, E>(
    executor: E,
    id: Id<Member>,
) -> sqlx::Result<MemberDetail>
where
    E: sqlx::Executor<'a, Database = sqlx::Postgres>,
{
    sqlx::query_as!(
        MemberDetail,
        r#"
UPDATE members
SET onboarding_finished_at = NOW()
WHERE members.id = $1
RETURNING members.id
, member_number
, first_name
, last_name
, date_of_birth
, email
, phone_number
, note
, address
, city
, postal_code
, language
, registration_request_id as application_id
, left_at
, onboarding_finished_at
, created_at
, (SELECT workplace_id FROM members_workplaces WHERE member_id = members.id) AS "workplace_id?"
, (SELECT became_representative_at IS NOT NULL FROM members_workplaces WHERE member_id = members.id) AS "is_representative?"
, sub
"#,
        id as _
    )
    .fetch_one(executor)
    .await
}

pub async fn update_member_note<'a, E>(
    executor: E,
    id: Id<Member>,
    new_note: &Note,
) -> sqlx::Result<MemberDetail>
where
    E: sqlx::Executor<'a, Database = sqlx::Postgres>,
{
    sqlx::query_as!(
        MemberDetail,
        r#"
UPDATE members
SET note = $2
WHERE members.id = $1
RETURNING members.id
, member_number
, first_name
, last_name
, date_of_birth
, email
, phone_number
, note
, address
, city
, postal_code
, language
, registration_request_id as application_id
, left_at
, onboarding_finished_at
, created_at
, (SELECT workplace_id FROM members_workplaces WHERE member_id = members.id) AS "workplace_id?"
, (SELECT became_representative_at IS NOT NULL FROM members_workplaces WHERE member_id = members.id) AS "is_representative?"
, sub
"#,
        id as _,
        new_note.note.as_deref(),
    )
    .fetch_one(executor)
    .await
}

/// Email, name and Keycloak account of a member, read with the row locked until
/// the transaction ends, so concurrent edits of one member run one after another
pub struct LockedMember {
    pub email: String,
    pub first_name: Option<String>,
    pub last_name: Option<String>,
    pub sub: Option<Uuid>,
}

pub async fn lock_member<'a, E>(executor: E, id: Id<Member>) -> sqlx::Result<LockedMember>
where
    E: sqlx::Executor<'a, Database = sqlx::Postgres>,
{
    sqlx::query_as!(
        LockedMember,
        "SELECT email, first_name, last_name, sub FROM members WHERE id = $1 FOR UPDATE",
        id as _,
    )
    .fetch_one(executor)
    .await
}

/// The current member (not left) paired with this Keycloak account, row locked
/// like `lock_member`. `RowNotFound` when there is none.
pub async fn lock_current_member_by_sub<'a, E>(
    executor: E,
    sub: Uuid,
) -> sqlx::Result<(Id<Member>, String)>
where
    E: sqlx::Executor<'a, Database = sqlx::Postgres>,
{
    sqlx::query!(
        "SELECT id, email FROM members WHERE sub = $1 AND left_at IS NULL FOR UPDATE",
        sub,
    )
    .fetch_one(executor)
    .await
    .map(|row| (Id::from(row.id), row.email))
}

/// The current member (not left) paired with this Keycloak account.
/// `RowNotFound` when there is none.
pub async fn current_member_id_by_sub(pool: &DbPool, sub: Uuid) -> sqlx::Result<Id<Member>> {
    sqlx::query_scalar!(
        "SELECT id FROM members WHERE sub = $1 AND left_at IS NULL",
        sub
    )
    .fetch_one(pool)
    .await
    .map(Id::from)
}

// Email change requests from the members panel. A code is valid for 24 hours
// (also said in the confirmation email and the V39 migration).

/// Store the member's pending email change, replacing any earlier one
pub async fn set_email_change<'a, E>(
    executor: E,
    id: Id<Member>,
    new_email: &str,
    code: &str,
) -> sqlx::Result<()>
where
    E: sqlx::Executor<'a, Database = sqlx::Postgres>,
{
    sqlx::query!(
        r#"
INSERT INTO member_email_changes (member_id, new_email, code)
VALUES ($1, $2, $3)
ON CONFLICT (member_id) DO UPDATE
SET new_email = EXCLUDED.new_email, code = EXCLUDED.code, created_at = NOW()
"#,
        id as _,
        new_email,
        code,
    )
    .execute(executor)
    .await?;
    Ok(())
}

/// Drop the member's pending email change, if any; its link then answers `expired`
pub async fn delete_email_change(pool: &DbPool, id: Id<Member>) -> sqlx::Result<()> {
    sqlx::query!(
        "DELETE FROM member_email_changes WHERE member_id = $1",
        id as _,
    )
    .execute(pool)
    .await?;
    Ok(())
}

/// New email the member asked for and has not confirmed yet, unless expired
pub async fn pending_email_change(pool: &DbPool, id: Id<Member>) -> sqlx::Result<Option<String>> {
    sqlx::query_scalar!(
        "SELECT new_email FROM member_email_changes WHERE member_id = $1 AND created_at > NOW() - INTERVAL '24 hours'",
        id as _,
    )
    .fetch_optional(pool)
    .await
}

pub struct TakenEmailChange {
    pub sub: Option<Uuid>,
    pub new_email: String,
    pub fresh: bool,
}

/// Remove the pending change with this code and return it; `None` for an
/// unknown or already used code
pub async fn take_email_change<'a, E>(
    executor: E,
    code: &str,
) -> sqlx::Result<Option<TakenEmailChange>>
where
    E: sqlx::Executor<'a, Database = sqlx::Postgres>,
{
    sqlx::query_as!(
        TakenEmailChange,
        r#"
DELETE FROM member_email_changes c
USING members m
WHERE c.code = $1 AND m.id = c.member_id
RETURNING m.sub, c.new_email, c.created_at > NOW() - INTERVAL '24 hours' AS "fresh!"
"#,
        code,
    )
    .fetch_optional(executor)
    .await
}

pub struct ChangedEmailMember {
    pub first_name: Option<String>,
    pub language: Option<String>,
}

pub async fn update_member_email<'a, E>(
    executor: E,
    id: Id<Member>,
    email: &str,
) -> sqlx::Result<ChangedEmailMember>
where
    E: sqlx::Executor<'a, Database = sqlx::Postgres>,
{
    sqlx::query_as!(
        ChangedEmailMember,
        "UPDATE members SET email = $2 WHERE id = $1 RETURNING first_name, language",
        id as _,
        email,
    )
    .fetch_one(executor)
    .await
}

/// Serializes transactions that give a member this email. Email has no unique
/// constraint (ex-members may reuse it), so without this lock two requests
/// could both pass `current_member_with_email` and both write it.
pub async fn lock_email<'a, E>(executor: E, email: &str) -> sqlx::Result<()>
where
    E: sqlx::Executor<'a, Database = sqlx::Postgres>,
{
    sqlx::query!("SELECT pg_advisory_xact_lock(hashtext(lower($1)))", email)
        .execute(executor)
        .await?;
    Ok(())
}

/// Number of a current member (not left) other than `except` with this email,
/// compared without case
pub async fn current_member_with_email<'a, E>(
    executor: E,
    email: &str,
    except: Option<Id<Member>>,
) -> sqlx::Result<Option<MemberNumber>>
where
    E: sqlx::Executor<'a, Database = sqlx::Postgres>,
{
    sqlx::query_scalar!(
        r#"
SELECT member_number AS "member_number: MemberNumber"
FROM members
WHERE lower(email) = lower($1)
  AND left_at IS NULL
  AND ($2::uuid IS NULL OR id <> $2)
LIMIT 1
"#,
        email,
        except as _,
    )
    .fetch_optional(executor)
    .await
}

/// Tells the `members_record_history` trigger who is changing the data. Local to
/// the transaction, so a pooled connection never carries it into another one.
pub async fn set_change_context<'a, E>(
    executor: E,
    changed_by: Uuid,
    source: &str,
) -> sqlx::Result<()>
where
    E: sqlx::Executor<'a, Database = sqlx::Postgres>,
{
    let changed_by = changed_by.to_string();
    sqlx::query!(
        "SELECT set_config('orca.changed_by', $1, true) AS changed_by, set_config('orca.change_source', $2, true) AS change_source",
        changed_by,
        source,
    )
    .fetch_one(executor)
    .await?;
    Ok(())
}

pub async fn update_member<'a, E>(
    executor: E,
    id: Id<Member>,
    updated_member: &UpdateMember,
) -> sqlx::Result<MemberDetail>
where
    E: sqlx::Executor<'a, Database = sqlx::Postgres>,
{
    sqlx::query_as!(
        MemberDetail,
        r#"
UPDATE members
SET first_name = $2
    , last_name = $3
    , date_of_birth = $4
    , email = $5
    , phone_number = $6
    , address = $7
    , city = $8
    , postal_code = $9
    , language = $10
WHERE members.id = $1
RETURNING members.id
, member_number
, first_name
, last_name
, date_of_birth
, email
, phone_number
, note
, address
, city
, postal_code
, language
, registration_request_id as application_id
, left_at
, onboarding_finished_at
, created_at
, (SELECT workplace_id FROM members_workplaces WHERE member_id = members.id) AS "workplace_id?"
, (SELECT became_representative_at IS NOT NULL FROM members_workplaces WHERE member_id = members.id) AS "is_representative?"
, sub
"#,
        id as _,
        updated_member.first_name,
        updated_member.last_name,
        updated_member.date_of_birth,
        updated_member.email,
        updated_member.phone_number,
        updated_member.address,
        updated_member.city,
        updated_member.postal_code,
        updated_member.language,
    )
    .fetch_one(executor)
    .await
}

// This doesn't really delete member from the database
// We're just adding left_at flag to the data and removing keycloak sub token
pub async fn remove_member<'a, E>(executor: E, id: Id<Member>) -> sqlx::Result<MemberDetail>
where
    E: sqlx::Executor<'a, Database = sqlx::Postgres>,
{
    sqlx::query_as!(
        MemberDetail,
        r#"
UPDATE members
SET left_at = NOW()
  , sub = NULL
WHERE members.id = $1
RETURNING members.id
, member_number
, first_name
, last_name
, date_of_birth
, email
, phone_number
, note
, address
, city
, postal_code
, language
, registration_request_id as application_id
, left_at
, onboarding_finished_at
, created_at
, (SELECT workplace_id FROM members_workplaces WHERE member_id = members.id) AS "workplace_id?"
, (SELECT became_representative_at IS NOT NULL FROM members_workplaces WHERE member_id = members.id) AS "is_representative?"
, sub
"#,
        id as _
    )
    .fetch_one(executor)
    .await
}

/// Whether this member currently belongs to any of the given workplaces.
///
/// Used to check a single member read against a workplace executive's scope.
/// Past members are excluded, matching `list_members_of_workplaces`: someone who
/// has left is not on the committee's roster and should not be reachable through
/// a stale link either.
pub async fn is_member_of_workplaces(
    pool: &DbPool,
    id: Id<Member>,
    workplace_ids: &[Uuid],
) -> sqlx::Result<bool> {
    let found = sqlx::query_scalar!(
        r#"
SELECT EXISTS (
    SELECT 1
    FROM members m
    JOIN members_workplaces mw ON mw.member_id = m.id
    WHERE m.id = $1
      AND mw.workplace_id = ANY($2)
      AND m.left_at IS NULL
) AS "exists!: bool"
"#,
        id as _,
        workplace_ids
    )
    .fetch_one(pool)
    .await?;

    Ok(found)
}

pub async fn list_reminders(pool: &DbPool, id: Id<Member>) -> sqlx::Result<Vec<MemberReminder>> {
    sqlx::query_as!(
        MemberReminder,
        r#"
SELECT id
, kind
, channel
, recipient
, reminded_by_name
, reminded_at
FROM member_reminders
WHERE member_id = $1
ORDER BY reminded_at DESC
"#,
        id as _
    )
    .fetch_all(pool)
    .await
}
