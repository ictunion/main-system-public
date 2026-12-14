use uuid::Uuid;

use super::{NewWorkplace, UpdateWorkplace, WorkplaceMemberSummary, WorkplaceSummary};
use crate::api::files::FileInfo;
use crate::api::members::MemberSummary;
use crate::data::{FileType, Id, Member, Workplace};
use crate::db::DbPool;

// member count includes also members, who have already left union
// current process is to remove association between past members and workplaces manually
// in the future, it should be done when clicking on "remove member" in member detail
/// `include_inactive: false` leaves out cancelled (past, dissolved) workplaces,
/// for pickers that assign members/applications to a workplace.
pub async fn list_summaries(
    pool: &DbPool,
    include_inactive: bool,
) -> sqlx::Result<Vec<WorkplaceSummary>> {
    sqlx::query_as!(
        WorkplaceSummary,
        r#"
SELECT id
    , name
    , email
    , created_at
    , keycloak_group_id
    , keycloak_executive_group_id
    , announced_at
    , established_at
    , cancelled_at
    , newsletter_id
    , company_id
    , company_address
    , workplace_short_name
    , COUNT(mw.member_id) AS "member_count!: i64"
FROM workplaces
LEFT JOIN members_workplaces mw ON mw.workplace_id = workplaces.id
WHERE $1 OR workplaces.cancelled_at IS NULL
GROUP BY workplaces.id
    , workplaces.name
    , workplaces.email
    , workplaces.created_at
    , workplaces.keycloak_group_id
    , workplaces.keycloak_executive_group_id
    , workplaces.announced_at
    , workplaces.established_at
    , workplaces.cancelled_at
    , workplaces.newsletter_id
    , workplaces.company_id
    , workplaces.company_address
    , workplaces.workplace_short_name
ORDER BY workplaces.created_at DESC
"#,
        include_inactive
    )
    .fetch_all(pool)
    .await
}

pub async fn list_active_summaries(pool: &DbPool) -> sqlx::Result<Vec<WorkplaceSummary>> {
    sqlx::query_as!(
        WorkplaceSummary,
        r#"
SELECT id
    , name
    , email
    , created_at
    , keycloak_group_id
    , keycloak_executive_group_id
    , announced_at
    , established_at
    , cancelled_at
    , newsletter_id
    , company_id
    , company_address
    , workplace_short_name
    , COUNT(mw.member_id) AS "member_count!: i64"
FROM workplaces
LEFT JOIN members_workplaces mw ON mw.workplace_id = workplaces.id
WHERE workplaces.established_at IS NOT NULL
  AND workplaces.cancelled_at IS NULL
GROUP BY workplaces.id
    , workplaces.name
    , workplaces.email
    , workplaces.created_at
    , workplaces.keycloak_group_id
    , workplaces.keycloak_executive_group_id
    , workplaces.announced_at
    , workplaces.established_at
    , workplaces.cancelled_at
    , workplaces.newsletter_id
    , workplaces.company_id
    , workplaces.company_address
    , workplaces.workplace_short_name
ORDER BY workplaces.created_at DESC
"#
    )
    .fetch_all(pool)
    .await
}

/// Workplaces that have not been established yet -- freshly created and still
/// being set up. Distinct from `cancelled`, which can happen from this state
/// too (see `cancel_workplace`), so it's excluded here same as in `active`.
pub async fn list_in_preparation_summaries(pool: &DbPool) -> sqlx::Result<Vec<WorkplaceSummary>> {
    sqlx::query_as!(
        WorkplaceSummary,
        r#"
SELECT id
    , name
    , email
    , created_at
    , keycloak_group_id
    , keycloak_executive_group_id
    , announced_at
    , established_at
    , cancelled_at
    , newsletter_id
    , company_id
    , company_address
    , workplace_short_name
    , COUNT(mw.member_id) AS "member_count!: i64"
FROM workplaces
LEFT JOIN members_workplaces mw ON mw.workplace_id = workplaces.id
WHERE workplaces.established_at IS NULL
  AND workplaces.cancelled_at IS NULL
GROUP BY workplaces.id
    , workplaces.name
    , workplaces.email
    , workplaces.created_at
    , workplaces.keycloak_group_id
    , workplaces.keycloak_executive_group_id
    , workplaces.announced_at
    , workplaces.established_at
    , workplaces.cancelled_at
    , workplaces.newsletter_id
    , workplaces.company_id
    , workplaces.company_address
    , workplaces.workplace_short_name
ORDER BY workplaces.created_at DESC
"#
    )
    .fetch_all(pool)
    .await
}

