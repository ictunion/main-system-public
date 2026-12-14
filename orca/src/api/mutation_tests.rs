//! Step 4 of `docs/testing.md`: one success test per mutating route.
//!
//! A `Detail` struct with a field missing from `UPDATE … RETURNING` (or a
//! missing `GRANT` to `orca`) only fails at runtime, as a 500. Each test runs
//! the mutation as an admin holding every role and checks the status plus the
//! field the mutation is about, and side effects (queued commands, Keycloak
//! calls) where the handler has them.

use axum::http::{Method, StatusCode};
use serde_json::{Value, json};
use uuid::Uuid;

use super::test_support::{ADMIN_SUB, ApplicationState as State, FakeProvider, TestApp};

// applications

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn application_reject() {
    let app = TestApp::with_db().await;
    let id = app.insert_application("a", None, State::Processing).await;

    let (status, body) = app
        .admin_call(Method::DELETE, &format!("/applications/{id}"), None)
        .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_ne!(body["rejected_at"], Value::Null);
}

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn application_invalidate() {
    let app = TestApp::with_db().await;
    let id = app.insert_application("a", None, State::Processing).await;

    let uri = format!("/applications/{id}/invalidate");
    let (status, body) = app.admin_call(Method::PATCH, &uri, None).await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_ne!(body["invalidated_at"], Value::Null);
}

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn application_unreject() {
    let app = TestApp::with_db().await;
    let id = app.insert_application("a", None, State::Rejected).await;

    let uri = format!("/applications/{id}/unreject");
    let (status, body) = app.admin_call(Method::PATCH, &uri, None).await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(body["rejected_at"], Value::Null);
}

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn application_uninvalidate() {
    let app = TestApp::with_db().await;
    let id = app.insert_application("a", None, State::Invalid).await;

    let uri = format!("/applications/{id}/uninvalidate");
    let (status, body) = app.admin_call(Method::PATCH, &uri, None).await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(body["invalidated_at"], Value::Null);
}

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn application_accept() {
    let mut app = TestApp::with_db().await;
    let workplace = app.insert_workplace("w").await;
    let id = app
        .insert_application("a", Some(workplace.id), State::Processing)
        .await;

    let uri = format!("/applications/{id}/accept");
    let (status, body) = app.admin_call(Method::POST, &uri, Some(json!({}))).await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(body["email"], "a@example.com");

    let member: Uuid =
        sqlx::query_scalar("SELECT id FROM members WHERE registration_request_id = $1")
            .bind(id)
            .fetch_one(app.admin())
            .await
            .expect("member created from the application");
    let in_workplace = app
        .count(
            "SELECT count(*) FROM members_workplaces WHERE member_id = $1",
            member,
        )
        .await;
    assert_eq!(in_workplace, 1, "workplace copied to the member");
    assert_eq!(
        app.queued(),
        [
            format!("NewMemberCreated id: {member}"),
            "SendNotificationToTreasurer".to_owned(),
            format!("SyncCiviCrmMember id: {member}"),
        ]
    );
    let (this_month, precision): (bool, String) = sqlx::query_as(
        "SELECT start_on = date_trunc('month', now())::date, start_precision
         FROM occupations WHERE member_id = $1",
    )
    .bind(member)
    .fetch_one(app.admin())
    .await
    .expect("occupation from the application");
    assert_eq!(
        (this_month, precision.as_str()),
        (true, "month"),
        "an accepted application's job starts this month"
    );
}

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn application_verify() {
    let app = TestApp::with_db().await;
    let id = app.insert_application("a", None, State::Unverified).await;

    let uri = format!("/applications/{id}/verify");
    let (status, body) = app.admin_call(Method::PATCH, &uri, None).await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_ne!(body["confirmed_at"], Value::Null);
}

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn application_resend_email() {
    let mut app = TestApp::with_db().await;
    let id = app.insert_application("a", None, State::Unverified).await;

    let uri = format!("/applications/{id}/resend-email");
    assert_eq!(
        app.admin_status(Method::POST, &uri, None).await,
        StatusCode::ACCEPTED
    );
    assert_eq!(app.queued(), [format!("ResentRegistrationEmail id: {id}")]);
}

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn application_hard_delete() {
    let app = TestApp::with_db().await;
    let id = app.insert_application("a", None, State::Invalid).await;

    let uri = format!("/applications/{id}/hard");
    assert_eq!(
        app.admin_status(Method::DELETE, &uri, None).await,
        StatusCode::ACCEPTED
    );
    let left = app
        .count(
            "SELECT count(*) FROM registration_requests WHERE id = $1",
            id,
        )
        .await;
    assert_eq!(left, 0);
}

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn application_note() {
    let app = TestApp::with_db().await;
    let id = app.insert_application("a", None, State::Processing).await;

    let uri = format!("/applications/{id}/note");
    let (status, body) = app
        .admin_call(Method::PATCH, &uri, Some(json!({ "note": "text" })))
        .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(body["note"], "text");
}

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn application_assign_and_unassign_workplace() {
    let app = TestApp::with_db().await;
    let workplace = app.insert_workplace("w").await;
    let id = app.insert_application("a", None, State::Processing).await;

    let assign = format!("/applications/{id}/workplace/{}", workplace.id);
    assert_eq!(
        app.admin_status(Method::PUT, &assign, None).await,
        StatusCode::CREATED
    );
    assert_eq!(
        app.admin_status(Method::PUT, &assign, None).await,
        StatusCode::NO_CONTENT,
        "assigning again changes nothing"
    );
    let (status_code, body) = app
        .admin_call(Method::GET, &format!("/applications/{id}/workplace"), None)
        .await;
    assert_eq!(status_code, StatusCode::OK, "{body}");
    assert_eq!(body["workplace"]["id"], json!(workplace.id));

    let unassign = format!("/applications/{id}/workplace");
    assert_eq!(
        app.admin_status(Method::DELETE, &unassign, None).await,
        StatusCode::ACCEPTED
    );
    assert_eq!(
        app.admin_status(Method::DELETE, &unassign, None).await,
        StatusCode::NO_CONTENT
    );
}

