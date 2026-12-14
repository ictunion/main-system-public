use uuid::Uuid;

use crate::db::DbPool;
use crate::server::oid;

use super::RegistrationDetails;
use super::workplace_documents::Representative;
use crate::data::{FileType, Id, Member, RegistrationRequest, Workplace};

pub async fn query_registration(
    pool: &DbPool,
    id: Id<RegistrationRequest>,
) -> sqlx::Result<RegistrationDetails> {
    sqlx::query_as!(
        RegistrationDetails,
        r#"
SELECT id
, first_name
, last_name
, date_of_birth
, phone_number
, email AS "email!"
, address
, city
, postal_code
, company_name
, occupation
, confirmation_token
, registration_local
FROM registration_requests WHERE id = $1
"#,
        id as _
    )
    .fetch_one(pool)
    .await
}

pub async fn insert_registration_pdf(
    pool: &DbPool,
    id: Id<RegistrationRequest>,
    data: &Vec<u8>,
) -> sqlx::Result<()> {
    sqlx::query!(
        r#"
WITH rows AS
( INSERT INTO files
    ( name
    , file_type
    , data
    ) VALUES ('registration', $1, $2)
    RETURNING id
)
INSERT INTO registration_requests_files
    ( registration_request_id
    , file_id
    )
    SELECT $3 as registration_request_id, id
    FROM rows
"#,
        FileType::Pdf as _,
        data,
        id as _,
    )
    .execute(pool)
    .await?;
    Ok(())
}

pub async fn track_verification_sent_at(
    pool: &DbPool,
    id: Id<RegistrationRequest>,
) -> sqlx::Result<()> {
    sqlx::query!(
        r#"
UPDATE registration_requests AS m
SET verification_sent_at = now()
WHERE id = $1
"#,
        id as _,
    )
    .execute(pool)
    .await?;
    Ok(())
}

pub async fn get_members_without_sub(pool: &DbPool) -> sqlx::Result<Vec<Id<Member>>> {
    sqlx::query_scalar!(r#"SELECT id FROM members WHERE sub IS NULL AND left_at IS NULL"#)
        .fetch_all(pool)
        .await
        .map(|ids| ids.into_iter().map(Id::from).collect())
}

pub async fn get_member_for_oid(pool: &DbPool, id: Id<Member>) -> sqlx::Result<oid::NewUser> {
    // The unused `id` column keeps this SQL, and so its .sqlx cache entry, unchanged.
    let row = sqlx::query!(
        r#"SELECT NULL::text as id, first_name, last_name, email FROM members WHERE id = $1"#,
        id as _
    )
    .fetch_one(pool)
    .await?;
    Ok(oid::NewUser {
        email: row.email,
        first_name: row.first_name,
        last_name: row.last_name,
    })
}

pub async fn assign_member_oid_sub(pool: &DbPool, id: Id<Member>, uuid: Uuid) -> sqlx::Result<()> {
    sqlx::query!(
        r#"UPDATE members SET sub = $2 WHERE id = $1"#,
        id as _,
        uuid,
    )
    .execute(pool)
    .await?;
    Ok(())
}

pub async fn fetch_registration_pdf(
    pool: &DbPool,
    id: Id<RegistrationRequest>,
) -> sqlx::Result<Vec<u8>> {
    sqlx::query_scalar!(
        r#"
SELECT f.data AS "data!" FROM registration_requests_files rrf
INNER JOIN files f
ON rrf.file_id = f.id
WHERE registration_request_id = $1
    AND file_type = 'pdf'
    AND name = 'registration'
ORDER BY f.created_at DESC
LIMIT 1
"#,
        id as _
    )
    .fetch_one(pool)
    .await
}

pub async fn get_workplace_name(pool: &DbPool, id: Id<Workplace>) -> sqlx::Result<String> {
    sqlx::query_scalar!(r#"SELECT name FROM workplaces WHERE id = $1"#, id as _)
        .fetch_one(pool)
        .await
}

/// Current (not past) members of workplace's executive committee
pub async fn list_workplace_representatives(
    pool: &DbPool,
    id: Id<Workplace>,
) -> sqlx::Result<Vec<Representative>> {
    sqlx::query_as!(
        Representative,
        r#"
SELECT m.first_name
    , m.last_name
    , m.date_of_birth
FROM members m
JOIN members_workplaces mw ON mw.member_id = m.id
WHERE mw.workplace_id = $1
  AND mw.became_representative_at IS NOT NULL
  AND m.left_at IS NULL
ORDER BY mw.became_representative_at
"#,
        id as _
    )
    .fetch_all(pool)
    .await
}

/// Same projection as representatives, in the order of `ids`.
/// Unknown ids are skipped.
pub async fn list_members_by_ids(pool: &DbPool, ids: &[Uuid]) -> sqlx::Result<Vec<Representative>> {
    sqlx::query_as!(
        Representative,
        r#"
SELECT m.first_name
    , m.last_name
    , m.date_of_birth
FROM members m
WHERE m.id = ANY($1)
ORDER BY array_position($1, m.id)
"#,
        ids
    )
    .fetch_all(pool)
    .await
}

pub async fn get_member_full_name(pool: &DbPool, id: Id<Member>) -> sqlx::Result<String> {
    sqlx::query_scalar!(
        r#"SELECT concat_ws(' ', first_name, last_name) AS "name!" FROM members WHERE id = $1"#,
        id as _
    )
    .fetch_one(pool)
    .await
}

pub async fn insert_workplace_pdf(
    pool: &DbPool,
    id: Id<Workplace>,
    name: &str,
    data: &[u8],
) -> sqlx::Result<()> {
    sqlx::query!(
        r#"
WITH rows AS
( INSERT INTO files
    ( name
    , file_type
    , data
    ) VALUES ($4, $1, $2)
    RETURNING id
)
INSERT INTO workplaces_files
    ( workplace_id
    , file_id
    )
    SELECT $3 as workplace_id, id
    FROM rows
"#,
        FileType::Pdf as _,
        data,
        id as _,
        name,
    )
    .execute(pool)
    .await?;
    Ok(())
}

/// Keycloak groups of the workplaces a member belongs to.
pub async fn list_member_workplace_group_ids(
    pool: &DbPool,
    member_id: Id<Member>,
) -> sqlx::Result<Vec<Uuid>> {
    sqlx::query_scalar!(
        r#"
SELECT w.keycloak_group_id
FROM members_workplaces AS mw
JOIN workplaces AS w ON w.id = mw.workplace_id
WHERE mw.member_id = $1
"#,
        member_id as _,
    )
    .fetch_all(pool)
    .await
}

/// Logs a missing dues email that went out.
pub async fn insert_missing_dues_reminder<'a, E>(
    executor: E,
    member_id: Id<Member>,
    recipient: &str,
    reminded_by_sub: Uuid,
    reminded_by_name: &str,
) -> sqlx::Result<()>
where
    E: sqlx::Executor<'a, Database = sqlx::Postgres>,
{
    sqlx::query!(
        r#"
INSERT INTO member_reminders
    ( member_id, kind, channel, recipient, reminded_by_sub, reminded_by_name )
VALUES ( $1, 'missing_dues', 'email', $2, $3, $4 )
"#,
        member_id as _,
        recipient,
        reminded_by_sub,
        reminded_by_name,
    )
    .execute(executor)
    .await?;
    Ok(())
}