pub async fn list_inactive_summaries(pool: &DbPool) -> sqlx::Result<Vec<WorkplaceSummary>> {
    sqlx::query_as!(
        WorkplaceSummary,
        r#"
SELECT id
    , name
    , email
    , created_at
    , keycloak_group_id
    , keycloak_executive_group_id
    , announced_at
    , established_at
    , cancelled_at
    , newsletter_id
    , company_id
    , company_address
    , workplace_short_name
    , COUNT(mw.member_id) AS "member_count!: i64"
FROM workplaces
LEFT JOIN members_workplaces mw ON mw.workplace_id = workplaces.id
WHERE workplaces.cancelled_at IS NOT NULL
GROUP BY workplaces.id
    , workplaces.name
    , workplaces.email
    , workplaces.created_at
    , workplaces.keycloak_group_id
    , workplaces.keycloak_executive_group_id
    , workplaces.announced_at
    , workplaces.established_at
    , workplaces.cancelled_at
    , workplaces.newsletter_id
    , workplaces.company_id
    , workplaces.company_address
    , workplaces.workplace_short_name
ORDER BY workplaces.cancelled_at DESC
"#
    )
    .fetch_all(pool)
    .await
}

pub async fn detail(pool: &DbPool, id: Id<Workplace>) -> sqlx::Result<WorkplaceSummary> {
    sqlx::query_as!(
        WorkplaceSummary,
        r#"
SELECT id
    , name
    , email
    , created_at
    , keycloak_group_id
    , keycloak_executive_group_id
    , announced_at
    , established_at
    , cancelled_at
    , newsletter_id
    , company_id
    , company_address
    , workplace_short_name
    , count(mw.member_id) AS "member_count!: i64"
FROM workplaces
LEFT JOIN members_workplaces mw ON mw.workplace_id = workplaces.id
WHERE workplaces.id = $1
GROUP BY workplaces.id
    , workplaces.name
    , workplaces.email
    , workplaces.created_at
    , workplaces.keycloak_group_id
    , workplaces.keycloak_executive_group_id
    , workplaces.announced_at
    , workplaces.established_at
    , workplaces.cancelled_at
    , workplaces.newsletter_id
    , workplaces.company_id
    , workplaces.company_address
    , workplaces.workplace_short_name
"#,
        id as _
    )
    .fetch_one(pool)
    .await
}

pub async fn establish_workplace(
    pool: &DbPool,
    id: Id<Workplace>,
) -> sqlx::Result<Option<WorkplaceSummary>> {
    sqlx::query_as!(
        WorkplaceSummary,
        r#"
UPDATE workplaces
SET established_at = NOW()
WHERE id = $1
  AND established_at IS NULL
  AND cancelled_at IS NULL
RETURNING id
    , name
    , email
    , created_at
    , keycloak_group_id
    , keycloak_executive_group_id
    , announced_at
    , established_at
    , cancelled_at
    , newsletter_id
    , company_id
    , company_address
    , workplace_short_name
    , (SELECT COUNT(*) FROM members_workplaces mw WHERE mw.workplace_id = id)::bigint AS "member_count!: i64"
"#,
        id as _
    )
    .fetch_optional(pool)
    .await
}