// members

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn member_create() {
    let app = TestApp::with_db().await;

    let new = json!({ "email": "new@example.com", "first_name": "New", "language": "cs" });
    let (status, body) = app.admin_call(Method::POST, "/members", Some(new)).await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(body["email"], "new@example.com");
    assert_eq!(body["member_number"], 1);
}

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn member_send_email() {
    let mut app = TestApp::with_db().await;
    let id = app.insert_member("m", None).await;

    let email = json!({ "subject": "Hi", "body": "Hello {{name}}", "variables": { "name": "M" } });
    let uri = format!("/members/{id}/send_email");
    assert_eq!(
        app.admin_status(Method::POST, &uri, Some(email)).await,
        StatusCode::ACCEPTED
    );
    assert_eq!(
        app.queued(),
        ["SendEmailAsTreasurer to member with email: m@example.com"]
    );
}

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn member_send_missing_dues_email() {
    let mut app = TestApp::with_db().await;
    let id = app.insert_member("m", None).await;

    let email = json!({
        "subject": "Dues",
        "body": "Missing {{missing_amount}}",
        "variables": { "missing_amount": "680.00 CZK" },
        "qr_png": SIGNATURE,
    });
    let uri = format!("/members/{id}/send_missing_dues_email");
    assert_eq!(
        app.admin_status(Method::POST, &uri, Some(email)).await,
        StatusCode::ACCEPTED
    );
    assert_eq!(
        app.queued(),
        ["SendMissingDuesEmail to member with email: m@example.com"]
    );
}

