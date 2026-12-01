use super::SyncMember;
use crate::data::{Id, Member};
use crate::db::DbPool;
use uuid::Uuid;

/// With `member_id`: that member, also when they left (the sync then handles leaving).
/// Without: all current members (`left_at IS NULL`), for the backfill.
pub async fn list_members(
    pool: &DbPool,
    member_id: Option<Id<Member>>,
) -> sqlx::Result<Vec<SyncMember>> {
    sqlx::query_as!(
        SyncMember,
        r#"
SELECT m.member_number
    , m.first_name
    , m.last_name
    , m.email
    , m.phone_number
    , m.city
    , m.left_at
    , ARRAY(
        SELECT w.id
        FROM members_workplaces mw
        JOIN workplaces w ON w.id = mw.workplace_id
        WHERE mw.member_id = m.id
        ORDER BY w.name, w.id
      ) AS "workplace_ids!: Vec<Uuid>"
    , (
        SELECT w.name
        FROM members_workplaces mw
        JOIN workplaces w ON w.id = mw.workplace_id
        WHERE mw.member_id = m.id
        ORDER BY w.name, w.id
        LIMIT 1
      ) AS "first_workplace_name?: String"
    , ARRAY(
        SELECT TRIM(o.company_name)
        FROM occupations o
        WHERE o.member_id = m.id
          AND o.deleted_at IS NULL
          AND TRIM(o.company_name) <> ''
        ORDER BY o.created_at DESC
      ) AS "company_names!: Vec<String>"
    , (
        SELECT o.position
        FROM occupations o
        WHERE o.member_id = m.id
          AND o.deleted_at IS NULL
        ORDER BY o.created_at DESC
        LIMIT 1
      ) AS "position?: String"
FROM members AS m
WHERE ($1::uuid IS NULL AND m.left_at IS NULL)
   OR m.id = $1
ORDER BY m.member_number
"#,
        member_id as _,
    )
    .fetch_all(pool)
    .await
}