pub async fn announce_workplace(
    pool: &DbPool,
    id: Id<Workplace>,
) -> sqlx::Result<Option<WorkplaceSummary>> {
    sqlx::query_as!(
        WorkplaceSummary,
        r#"
UPDATE workplaces
SET announced_at = NOW()
WHERE id = $1
  AND established_at IS NOT NULL
  AND announced_at IS NULL
  AND cancelled_at IS NULL
RETURNING id
    , name
    , email
    , created_at
    , keycloak_group_id
    , keycloak_executive_group_id
    , announced_at
    , established_at
    , cancelled_at
    , newsletter_id
    , company_id
    , company_address
    , workplace_short_name
    , (SELECT COUNT(*) FROM members_workplaces mw WHERE mw.workplace_id = id)::bigint AS "member_count!: i64"
"#,
        id as _
    )
    .fetch_optional(pool)
    .await
}

pub async fn cancel_workplace(
    pool: &DbPool,
    id: Id<Workplace>,
) -> sqlx::Result<Option<WorkplaceSummary>> {
    sqlx::query_as!(
        WorkplaceSummary,
        r#"
UPDATE workplaces
SET cancelled_at = NOW()
WHERE id = $1
  AND cancelled_at IS NULL
RETURNING id
    , name
    , email
    , created_at
    , keycloak_group_id
    , keycloak_executive_group_id
    , announced_at
    , established_at
    , cancelled_at
    , newsletter_id
    , company_id
    , company_address
    , workplace_short_name
    , (SELECT COUNT(*) FROM members_workplaces mw WHERE mw.workplace_id = id)::bigint AS "member_count!: i64"
"#,
        id as _
    )
    .fetch_optional(pool)
    .await
}

pub async fn update_workplace(
    pool: &DbPool,
    id: Id<Workplace>,
    update: &UpdateWorkplace,
) -> sqlx::Result<WorkplaceSummary> {
    sqlx::query_as!(
        WorkplaceSummary,
        r#"
UPDATE workplaces
SET newsletter_id = COALESCE($2, newsletter_id)
    , company_id = COALESCE($3, company_id)
    , company_address = COALESCE($4, company_address)
    , workplace_short_name = COALESCE($5, workplace_short_name)
    , email = COALESCE($6, email)
WHERE id = $1
RETURNING id
    , name
    , email
    , created_at
    , keycloak_group_id
    , keycloak_executive_group_id
    , announced_at
    , established_at
    , cancelled_at
    , newsletter_id
    , company_id
    , company_address
    , workplace_short_name
    , (SELECT COUNT(*) FROM members_workplaces mw WHERE mw.workplace_id = id)::bigint AS "member_count!: i64"
"#,
        id as _,
        update.newsletter_id,
        update.company_id.as_deref(),
        update.company_address.as_deref(),
        update.workplace_short_name.as_deref(),
        update.email.as_deref(),
    )
    .fetch_one(pool)
    .await
}

pub async fn create_workplace(
    pool: &DbPool,
    new_workplace: &NewWorkplace,
) -> sqlx::Result<WorkplaceSummary> {
    sqlx::query_as!(
        WorkplaceSummary,
        r#"
INSERT INTO workplaces
    ( name
    , email
    , keycloak_group_id
    , keycloak_executive_group_id
    , newsletter_id
    , company_id
    , company_address
    , workplace_short_name
    )
VALUES
    ( $1, $2, $3, $4, $5, $6, $7, $8 )
RETURNING id
    , name
    , email
    , created_at
    , keycloak_group_id
    , keycloak_executive_group_id
    , announced_at
    , established_at
    , cancelled_at
    , newsletter_id
    , company_id
    , company_address
    , workplace_short_name
    , 0::bigint AS "member_count!: i64"
"#,
        new_workplace.name.as_deref().expect("validated"),
        new_workplace.email.as_deref().expect("validated"),
        new_workplace.keycloak_group_id.expect("validated"),
        new_workplace
            .keycloak_executive_group_id
            .expect("validated"),
        new_workplace.newsletter_id,
        new_workplace.company_id.as_deref(),
        new_workplace.company_address.as_deref(),
        new_workplace.workplace_short_name.as_deref(),
    )
    .fetch_one(pool)
    .await
}