/// The row processing writes after the email went out, as the `orca` role,
/// comes back from `GET /members/{id}/reminders` newest first.
#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn member_reminders_list_logged_missing_dues_emails() {
    let app = TestApp::with_db().await;
    let id = app.insert_member("m", None).await;

    for name in ["First", "Second"] {
        let mut tx = app.admin().begin().await.expect("begin");
        sqlx::query("SET LOCAL ROLE orca")
            .execute(&mut *tx)
            .await
            .expect("become orca");
        crate::processing::query::insert_missing_dues_reminder(
            &mut *tx,
            id.into(),
            "m@example.com",
            ADMIN_SUB,
            name,
        )
        .await
        .expect("orca may log a reminder");
        tx.commit().await.expect("commit");
    }

    let (status, body) = app
        .admin_call(Method::GET, &format!("/members/{id}/reminders"), None)
        .await;
    assert_eq!(status, StatusCode::OK);
    let names: Vec<&str> = body
        .as_array()
        .expect("list")
        .iter()
        .map(|c| c["reminded_by_name"].as_str().expect("name"))
        .collect();
    assert_eq!(names, ["Second", "First"]);
    assert_eq!(body[0]["kind"], "missing_dues");
    assert_eq!(body[0]["channel"], "email");
    assert_eq!(body[0]["recipient"], "m@example.com");
}

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn member_update_case_only_email_is_no_email_change() {
    let mut app = TestApp::with_db().await;
    let id = app.insert_member("m", None).await;
    app.set_sub(id).await;
    sqlx::query("UPDATE members SET email = 'Mixed@Example.com' WHERE id = $1")
        .bind(id)
        .execute(app.admin())
        .await
        .expect("mixed-case email");

    let update = json!({
        "email": "mixed@example.com",
        "first_name": "Member",
        "last_name": "m",
        "city": "Praha",
        "language": "cs",
    });
    let (status, body) = app
        .admin_call(Method::PATCH, &format!("/members/{id}"), Some(update))
        .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(body["email"], "mixed@example.com");
    assert_eq!(app.oid.calls(), Vec::<String>::new(), "Keycloak untouched");
    assert_eq!(
        app.queued(),
        [format!("SyncCiviCrmMember id: {id}")],
        "no notice"
    );
}

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn member_update() {
    let mut app = TestApp::with_db().await;
    let id = app.insert_member("m", None).await;
    let sub = app.set_sub(id).await;
    sqlx::query("UPDATE members SET note = 'keep me' WHERE id = $1")
        .bind(id)
        .execute(app.admin())
        .await
        .expect("set note");
    // The admin making the change is a member too, so the history names them
    let admin = app.insert_member("admin", None).await;
    sqlx::query("UPDATE members SET sub = $1 WHERE id = $2")
        .bind(ADMIN_SUB)
        .bind(admin)
        .execute(app.admin())
        .await
        .expect("pair admin");
    let history = "SELECT count(*) FROM members_history WHERE member_id = $1";
    let uri = format!("/members/{id}");

    let update = json!({
        "email": " Changed@Example.com ",
        "first_name": " ",
        "city": "Praha",
        "language": "en",
    });
    let (status, body) = app
        .admin_call(Method::PATCH, &uri, Some(update.clone()))
        .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(body["email"], "changed@example.com");
    assert_eq!(body["first_name"], Value::Null, "blank clears the field");
    assert_eq!(body["city"], "Praha");
    assert_eq!(body["note"], "keep me", "the edit never touches the note");
    assert_eq!(
        app.oid.calls(),
        [
            format!("update_user_email {sub} changed@example.com"),
            // first_name blanked, last_name not sent: both cleared
            format!("update_user_name {sub} None None"),
        ]
    );
    assert_eq!(
        app.queued(),
        [
            format!("SyncCiviCrmMember id: {id}"),
            format!("MemberEmailChanged id: {id}"),
        ]
    );

    // One row holding the values from before the edit, and who made it
    assert_eq!(app.count(history, id).await, 1);
    let (status, body) = app
        .admin_call(Method::GET, &format!("{uri}/history"), None)
        .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    let old = &body[0];
    assert_eq!(old["email"], "m@example.com");
    assert_eq!(old["first_name"], "Member");
    assert_eq!(old["city"], "Brno");
    assert_eq!(old["changed_by"], ADMIN_SUB.to_string());
    assert_eq!(old["change_source"], "admin");
    assert_eq!(old["changed_by_name"], "Member admin");

    // Saving the same values again changes nothing: no history row, no Keycloak call
    let (status, body) = app.admin_call(Method::PATCH, &uri, Some(update)).await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(app.queued(), [format!("SyncCiviCrmMember id: {id}")]);
    // A note-only change keeps no history either
    let note = json!({ "note": "new note" });
    let (status, body) = app
        .admin_call(Method::PATCH, &format!("{uri}/note"), Some(note))
        .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(app.count(history, id).await, 1);
    assert_eq!(app.oid.calls().len(), 2, "same names: no second name sync");
}

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn member_remove() {
    let app = TestApp::with_db().await;
    let workplace = app.insert_workplace("w").await;
    let id = app.insert_member("m", Some(workplace.id)).await;
    let sub = app.set_sub(id).await;

    let (status, body) = app
        .admin_call(Method::DELETE, &format!("/members/{id}"), None)
        .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_ne!(body["left_at"], Value::Null);
    assert!(app.oid.calls().contains(&format!("remove_user {sub}")));
    let in_workplace = app
        .count(
            "SELECT count(*) FROM members_workplaces WHERE member_id = $1",
            id,
        )
        .await;
    assert_eq!(in_workplace, 0, "workplace associations removed");
}

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn member_accept() {
    let app = TestApp::with_db().await;
    let id = app.insert_member("m", None).await;

    let (status, body) = app
        .admin_call(Method::PATCH, &format!("/members/{id}/accept"), None)
        .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_ne!(body["onboarding_finished_at"], Value::Null);
}

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn member_occupation_create_and_delete() {
    let app = TestApp::with_db().await;
    let id = app.insert_member("m", None).await;

    let occupation = json!({ "company_name": "ACME", "position": "Engineer", "source": "orca" });
    let uri = format!("/members/{id}/occupations");
    let (status_code, body) = app.admin_call(Method::POST, &uri, Some(occupation)).await;
    assert_eq!(status_code, StatusCode::OK, "{body}");
    assert_eq!(body["company_name"], "ACME");

    let occupation_id = body["id"].as_str().expect("occupation id");
    let uri = format!("/members/{id}/occupations/{occupation_id}");
    assert_eq!(
        app.admin_status(Method::DELETE, &uri, None).await,
        StatusCode::ACCEPTED
    );
    let (_, list) = app
        .admin_call(Method::GET, &format!("/members/{id}/occupations"), None)
        .await;
    assert_eq!(list, json!([]));
}

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn member_office_create_update_delete() {
    let app = TestApp::with_db().await;
    let member = app.insert_member("m", None).await;

    let office = json!({
        "member_id": member,
        "title": "Chair",
        "elected_by": "Assembly",
        "elected_on": "2026-01-01",
    });
    let (status_code, body) = app
        .admin_call(Method::POST, "/members/offices", Some(office))
        .await;
    assert_eq!(status_code, StatusCode::OK, "{body}");
    assert_eq!(body["title"], "Chair");
    let id = body["id"].as_str().expect("office id").to_owned();

    let uri = format!("/members/offices/{id}");
    let patch = json!({ "title": "Vice chair", "term_ends_on": "2027-01-01" });
    let (status_code, body) = app.admin_call(Method::PATCH, &uri, Some(patch)).await;
    assert_eq!(status_code, StatusCode::OK, "{body}");
    assert_eq!(body["title"], "Vice chair");
    assert_eq!(body["term_ends_on"], "2027-01-01");

    assert_eq!(
        app.admin_status(Method::DELETE, &uri, None).await,
        StatusCode::ACCEPTED
    );
    assert_eq!(
        app.admin_status(Method::GET, &uri, None).await,
        StatusCode::NOT_FOUND,
        "deleted offices are hidden"
    );
}

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn member_note() {
    let app = TestApp::with_db().await;
    let id = app.insert_member("m", None).await;

    let uri = format!("/members/{id}/note");
    let (status, body) = app
        .admin_call(Method::PATCH, &uri, Some(json!({ "note": "text" })))
        .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(body["note"], "text");
}

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn member_create_oid_account() {
    let mut app = TestApp::with_db().await;
    let id = app.insert_member("m", None).await;

    let uri = format!("/members/{id}/create_oid_account");
    assert_eq!(
        app.admin_status(Method::POST, &uri, None).await,
        StatusCode::ACCEPTED
    );
    assert_eq!(app.queued(), [format!("NewMemberCreated id: {id}")]);
}

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn member_add_to_oid_group() {
    let app = TestApp::with_db().await;
    let id = app.insert_member("m", None).await;
    let sub = app.set_sub(id).await;
    let group = Uuid::new_v4();

    let uri = format!("/members/{id}/oidc_groups/{group}");
    assert_eq!(
        app.admin_status(Method::PUT, &uri, None).await,
        StatusCode::ACCEPTED
    );
    assert_eq!(app.oid.calls(), [format!("connect {sub} {group}")]);
}

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn member_pair_oid() {
    let mut app = TestApp::with_db().await;
    let id = app.insert_member("m", None).await;
    let sub = Uuid::new_v4();

    let uri = format!("/members/{id}/pair_oid");
    let (status, body) = app
        .admin_call(Method::PATCH, &uri, Some(json!({ "sub": sub })))
        .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(body["sub"], json!(sub));
    assert_eq!(
        app.queued(),
        [format!("JoinMemberGroups id: {id} sub: {sub}")]
    );
}

// workplaces

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn workplace_create() {
    let app = TestApp::with_db().await;

    let new = json!({
        "name": "ACME",
        "email": "acme@example.com",
        "keycloak_group_id": Uuid::new_v4(),
        "keycloak_executive_group_id": Uuid::new_v4(),
        "company_id": "  ",
    });
    let (status, body) = app.admin_call(Method::POST, "/workplaces", Some(new)).await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(body["name"], "ACME");
    assert_eq!(body["company_id"], Value::Null, "blank text is not stored");
}

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn workplace_update() {
    let app = TestApp::with_db().await;
    let workplace = app.insert_workplace("w").await;

    let update = json!({ "company_id": " 12345678 ", "workplace_short_name": "W" });
    let uri = format!("/workplaces/{}", workplace.id);
    let (status, body) = app.admin_call(Method::PATCH, &uri, Some(update)).await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(body["company_id"], "12345678");
    assert_eq!(body["workplace_short_name"], "W");
}

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn workplace_establish_announce_cancel() {
    let app = TestApp::with_db().await;
    let workplace = app.insert_workplace("w").await;

    for (action, field) in [
        ("establish", "established_at"),
        ("announce", "announced_at"),
        ("cancel", "cancelled_at"),
    ] {
        let uri = format!("/workplaces/{}/{action}", workplace.id);
        let (status, body) = app.admin_call(Method::PATCH, &uri, None).await;
        assert_eq!(status, StatusCode::OK, "{action}: {body}");
        assert_ne!(body[field], Value::Null, "{action}");
    }
}

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn workplace_member_assign_promote_remove() {
    let app = TestApp::with_db().await;
    let workplace = app.insert_workplace("w").await;
    let member = app.insert_member("m", None).await;
    let sub = app.set_sub(member).await;
    let (group, executive) = (
        workplace.keycloak_group_id,
        workplace.keycloak_executive_group_id,
    );
    let uri = format!("/workplaces/{}/members/{member}", workplace.id);

    assert_eq!(
        app.admin_status(Method::PUT, &uri, None).await,
        StatusCode::CREATED
    );
    let rep_uri = format!("{uri}/is_representative");
    assert_eq!(
        app.admin_status(Method::PUT, &rep_uri, None).await,
        StatusCode::CREATED
    );
    let (_, reps) = app
        .admin_call(
            Method::GET,
            &format!("/workplaces/{}/representatives", workplace.id),
            None,
        )
        .await;
    assert_eq!(reps[0]["id"], json!(member), "{reps}");

    assert_eq!(
        app.admin_status(Method::DELETE, &uri, None).await,
        StatusCode::ACCEPTED
    );
    assert_eq!(
        app.oid.calls(),
        [
            format!("connect {sub} {group}"),
            format!("connect {sub} {group}"),
            format!("connect {sub} {executive}"),
            format!("disconnect {sub} {group}"),
            format!("disconnect {sub} {executive}"),
        ]
    );
}

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn workplace_create_document() {
    let mut app = TestApp::with_db().await;
    let workplace = app.insert_workplace("w").await;
    let member = app.insert_member("m", Some(workplace.id)).await;
    sqlx::query(
        "UPDATE members_workplaces SET became_representative_at = now() WHERE member_id = $1",
    )
    .bind(member)
    .execute(app.admin())
    .await
    .expect("make the member a representative");

    let document = json!({ "document_type": "member_confirmation", "workplace_short_name": "W", "signature_date": "2026-01-01" });
    let uri = format!("/workplaces/{}/files", workplace.id);
    let (status, body) = app.admin_call(Method::POST, &uri, Some(document)).await;
    assert_eq!(status, StatusCode::ACCEPTED, "{body}");
    let queued = app.queued();
    assert_eq!(queued.len(), 1, "{queued:?}");
    assert!(queued[0].starts_with("NewWorkplaceDocument"), "{queued:?}");
}