pub async fn remove_member_workplace_associations<'a, E>(
    executor: E,
    id: Id<Member>,
) -> sqlx::Result<()>
where
    E: sqlx::Executor<'a, Database = sqlx::Postgres>,
{
    sqlx::query!(
        r#"DELETE FROM members_workplaces WHERE member_id = $1"#,
        id as _,
    )
    .execute(executor)
    .await?;
    Ok(())
}

/// Whether a member is currently a representative of a workplace.
///
/// `false` both when there is no connection at all and when there is one with
/// `became_representative_at` unset -- callers only use this to decide whether a
/// Keycloak executive-group sync is a no-op, and both cases mean "not in the
/// group already".
pub async fn get_is_representative(
    pool: &DbPool,
    workplace_id: Id<Workplace>,
    member_id: Id<Member>,
) -> sqlx::Result<bool> {
    let is_representative = sqlx::query_scalar!(
        r#"SELECT became_representative_at IS NOT NULL AS "is_representative!" FROM members_workplaces WHERE workplace_id = $1 AND member_id = $2"#,
        workplace_id as _,
        member_id as _,
    )
    .fetch_optional(pool)
    .await?;

    Ok(is_representative.unwrap_or(false))
}

pub async fn create_connection_between_member_and_workplace(
    pool: &DbPool,
    workplace_id: Id<Workplace>,
    member_id: Id<Member>,
    is_representative: bool,
) -> sqlx::Result<u64> {
    Ok(sqlx::query!(
        r#"
INSERT INTO members_workplaces
    ( workplace_id
    , member_id
    , became_representative_at
    )
VALUES
    ( $1, $2, CASE WHEN $3::boolean THEN now() ELSE NULL END )
ON CONFLICT
    ( workplace_id
    , member_id
    )
DO UPDATE
SET became_representative_at =
    CASE WHEN $3::boolean
         THEN COALESCE(members_workplaces.became_representative_at, now())
         ELSE NULL END
"#,
        workplace_id as _,
        member_id as _,
        is_representative as _,
    )
    .execute(pool)
    .await?
    .rows_affected())
}

pub async fn remove_connection_between_member_and_workplace(
    pool: &DbPool,
    workplace_id: Id<Workplace>,
    member_id: Id<Member>,
) -> sqlx::Result<u64> {
    Ok(sqlx::query!(
        r#"DELETE FROM members_workplaces WHERE workplace_id=$1 AND member_id=$2"#,
        workplace_id as _,
        member_id as _,
    )
    .execute(pool)
    .await?
    .rows_affected())
}

pub async fn get_all_workplace_members(
    pool: &DbPool,
    workplace_id: Id<Workplace>,
) -> sqlx::Result<Vec<MemberSummary>> {
    sqlx::query_as!(
        MemberSummary,
        r#"
SELECT m.id
    , m.member_number
    , m.first_name
    , m.last_name
    , m.email
    , m.note
    , m.phone_number
    , m.city
    , m.language
    , m.left_at
    , array_agg(o.company_name ORDER BY o.created_at DESC) AS "company_names!: Vec<Option<String>>"
    , m.created_at
    , ARRAY(SELECT wp.workplace_id FROM members_workplaces wp WHERE wp.member_id = m.id) AS "workplace_ids!: Vec<Uuid>"
    , (SELECT bool_or(wp.became_representative_at IS NOT NULL) FROM members_workplaces wp WHERE wp.member_id = m.id) AS "is_representative?"
    , m.sub
FROM members AS m
LEFT JOIN occupations o ON o.member_id = m.id
LEFT JOIN members_workplaces mw ON mw.member_id = m.id
WHERE mw.workplace_id = $1 AND left_at IS NULL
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
"#,
        workplace_id as _
    )
    .fetch_all(pool)
    .await
}