// notes

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn note_create_update_delete_clear() {
    let app = TestApp::with_db().await;
    let member = app.insert_member("m", None).await;
    let thread = format!("/notes/member/{member}");

    let (status_code, body) = app
        .admin_call(Method::POST, &thread, Some(json!({ "body": " first " })))
        .await;
    assert_eq!(status_code, StatusCode::OK, "{body}");
    assert_eq!(body["body"], "first");
    assert_eq!(body["author_sub"], json!(ADMIN_SUB));
    let note = format!("{thread}/{}", body["id"].as_str().expect("note id"));

    let (status_code, body) = app
        .admin_call(Method::PATCH, &note, Some(json!({ "body": "edited" })))
        .await;
    assert_eq!(status_code, StatusCode::OK, "{body}");
    assert_eq!(body["body"], "edited");

    assert_eq!(
        app.admin_status(Method::DELETE, &note, None).await,
        StatusCode::ACCEPTED
    );

    for text in ["one", "two"] {
        app.admin_call(Method::POST, &thread, Some(json!({ "body": text })))
            .await;
    }
    assert_eq!(
        app.admin_status(Method::DELETE, &thread, None).await,
        StatusCode::ACCEPTED
    );
    let (_, list) = app.admin_call(Method::GET, &thread, None).await;
    assert_eq!(list, json!([]));
}

// session

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn session_pair_by_email() {
    let mut app = TestApp::with_db().await;
    let user = Uuid::new_v4();
    // The token's email is `<sub>@example.com`
    let member = app.insert_member(&user.to_string(), None).await;

    let token = FakeProvider::token(user, &[]);
    let (status, body) = app
        .request(
            Method::POST,
            "/session/current/pair-by-email",
            Some(&token),
            None,
        )
        .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(body["member_id"], json!(member));
    assert_eq!(
        app.queued(),
        [format!("JoinMemberGroups id: {member} sub: {user}")]
    );
}

/// Member `name` with a Keycloak account, and a token for that account
async fn member_with_token(app: &TestApp, name: &str) -> (Uuid, Uuid, String) {
    let id = app.insert_member(name, None).await;
    let sub = app.set_sub(id).await;
    (id, sub, FakeProvider::token(sub, &[]))
}

fn self_edit(email: &str) -> Value {
    json!({ "email": email, "first_name": "Member", "last_name": "m", "city": "Praha", "language": "cs" })
}

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn session_member_self_edit() {
    let mut app = TestApp::with_db().await;
    let (id, sub, token) = member_with_token(&app, "m").await;
    let (other, _, _) = member_with_token(&app, "other").await;
    sqlx::query("UPDATE members SET note = 'admins only' WHERE id = $1")
        .bind(id)
        .execute(app.admin())
        .await
        .expect("set note");
    let uri = "/session/current/member";
    let history = "SELECT count(*) FROM members_history WHERE member_id = $1";

    let (status, body) = app.request(Method::GET, uri, Some(&token), None).await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(body["id"], json!(id), "the token's member, nobody else");
    assert_eq!(
        body["note"],
        Value::Null,
        "the note is never shown to the member"
    );
    assert_eq!(body["pending_email"], Value::Null);

    // A case-only difference is the same address: saved as stored, no email change
    let (status, body) = app
        .request(
            Method::PATCH,
            uri,
            Some(&token),
            Some(&json!({
                "email": "M@Example.com",
                "first_name": "Jana",
                "last_name": "Nováková",
                "city": "Praha",
                "language": "cs",
            })),
        )
        .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(body["first_name"], "Jana");
    assert_eq!(body["email"], "m@example.com");
    assert_eq!(body["note"], Value::Null);
    assert_eq!(app.queued(), [format!("SyncCiviCrmMember id: {id}")]);
    assert_eq!(
        app.oid.calls(),
        [format!(
            "update_user_name {sub} Some(\"Jana\") Some(\"Nováková\")"
        )],
        "the new name goes to Keycloak, the email does not"
    );

    let (changed_by, source): (Uuid, String) = sqlx::query_as(
        "SELECT changed_by, change_source FROM members_history WHERE member_id = $1",
    )
    .bind(id)
    .fetch_one(app.admin())
    .await
    .expect("one history row");
    assert_eq!((changed_by, source.as_str()), (sub, "self"));
    assert_eq!(
        app.count(history, other).await,
        0,
        "other members untouched"
    );
    let note: Option<String> = sqlx::query_scalar("SELECT note FROM members WHERE id = $1")
        .bind(id)
        .fetch_one(app.admin())
        .await
        .expect("read note");
    assert_eq!(note.as_deref(), Some("admins only"));
}

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn session_member_email_change_is_confirmed_by_link() {
    let mut app = TestApp::with_db().await;
    let (id, sub, token) = member_with_token(&app, "m").await;
    let uri = "/session/current/member";

    let (status, body) = app
        .request(
            Method::PATCH,
            uri,
            Some(&token),
            Some(&self_edit(" New@Example.com ")),
        )
        .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(body["email"], "m@example.com", "kept until confirmed");
    assert_eq!(body["pending_email"], "new@example.com");
    assert_eq!(
        app.queued(),
        [
            format!("SyncCiviCrmMember id: {id}"),
            format!("MemberEmailChangeRequested id: {id}"),
        ]
    );
    assert!(
        app.oid.calls().is_empty(),
        "Keycloak waits for the confirmation"
    );

    let code: String =
        sqlx::query_scalar("SELECT code FROM member_email_changes WHERE member_id = $1")
            .bind(id)
            .fetch_one(app.admin())
            .await
            .expect("pending change");
    let confirm = format!("/session/email-change/{code}/confirm");

    let (status, location) = app.redirect(&confirm).await;
    assert_eq!(status, StatusCode::SEE_OTHER);
    assert_eq!(
        location,
        "http://localhost:3000/personal-info?email_change=confirmed"
    );
    assert_eq!(
        app.oid.calls(),
        [format!("update_user_email {sub} new@example.com")]
    );
    assert_eq!(
        app.queued(),
        [
            format!("SyncCiviCrmMember id: {id}"),
            format!("MemberEmailChanged id: {id}"),
        ]
    );

    let (status, body) = app.request(Method::GET, uri, Some(&token), None).await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(body["email"], "new@example.com");
    assert_eq!(body["pending_email"], Value::Null);
    let (old_email, source): (String, String) = sqlx::query_as(
        "SELECT email, change_source FROM members_history WHERE member_id = $1 ORDER BY changed_at DESC LIMIT 1",
    )
    .bind(id)
    .fetch_one(app.admin())
    .await
    .expect("history row of the email change");
    assert_eq!(
        (old_email.as_str(), source.as_str()),
        ("m@example.com", "self")
    );

    // The code is used up
    let (_, location) = app.redirect(&confirm).await;
    assert!(location.ends_with("?email_change=expired"), "{location}");
}

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn session_member_email_change_can_be_cancelled() {
    let mut app = TestApp::with_db().await;
    let (id, _, token) = member_with_token(&app, "m").await;

    let (status, body) = app
        .request(
            Method::PATCH,
            "/session/current/member",
            Some(&token),
            Some(&self_edit("new@example.com")),
        )
        .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    let code: String =
        sqlx::query_scalar("SELECT code FROM member_email_changes WHERE member_id = $1")
            .bind(id)
            .fetch_one(app.admin())
            .await
            .expect("pending change");
    app.queued();

    let cancel = "/session/current/member/email-change";
    let (status, body) = app
        .request(Method::DELETE, cancel, Some(&token), None)
        .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(body["email"], "m@example.com");
    assert_eq!(body["pending_email"], Value::Null);
    assert!(app.queued().is_empty(), "nothing to sync or mail");

    // The link already sent no longer works, and Keycloak was never touched
    let (_, location) = app
        .redirect(&format!("/session/email-change/{code}/confirm"))
        .await;
    assert!(location.ends_with("?email_change=expired"), "{location}");
    assert!(app.oid.calls().is_empty());

    // Nothing pending: still fine
    let (status, body) = app
        .request(Method::DELETE, cancel, Some(&token), None)
        .await;
    assert_eq!(status, StatusCode::OK, "{body}");
}