/// IDs of the workplaces the caller is an executive of, resolved by matching the
/// caller's Keycloak group IDs against `workplaces.keycloak_executive_group_id`.
///
/// An empty `executive_group_ids` yields an empty result, so a caller who is in
/// no executive group can never widen their scope. Ordered by name so the first
/// entry is deterministic.
pub async fn list_executive_workplace_ids(
    pool: &DbPool,
    executive_group_ids: &[Uuid],
) -> sqlx::Result<Vec<Uuid>> {
    sqlx::query_scalar!(
        r#"
SELECT w.id
FROM workplaces w
WHERE w.keycloak_executive_group_id = ANY($1)
ORDER BY w.name
"#,
        executive_group_ids
    )
    .fetch_all(pool)
    .await
}

/// Current members of the given workplaces, in the reduced projection exposed
/// to workplace executive committees.
///
/// Callers must pass only workplace IDs already authorized for the caller --
/// this function does no authorization of its own. Past members are excluded:
/// `members_workplaces` rows outlive membership, and a roster of people who
/// have *left* is exposure without an organising purpose.
pub async fn list_members_of_workplaces(
    pool: &DbPool,
    workplace_ids: &[Uuid],
) -> sqlx::Result<Vec<WorkplaceMemberSummary>> {
    sqlx::query_as!(
        WorkplaceMemberSummary,
        r#"
SELECT m.id AS "id: Id<Member>"
    , m.member_number
    , mw.workplace_id AS "workplace_id: Id<Workplace>"
    , m.first_name
    , m.last_name
    , m.email
    , m.phone_number
    , m.created_at
    , (mw.became_representative_at IS NOT NULL) AS "is_representative!"
FROM members m
JOIN members_workplaces mw ON mw.member_id = m.id
WHERE mw.workplace_id = ANY($1)
  AND m.left_at IS NULL
ORDER BY m.last_name NULLS LAST, m.first_name NULLS LAST
"#,
        workplace_ids
    )
    .fetch_all(pool)
    .await
}

/// Just the executive committee of one workplace, for the workplace detail
/// page. Same shape as `list_members_of_workplaces` so the frontend can reuse
/// its decoder; same past-member exclusion for the same reason.
pub async fn list_representatives(
    pool: &DbPool,
    workplace_id: Id<Workplace>,
) -> sqlx::Result<Vec<WorkplaceMemberSummary>> {
    sqlx::query_as!(
        WorkplaceMemberSummary,
        r#"
SELECT m.id AS "id: Id<Member>"
    , m.member_number
    , mw.workplace_id AS "workplace_id: Id<Workplace>"
    , m.first_name
    , m.last_name
    , m.email
    , m.phone_number
    , m.created_at
    , (mw.became_representative_at IS NOT NULL) AS "is_representative!"
FROM members m
JOIN members_workplaces mw ON mw.member_id = m.id
WHERE mw.workplace_id = $1
  AND mw.became_representative_at IS NOT NULL
  AND m.left_at IS NULL
ORDER BY mw.became_representative_at
"#,
        workplace_id as _
    )
    .fetch_all(pool)
    .await
}

pub async fn list_workplace_files(
    pool: &DbPool,
    workplace_id: Id<Workplace>,
) -> sqlx::Result<Vec<FileInfo>> {
    sqlx::query_as!(
        FileInfo,
        r#"
SELECT f.id
, f.name
, f.file_type AS "file_type: FileType"
, f.created_at
FROM workplaces_files AS wf
INNER JOIN files AS f ON f.id = wf.file_id
WHERE wf.workplace_id = $1
ORDER BY f.created_at DESC
"#,
        workplace_id as _
    )
    .fetch_all(pool)
    .await
}

/// How many of `ids` are existing members
pub async fn count_members(pool: &DbPool, ids: &[Uuid]) -> sqlx::Result<i64> {
    sqlx::query_scalar!(
        r#"SELECT count(*) AS "count!" FROM members WHERE id = ANY($1)"#,
        ids
    )
    .fetch_one(pool)
    .await
}