// registration

/// 1×1 PNG, see `docs/useful-examples.md`
const SIGNATURE: &str = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==";

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn registration_join_and_confirm() {
    let mut app = TestApp::with_db().await;

    let form = json!({
        "email": "applicant@example.com",
        "first_name": "Applicant",
        "last_name": "Test",
        "date_of_birth": "1990-01-01",
        "city": "Praha",
        "phone_number": "+420123456789",
        "company_name": "ACME",
        "occupation": "Engineer",
        "local": "cz",
        "signature": SIGNATURE,
    });
    let (status, body) = app
        .request(Method::POST, "/registration/join", None, Some(&form))
        .await;
    assert_eq!(status, StatusCode::ACCEPTED, "{body}");

    let (id, code): (Uuid, String) =
        sqlx::query_as("SELECT id, confirmation_token FROM registration_requests WHERE email = $1")
            .bind("applicant@example.com")
            .fetch_one(app.admin())
            .await
            .expect("application stored");
    assert_eq!(app.queued(), [format!("NewRegistrationRequest id: {id}")]);

    let (status, _) = app
        .request(
            Method::GET,
            &format!("/registration/{code}/confirm"),
            None,
            None,
        )
        .await;
    assert_eq!(status, StatusCode::FOUND);
    let confirmed = app
        .count(
            "SELECT count(*) FROM registration_requests WHERE id = $1 AND confirmed_at IS NOT NULL",
            id,
        )
        .await;
    assert_eq!(confirmed, 1);
}

// session: job history

fn names(list: &Value) -> Vec<&str> {
    list.as_array()
        .expect("list")
        .iter()
        .map(|o| o["company_name"].as_str().expect("company name"))
        .collect()
}

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn session_member_occupations() {
    let mut app = TestApp::with_db().await;
    let (id, _, token) = member_with_token(&app, "m").await;
    let application = app
        .insert_occupation(id, "Old Corp", "application", "2020-03-01", None)
        .await;
    app.insert_occupation(id, "Admin Corp", "orca", "2025-01-01", None)
        .await;
    let deleted = app
        .insert_occupation(id, "Gone", "member-panel", "2024-01-01", None)
        .await;
    sqlx::query("UPDATE occupations SET deleted_at = NOW() WHERE id = $1")
        .bind(deleted)
        .execute(app.admin())
        .await
        .expect("delete occupation");
    let uri = "/session/current/member/occupations";

    let new = json!({
        "company_name": " New s.r.o. ",
        "position": " Developer ",
        "start": "2023",
        "end": "2024-06",
    });
    let (status, body) = app
        .request(Method::POST, uri, Some(&token), Some(&new))
        .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(body["company_name"], "New s.r.o.");
    assert_eq!(body["position"], "Developer");
    assert_eq!(body["source"], "member-panel");
    assert_eq!(
        (&body["start"], &body["end"]),
        (&json!("2023"), &json!("2024-06"))
    );
    assert_eq!(app.queued(), [format!("SyncCiviCrmMember id: {id}")]);
    let own = body["id"].as_str().expect("occupation id").to_owned();

    // Only the application's and the member's own jobs, newest start first
    let (status, list) = app.request(Method::GET, uri, Some(&token), None).await;
    assert_eq!(status, StatusCode::OK, "{list}");
    assert_eq!(names(&list), ["New s.r.o.", "Old Corp"]);
    assert_eq!(list[1]["start"], "2020-03");

    // The application's job: position and dates change, the name stays
    let dates = json!({ "position": "Tester", "start": "2019-11", "end": "2023" });
    let (status, body) = app
        .request(
            Method::PATCH,
            &format!("{uri}/{application}"),
            Some(&token),
            Some(&dates),
        )
        .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(body["company_name"], "Old Corp");
    assert_eq!(body["position"], "Tester");
    assert_eq!(
        (&body["start"], &body["end"]),
        (&json!("2019-11"), &json!("2023"))
    );
    assert_eq!(app.queued(), [format!("SyncCiviCrmMember id: {id}")]);

    // Own job: name and dates; the position and end left out clear them
    let edit = json!({ "company_name": "Renamed", "start": "2023-02" });
    let (status, body) = app
        .request(
            Method::PATCH,
            &format!("{uri}/{own}"),
            Some(&token),
            Some(&edit),
        )
        .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(body["company_name"], "Renamed");
    assert_eq!(body["position"], Value::Null);
    assert_eq!(
        (&body["start"], &body["end"]),
        (&json!("2023-02"), &Value::Null)
    );
    assert_eq!(app.queued(), [format!("SyncCiviCrmMember id: {id}")]);

    let (status, body) = app
        .request(Method::DELETE, &format!("{uri}/{own}"), Some(&token), None)
        .await;
    assert_eq!(status, StatusCode::ACCEPTED, "{body}");
    assert_eq!(app.queued(), [format!("SyncCiviCrmMember id: {id}")]);
    let (_, list) = app.request(Method::GET, uri, Some(&token), None).await;
    assert_eq!(names(&list), ["Old Corp"]);
}

/// The current job, for workplace executives and the `CiviCRM` sync: ongoing
/// before ended, then latest start
#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn current_occupation_is_ongoing_then_latest_start() {
    let app = TestApp::with_db().await;
    let id = app.insert_member("m", None).await;
    app.insert_occupation(id, "Ongoing Newer", "member-panel", "2022-01-01", None)
        .await;
    app.insert_occupation(
        id,
        "Ended Later",
        "member-panel",
        "2025-01-01",
        Some("2025-06-01"),
    )
    .await;
    app.insert_occupation(id, "Ongoing", "application", "2020-01-01", None)
        .await;

    let latest = super::members::query::latest_occupation(app.admin(), id.into())
        .await
        .expect("latest occupation");
    let latest = serde_json::to_value(latest).expect("serialize");
    assert_eq!(names(&latest), ["Ongoing Newer"]);

    // Admins see the whole history, by start only
    let (status, list) = app
        .admin_call(Method::GET, &format!("/members/{id}/occupations"), None)
        .await;
    assert_eq!(status, StatusCode::OK, "{list}");
    assert_eq!(names(&list), ["Ended Later", "Ongoing Newer", "Ongoing"]);

    let synced = crate::civicrm::query::member(app.admin(), id.into())
        .await
        .expect("sync member")
        .expect("member exists");
    assert_eq!(
        synced.company_names,
        ["Ongoing Newer", "Ongoing", "Ended Later"]
    );
    assert_eq!(synced.position.as_deref(), Some("Ongoing Newer"));
}
