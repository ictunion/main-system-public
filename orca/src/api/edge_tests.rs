//! Step 5 of `docs/testing.md`: the branches handlers take besides success —
//! state conflicts (409), missing records (404), invalid input (422/400), and
//! requests refused before any handler logic (400/404/405/413/415).

use axum::http::{Method, StatusCode};
use serde_json::{Value, json};
use uuid::Uuid;

use super::test_support::{ADMIN_SUB, ALL_ROLES, ApplicationState as State, FakeProvider, TestApp};
use crate::server::oid::Role;

/// Asserts each `(method, uri, body)` answers `expected`
async fn expect_all(
    app: &TestApp,
    expected: StatusCode,
    cases: Vec<(Method, String, Option<Value>)>,
) {
    for (method, uri, body) in cases {
        let (status, response) = app.admin_call(method.clone(), &uri, body).await;
        assert_eq!(status, expected, "{method} {uri}: {response}");
    }
}

// applications

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn application_actions_in_the_wrong_state_conflict() {
    let app = TestApp::with_db().await;
    let workplace = app.insert_workplace("w").await.id;

    let table: &[(State, Method, &str)] = &[
        (State::Unverified, Method::POST, "/accept"),
        (State::Processing, Method::PATCH, "/unreject"),
        (State::Processing, Method::PATCH, "/uninvalidate"),
        (State::Processing, Method::PATCH, "/verify"),
        (State::Processing, Method::POST, "/resend-email"),
        (State::Processing, Method::DELETE, "/hard"),
        (State::Rejected, Method::DELETE, ""),
        (State::Rejected, Method::PATCH, "/invalidate"),
        (State::Rejected, Method::PATCH, "/uninvalidate"),
        (State::Rejected, Method::POST, "/accept"),
        (State::Invalid, Method::PATCH, "/invalidate"),
        (State::Invalid, Method::PATCH, "/unreject"),
        (State::Invalid, Method::POST, "/accept"),
        (State::Accepted, Method::DELETE, ""),
        (State::Accepted, Method::PATCH, "/invalidate"),
        (State::Accepted, Method::POST, "/accept"),
        (State::Accepted, Method::DELETE, "/workplace"),
        (State::Accepted, Method::PUT, "/workplace/{workplace}"),
    ];

    let mut cases = Vec::new();
    for (n, (state, method, suffix)) in table.iter().enumerate() {
        let id = app.insert_application(&format!("a{n}"), None, *state).await;
        let suffix = suffix.replace("{workplace}", &workplace.to_string());
        let body = (*method == Method::POST).then(|| json!({}));
        cases.push((method.clone(), format!("/applications/{id}{suffix}"), body));
    }
    expect_all(&app, StatusCode::CONFLICT, cases).await;
}

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn application_accept_with_taken_member_number_conflicts() {
    let app = TestApp::with_db().await;
    app.insert_member("m", None).await; // member number 1
    let id = app.insert_application("a", None, State::Processing).await;

    let uri = format!("/applications/{id}/accept");
    let status = app
        .admin_status(Method::POST, &uri, Some(json!({ "member_number": 1 })))
        .await;
    assert_eq!(status, StatusCode::CONFLICT);
    let members = app
        .count(
            "SELECT count(*) FROM members WHERE registration_request_id = $1",
            id,
        )
        .await;
    assert_eq!(members, 0, "nothing created");
}

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn application_accept_with_email_of_current_member_conflicts() {
    let mut app = TestApp::with_db().await;
    // insert_member and insert_application both use `<name>@example.com`
    app.insert_member("a", None).await;
    let past = app.insert_member("past", None).await;
    sqlx::query("UPDATE members SET left_at = NOW() WHERE id = $1")
        .bind(past)
        .execute(app.admin())
        .await
        .expect("member left");
    let taken = app.insert_application("a", None, State::Processing).await;
    let rejoining = app
        .insert_application("past", None, State::Processing)
        .await;
    let created = "SELECT count(*) FROM members WHERE registration_request_id = $1";

    let (status, body) = app
        .admin_call(
            Method::POST,
            &format!("/applications/{taken}/accept"),
            Some(json!({})),
        )
        .await;
    assert_eq!(status, StatusCode::CONFLICT, "{body}");
    assert_eq!(app.count(created, taken).await, 0, "nothing created");
    assert_eq!(app.queued(), Vec::<String>::new(), "nothing processed");

    let (status, body) = app
        .admin_call(
            Method::POST,
            &format!("/applications/{rejoining}/accept"),
            Some(json!({})),
        )
        .await;
    assert_eq!(status, StatusCode::OK, "an ex-member may rejoin: {body}");
    assert_eq!(app.count(created, rejoining).await, 1);
}

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn application_missing_records_are_404() {
    let app = TestApp::with_db().await;
    let missing = Uuid::new_v4();
    let id = app.insert_application("a", None, State::Processing).await;

    expect_all(
        &app,
        StatusCode::NOT_FOUND,
        vec![
            (Method::GET, format!("/applications/{missing}"), None),
            (Method::DELETE, format!("/applications/{missing}"), None),
            (
                Method::PATCH,
                format!("/applications/{missing}/verify"),
                None,
            ),
            (
                Method::POST,
                format!("/applications/{missing}/accept"),
                Some(json!({})),
            ),
            // unknown workplace, not a 500 from the foreign key
            (
                Method::PUT,
                format!("/applications/{id}/workplace/{missing}"),
                None,
            ),
            // no workplace assigned
            (Method::GET, format!("/applications/{id}/workplace"), None),
        ],
    )
    .await;
}

// members

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn member_actions_in_the_wrong_state_conflict() {
    let app = TestApp::with_db().await;
    let onboarded = app.insert_member("onboarded", None).await;
    let past = app.insert_member("past", None).await;
    let paired = app.insert_member("paired", None).await;
    let unpaired = app.insert_member("unpaired", None).await;
    app.set_sub(paired).await;
    for (id, column) in [(onboarded, "onboarding_finished_at"), (past, "left_at")] {
        sqlx::query(sqlx::AssertSqlSafe(format!(
            "UPDATE members SET {column} = now() WHERE id = $1"
        )))
        .bind(id)
        .execute(app.admin())
        .await
        .expect("arrange member state");
    }
    let group = Uuid::new_v4();

    expect_all(
        &app,
        StatusCode::CONFLICT,
        vec![
            (Method::PATCH, format!("/members/{onboarded}/accept"), None),
            (Method::PATCH, format!("/members/{past}/accept"), None),
            (Method::DELETE, format!("/members/{past}"), None),
            (
                Method::POST,
                format!("/members/{paired}/create_oid_account"),
                None,
            ),
            (
                Method::PUT,
                format!("/members/{unpaired}/oidc_groups/{group}"),
                None,
            ),
            (
                Method::POST,
                "/members".to_owned(),
                Some(json!({ "email": "x@example.com", "language": "cs", "member_number": 1 })),
            ),
        ],
    )
    .await;
}

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn member_invalid_input_and_missing_records() {
    let app = TestApp::with_db().await;
    let id = app.insert_member("m", None).await;
    let missing = Uuid::new_v4();

    expect_all(
        &app,
        StatusCode::UNPROCESSABLE_ENTITY,
        vec![
            (
                Method::POST,
                "/members".to_owned(),
                Some(json!({ "email": "not-an-email", "language": "cs" })),
            ),
            (Method::GET, "/members/not-a-uuid".to_owned(), None),
            (
                Method::POST,
                format!("/members/{id}/occupations"),
                Some(json!({ "company_name": " ", "position": "Engineer", "source": "orca" })),
            ),
        ],
    )
    .await;
    assert_eq!(
        app.admin_status(
            Method::PUT,
            &format!("/members/{id}/oidc_groups/not-a-uuid"),
            None
        )
        .await,
        StatusCode::BAD_REQUEST
    );
    expect_all(
        &app,
        StatusCode::NOT_FOUND,
        vec![
            (Method::GET, format!("/members/{missing}"), None),
            (Method::PATCH, format!("/members/{missing}/accept"), None),
            (Method::DELETE, format!("/members/{missing}"), None),
        ],
    )
    .await;
}

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn member_update_refusals_leave_the_member_unchanged() {
    let app = TestApp::with_db().await;
    let id = app.insert_member("m", None).await;
    let sub = app.set_sub(id).await;
    app.insert_member("other", None).await;
    let past = app.insert_member("past", None).await;
    sqlx::query("UPDATE members SET left_at = NOW() WHERE id = $1")
        .bind(past)
        .execute(app.admin())
        .await
        .expect("member left");
    let uri = format!("/members/{id}");
    let update = |email: &str, more: Value| {
        let mut body = json!({ "email": email, "language": "cs" });
        body.as_object_mut()
            .expect("object")
            .extend(more.as_object().expect("object").clone());
        Some(body)
    };

    expect_all(
        &app,
        StatusCode::UNPROCESSABLE_ENTITY,
        vec![
            (
                Method::PATCH,
                uri.clone(),
                update("not-an-email", json!({})),
            ),
            (
                Method::PATCH,
                uri.clone(),
                update("m@example.com", json!({ "language": "de" })),
            ),
            (
                Method::PATCH,
                uri.clone(),
                update("m@example.com", json!({ "date_of_birth": "2999-01-01" })),
            ),
        ],
    )
    .await;
    expect_all(
        &app,
        StatusCode::CONFLICT,
        vec![
            // A current member has it, whatever the case
            (
                Method::PATCH,
                uri.clone(),
                update("OTHER@example.com", json!({})),
            ),
            // Keycloak refuses it: the Orca change is rolled back
            (
                Method::PATCH,
                uri.clone(),
                update(FakeProvider::TAKEN_EMAIL, json!({})),
            ),
        ],
    )
    .await;
    let missing = format!("/members/{}", Uuid::new_v4());
    assert_eq!(
        app.admin_status(Method::PATCH, &missing, update("x@example.com", json!({})))
            .await,
        StatusCode::NOT_FOUND
    );

    let (_, body) = app.admin_call(Method::GET, &uri, None).await;
    assert_eq!(body["email"], "m@example.com");
    let history = "SELECT count(*) FROM members_history WHERE member_id = $1";
    assert_eq!(app.count(history, id).await, 0);

    // An ex-member's email is free to use
    let (status, body) = app
        .admin_call(Method::PATCH, &uri, update("past@example.com", json!({})))
        .await;
    assert_eq!(status, StatusCode::OK, "{body}");

    // The duplicate is refused before Keycloak is asked
    assert_eq!(
        app.oid.calls(),
        [
            format!("update_user_email {sub} {}", FakeProvider::TAKEN_EMAIL),
            format!("update_user_email {sub} past@example.com"),
            // `update` sends no names, so the saved edit clears them
            format!("update_user_name {sub} None None"),
        ]
    );
}

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn office_term_must_not_end_before_election() {
    let app = TestApp::with_db().await;
    let member = app.insert_member("m", None).await;
    let office = |elected_on: &str, term_ends_on: &str| {
        json!({
            "member_id": member,
            "title": "Chair",
            "elected_by": "Assembly",
            "elected_on": elected_on,
            "term_ends_on": term_ends_on,
        })
    };

    let status = app
        .admin_status(
            Method::POST,
            "/members/offices",
            Some(office("2026-01-01", "2025-01-01")),
        )
        .await;
    assert_eq!(status, StatusCode::UNPROCESSABLE_ENTITY);

    let (status, current) = app
        .admin_call(
            Method::POST,
            "/members/offices",
            Some(office("2026-01-01", "2099-01-01")),
        )
        .await;
    assert_eq!(status, StatusCode::OK, "{current}");
    let uri = format!(
        "/members/offices/{}",
        current["id"].as_str().expect("office id")
    );
    let status = app
        .admin_status(
            Method::PATCH,
            &uri,
            Some(json!({ "term_ends_on": "2025-01-01" })),
        )
        .await;
    assert_eq!(status, StatusCode::CONFLICT, "check constraint");

    // Past offices are read-only
    let (status, past) = app
        .admin_call(
            Method::POST,
            "/members/offices",
            Some(office("2020-01-01", "2021-01-01")),
        )
        .await;
    assert_eq!(status, StatusCode::OK, "{past}");
    let uri = format!(
        "/members/offices/{}",
        past["id"].as_str().expect("office id")
    );
    let status = app
        .admin_status(Method::PATCH, &uri, Some(json!({ "title": "Vice chair" })))
        .await;
    assert_eq!(status, StatusCode::NOT_FOUND);
}

// workplaces

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn workplace_lifecycle_out_of_order_conflicts() {
    let app = TestApp::with_db().await;
    let fresh = app.insert_workplace("fresh").await.id;
    let established = app.insert_workplace("established").await.id;
    let cancelled = app.insert_workplace("cancelled").await.id;
    for (id, action) in [(established, "establish"), (cancelled, "cancel")] {
        let status = app
            .admin_status(Method::PATCH, &format!("/workplaces/{id}/{action}"), None)
            .await;
        assert_eq!(status, StatusCode::OK, "arrange {action}");
    }

    expect_all(
        &app,
        StatusCode::CONFLICT,
        vec![
            (Method::PATCH, format!("/workplaces/{fresh}/announce"), None),
            (
                Method::PATCH,
                format!("/workplaces/{established}/establish"),
                None,
            ),
            (
                Method::PATCH,
                format!("/workplaces/{cancelled}/cancel"),
                None,
            ),
            (
                Method::PATCH,
                format!("/workplaces/{cancelled}/establish"),
                None,
            ),
        ],
    )
    .await;
}

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn workplace_member_without_keycloak_account_is_still_assigned() {
    let app = TestApp::with_db().await;
    let workplace = app.insert_workplace("w").await.id;
    let member = app.insert_member("m", None).await;

    let uri = format!("/workplaces/{workplace}/members/{member}");
    let status = app.admin_status(Method::PUT, &uri, None).await;
    assert_eq!(
        status,
        StatusCode::INTERNAL_SERVER_ERROR,
        "Keycloak push failed"
    );
    let assigned = app
        .count(
            "SELECT count(*) FROM members_workplaces WHERE member_id = $1",
            member,
        )
        .await;
    assert_eq!(assigned, 1, "stored before the Keycloak calls");
}

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn workplace_document_preconditions() {
    let app = TestApp::with_db().await;
    let without_reps = app.insert_workplace("without-reps").await.id;
    let with_rep = app.insert_workplace("with-rep").await.id;
    let rep = app.insert_member("rep", Some(with_rep)).await;
    sqlx::query(
        "UPDATE members_workplaces SET became_representative_at = now() WHERE member_id = $1",
    )
    .bind(rep)
    .execute(app.admin())
    .await
    .expect("make the member a representative");
    let confirmation = || json!({ "document_type": "member_confirmation", "workplace_short_name": "W", "signature_date": "2026-01-01" });
    let entrustment = json!({
        "document_type": "entrustment",
        "workplace_short_name": "W",
        "meeting_date": "2026-01-01",
        "signature_date": "2026-01-02",
        "company_address": "Street 1",
        "company_id": "12345678",
        "removed_member_ids": [Uuid::new_v4()],
    });

    expect_all(
        &app,
        StatusCode::CONFLICT,
        vec![
            (
                Method::POST,
                format!("/workplaces/{without_reps}/files"),
                Some(confirmation()),
            ),
            (
                Method::POST,
                format!("/workplaces/{with_rep}/files"),
                Some(entrustment),
            ),
        ],
    )
    .await;
    let status = app
        .admin_status(
            Method::POST,
            &format!("/workplaces/{}/files", Uuid::new_v4()),
            Some(confirmation()),
        )
        .await;
    assert_eq!(status, StatusCode::NOT_FOUND);
    let status = app
        .admin_status(
            Method::POST,
            &format!("/workplaces/{with_rep}/files"),
            Some(json!({ "document_type": "member_confirmation" })),
        )
        .await;
    assert_eq!(status, StatusCode::UNPROCESSABLE_ENTITY);
}

// notes

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn note_edge_cases() {
    let app = TestApp::with_db().await;
    let member = app.insert_member("m", None).await;
    let other = app.insert_member("other", None).await;
    let thread = format!("/notes/member/{member}");

    expect_all(
        &app,
        StatusCode::NOT_FOUND,
        vec![(
            Method::POST,
            format!("/notes/member/{}", Uuid::new_v4()),
            Some(json!({ "body": "text" })),
        )],
    )
    .await;
    let status = app
        .admin_status(Method::POST, &thread, Some(json!({ "body": "   " })))
        .await;
    assert_eq!(status, StatusCode::UNPROCESSABLE_ENTITY);

    let author = FakeProvider::token(Uuid::new_v4(), &[Role::ManageMembers]);
    let (status, note) = app
        .request(
            Method::POST,
            &thread,
            Some(&author),
            Some(&json!({ "body": "mine" })),
        )
        .await;
    assert_eq!(status, StatusCode::OK, "{note}");
    let note_id = note["id"].as_str().expect("note id");
    let edit = json!({ "body": "edited" });

    // Reached through another member's thread
    let status = app
        .admin_status(
            Method::PATCH,
            &format!("/notes/member/{other}/{note_id}"),
            Some(edit.clone()),
        )
        .await;
    assert_eq!(status, StatusCode::NOT_FOUND);

    // Someone else's note needs `manage-notes`
    let colleague = FakeProvider::token(Uuid::new_v4(), &[Role::ManageMembers]);
    let (status, _) = app
        .request(
            Method::PATCH,
            &format!("{thread}/{note_id}"),
            Some(&colleague),
            Some(&edit),
        )
        .await;
    assert_eq!(status, StatusCode::FORBIDDEN);
    let status = app
        .admin_status(Method::PATCH, &format!("{thread}/{note_id}"), Some(edit))
        .await;
    assert_eq!(status, StatusCode::OK, "admin holds manage-notes");
}

// session

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn session_pair_by_email_edge_cases() {
    let app = TestApp::with_db().await;
    let paired = Uuid::new_v4();
    let member = app.insert_member(&paired.to_string(), None).await;
    sqlx::query("UPDATE members SET sub = $1 WHERE id = $2")
        .bind(paired)
        .bind(member)
        .execute(app.admin())
        .await
        .expect("pair the member");

    for (user, expected) in [
        (paired, StatusCode::CONFLICT),
        // no member with the token's email
        (Uuid::new_v4(), StatusCode::NOT_FOUND),
    ] {
        let token = FakeProvider::token(user, &[]);
        let (status, body) = app
            .request(
                Method::POST,
                "/session/current/pair-by-email",
                Some(&token),
                None,
            )
            .await;
        assert_eq!(status, expected, "{body}");
    }
}

// registration

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn registration_invalid_input() {
    let mut app = TestApp::with_db().await;
    let form = |email: &str, signature: &str| {
        json!({
            "email": email,
            "first_name": "Applicant",
            "last_name": "Test",
            "date_of_birth": "1990-01-01",
            "city": "Praha",
            "phone_number": "+420123456789",
            "company_name": "ACME",
            "occupation": "Engineer",
            "local": "cz",
            "signature": signature,
        })
    };

    for body in [
        form("not-an-email", "data:image/png;base64,iVBORw0KGgo="),
        // valid base64, but not an image
        form("a@example.com", "data:image/png;base64,aGVsbG8="),
    ] {
        let (status, response) = app
            .request(Method::POST, "/registration/join", None, Some(&body))
            .await;
        assert_eq!(status, StatusCode::UNPROCESSABLE_ENTITY, "{response}");
    }
    assert_eq!(app.queued(), Vec::<String>::new(), "nothing processed");

    // Unknown codes redirect too, so they can't be probed
    let (status, _) = app
        .request(Method::GET, "/registration/unknown/confirm", None, None)
        .await;
    assert_eq!(status, StatusCode::FOUND);
}

// refused before the handler reads the database

#[tokio::test]
async fn unknown_route_and_method_answer_json_errors() {
    let app = TestApp::without_db();
    for (method, uri, expected) in [
        (Method::GET, "/no-such-route", StatusCode::NOT_FOUND),
        (Method::DELETE, "/status", StatusCode::METHOD_NOT_ALLOWED),
    ] {
        let (status, response) = app.admin_call(method.clone(), uri, None).await;
        assert_eq!(status, expected, "{method} {uri}");
        assert_eq!(response["error"]["code"], expected.as_u16(), "{response}");
    }
}

#[tokio::test]
async fn unreadable_json_bodies_are_refused() {
    let app = TestApp::without_db();
    let token = FakeProvider::token(ADMIN_SUB, ALL_ROLES);
    let json = Some("application/json");
    // a JSON string one byte over the 1 MiB test limit
    let too_big = format!("\"{}\"", "a".repeat(1_048_575));

    for (content_type, body, expected) in [
        (json, "{".to_owned(), StatusCode::BAD_REQUEST),
        (None, "{}".to_owned(), StatusCode::UNSUPPORTED_MEDIA_TYPE),
        (
            Some("text/plain"),
            "{}".to_owned(),
            StatusCode::UNSUPPORTED_MEDIA_TYPE,
        ),
        (json, too_big, StatusCode::PAYLOAD_TOO_LARGE),
    ] {
        let (status, response) = app
            .send_raw(Method::POST, "/members", Some(&token), content_type, body)
            .await;
        assert_eq!(status, expected, "{content_type:?}: {response}");
        assert_eq!(response["error"]["code"], expected.as_u16(), "{response}");
    }
}

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn member_email_refuses_broken_template_and_missing_address() {
    let mut app = TestApp::with_db().await;
    let id = app.insert_member("m", None).await;
    let uri = format!("/members/{id}/send_email");

    let broken = json!({ "subject": "S", "body": "{{#if name}} unclosed", "variables": {} });
    let (status, response) = app.admin_call(Method::POST, &uri, Some(broken)).await;
    assert_eq!(status, StatusCode::UNPROCESSABLE_ENTITY, "{response}");

    // members.email is NOT NULL; a blank address counts as missing
    sqlx::query("UPDATE members SET email = '' WHERE id = $1")
        .bind(id)
        .execute(app.admin())
        .await
        .expect("blank email");
    let valid = json!({ "subject": "S", "body": "Hello", "variables": {} });
    let (status, response) = app.admin_call(Method::POST, &uri, Some(valid)).await;
    assert_eq!(status, StatusCode::UNPROCESSABLE_ENTITY, "{response}");
    assert_eq!(
        response["error"]["description"],
        "Member has no email address"
    );

    assert_eq!(app.queued(), Vec::<String>::new(), "nothing queued");
}

#[tokio::test]
async fn missing_dues_email_refuses_non_png_attachment() {
    let mut app = TestApp::without_db();
    let uri = format!("/members/{}/send_missing_dues_email", Uuid::new_v4());
    for qr_png in [
        "",
        "not a data url",
        // valid base64, but not a PNG
        "data:image/png;base64,aGVsbG8=",
        // a PNG, but declared as JPEG
        "data:image/jpeg;base64,iVBORw0KGgo=",
    ] {
        let body = json!({ "subject": "S", "body": "B", "variables": {}, "qr_png": qr_png });
        let status = app.admin_status(Method::POST, &uri, Some(body)).await;
        assert_eq!(status, StatusCode::UNPROCESSABLE_ENTITY, "{qr_png}");
    }
    assert_eq!(app.queued(), Vec::<String>::new(), "nothing queued");
}

#[tokio::test]
async fn oidc_group_lookup_bad_requests() {
    let app = TestApp::without_db();
    for (group, description) in [
        ("not-a-uuid".to_owned(), "Group ID needs to be valid UUID"),
        (
            FakeProvider::MISSING_GROUP.to_string(),
            "OIDC group not found",
        ),
    ] {
        let (status, response) = app
            .admin_call(Method::GET, &format!("/oidc/{group}"), None)
            .await;
        assert_eq!(status, StatusCode::BAD_REQUEST, "{group}: {response}");
        assert_eq!(response["error"]["description"], description);
    }
}

#[tokio::test]
async fn routes_are_404_when_keycloak_is_not_configured() {
    let app = TestApp::without_keycloak();
    let status = app.admin_status(Method::GET, "/members", None).await;
    assert_eq!(status, StatusCode::NOT_FOUND);
}

// session: self-service edit

/// A pending email change of a new member, its code and the member's token
async fn pending_email_change(app: &mut TestApp, name: &str, new_email: &str) -> (Uuid, String) {
    let id = app.insert_member(name, None).await;
    let sub = app.set_sub(id).await;
    let token = FakeProvider::token(sub, &[]);
    let edit = json!({ "email": new_email, "language": "cs" });
    let (status, body) = app
        .request(
            Method::PATCH,
            "/session/current/member",
            Some(&token),
            Some(&edit),
        )
        .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    app.drain_queue();
    let code = sqlx::query_scalar("SELECT code FROM member_email_changes WHERE member_id = $1")
        .bind(id)
        .fetch_one(app.admin())
        .await
        .expect("pending change");
    (id, code)
}

async fn email_of(app: &TestApp, id: Uuid) -> String {
    sqlx::query_scalar("SELECT email FROM members WHERE id = $1")
        .bind(id)
        .fetch_one(app.admin())
        .await
        .expect("read email")
}

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn session_member_only_for_current_members() {
    let app = TestApp::with_db().await;
    let uri = "/session/current/member";
    let edit = json!({ "email": "x@example.com", "language": "cs" });

    // No member paired with the account
    let stranger = FakeProvider::token(Uuid::new_v4(), &[]);
    // A member who left
    let left = app.insert_member("left", None).await;
    let left_sub = app.set_sub(left).await;
    sqlx::query("UPDATE members SET left_at = NOW() WHERE id = $1")
        .bind(left)
        .execute(app.admin())
        .await
        .expect("member left");
    let left_token = FakeProvider::token(left_sub, &[]);

    for token in [&stranger, &left_token] {
        let (status, body) = app.request(Method::GET, uri, Some(token), None).await;
        assert_eq!(status, StatusCode::NOT_FOUND, "{body}");
        let (status, body) = app
            .request(Method::PATCH, uri, Some(token), Some(&edit))
            .await;
        assert_eq!(status, StatusCode::NOT_FOUND, "{body}");
        let (status, body) = app
            .request(
                Method::GET,
                "/session/current/member/occupations",
                Some(token),
                None,
            )
            .await;
        assert_eq!(status, StatusCode::NOT_FOUND, "{body}");
    }
    assert_eq!(email_of(&app, left).await, "left@example.com");
}

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn session_member_email_change_refusals() {
    let mut app = TestApp::with_db().await;
    let other = app.insert_member("other", None).await;

    // Email of another current member: refused when asked
    let id = app.insert_member("m", None).await;
    let sub = app.set_sub(id).await;
    let token = FakeProvider::token(sub, &[]);
    let edit = json!({ "email": "Other@example.com", "language": "cs" });
    let (status, body) = app
        .request(
            Method::PATCH,
            "/session/current/member",
            Some(&token),
            Some(&edit),
        )
        .await;
    assert_eq!(status, StatusCode::CONFLICT, "{body}");

    // Taken between asking and confirming: nothing changes, the code is used up
    let (id, code) = pending_email_change(&mut app, "a", "free@example.com").await;
    sqlx::query("UPDATE members SET email = 'free@example.com' WHERE id = $1")
        .bind(other)
        .execute(app.admin())
        .await
        .expect("other member takes the address");
    let confirm = format!("/session/email-change/{code}/confirm");
    let (_, location) = app.redirect(&confirm).await;
    assert!(location.ends_with("?email_change=taken"), "{location}");
    assert_eq!(email_of(&app, id).await, "a@example.com");
    let (_, location) = app.redirect(&confirm).await;
    assert!(location.ends_with("?email_change=expired"), "{location}");

    // Another Keycloak account has it: rolled back, the link stays usable
    let (id, code) = pending_email_change(&mut app, "b", FakeProvider::TAKEN_EMAIL).await;
    let confirm = format!("/session/email-change/{code}/confirm");
    let (_, location) = app.redirect(&confirm).await;
    assert!(location.ends_with("?email_change=taken"), "{location}");
    assert_eq!(email_of(&app, id).await, "b@example.com");
    let (_, location) = app.redirect(&confirm).await;
    assert!(location.ends_with("?email_change=taken"), "{location}");

    // Older than 24 hours
    let (id, code) = pending_email_change(&mut app, "c", "late@example.com").await;
    sqlx::query("UPDATE member_email_changes SET created_at = NOW() - INTERVAL '25 hours' WHERE member_id = $1")
        .bind(id)
        .execute(app.admin())
        .await
        .expect("age the request");
    let (_, location) = app
        .redirect(&format!("/session/email-change/{code}/confirm"))
        .await;
    assert!(location.ends_with("?email_change=expired"), "{location}");
    assert_eq!(email_of(&app, id).await, "c@example.com");

    // Unknown code
    let (status, location) = app.redirect("/session/email-change/nope/confirm").await;
    assert_eq!(status, StatusCode::SEE_OTHER);
    assert!(location.ends_with("?email_change=expired"), "{location}");
}

// session: job history

async fn self_call(
    app: &TestApp,
    token: &str,
    method: Method,
    path: String,
    body: Option<Value>,
) -> (StatusCode, Value) {
    app.request(method, &path, Some(token), body.as_ref()).await
}

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn session_member_occupation_refusals() {
    let app = TestApp::with_db().await;
    let id = app.insert_member("m", None).await;
    let token = FakeProvider::token(app.set_sub(id).await, &[]);
    let other = app.insert_member("other", None).await;
    let uri = "/session/current/member/occupations";
    let application = app
        .insert_occupation(id, "Old Corp", "application", "2020-03-01", None)
        .await;
    let own = app
        .insert_occupation(id, "Own", "member-panel", "2021-01-01", None)
        .await;
    let admins = app
        .insert_occupation(id, "Admin Corp", "orca", "2022-01-01", None)
        .await;
    let others = app
        .insert_occupation(other, "Other's", "member-panel", "2022-01-01", None)
        .await;
    let deleted = app
        .insert_occupation(id, "Gone", "member-panel", "2024-01-01", None)
        .await;
    sqlx::query("UPDATE occupations SET deleted_at = NOW() WHERE id = $1")
        .bind(deleted)
        .execute(app.admin())
        .await
        .expect("delete occupation");
    let dates = json!({ "start": "2021" });

    // The application's company name is fixed; the member's own job needs one
    let rename = json!({ "company_name": "Renamed", "start": "2021" });
    let (status, body) = self_call(
        &app,
        &token,
        Method::PATCH,
        format!("{uri}/{application}"),
        Some(rename),
    )
    .await;
    assert_eq!(status, StatusCode::UNPROCESSABLE_ENTITY, "{body}");
    let (status, body) = self_call(
        &app,
        &token,
        Method::PATCH,
        format!("{uri}/{own}"),
        Some(dates.clone()),
    )
    .await;
    assert_eq!(status, StatusCode::UNPROCESSABLE_ENTITY, "{body}");
    let (status, body) = self_call(
        &app,
        &token,
        Method::DELETE,
        format!("{uri}/{application}"),
        None,
    )
    .await;
    assert_eq!(status, StatusCode::CONFLICT, "{body}");
    let (_, list) = self_call(&app, &token, Method::GET, uri.to_owned(), None).await;
    let names: Vec<&str> = list
        .as_array()
        .expect("list")
        .iter()
        .map(|o| o["company_name"].as_str().expect("company name"))
        .collect();
    assert_eq!(names, ["Own", "Old Corp"], "nothing changed");

    // Admins' jobs, another member's, deleted ones and unknown ids are not there
    for hidden in [admins, others, deleted, Uuid::new_v4()] {
        let (status, body) = self_call(
            &app,
            &token,
            Method::PATCH,
            format!("{uri}/{hidden}"),
            Some(dates.clone()),
        )
        .await;
        assert_eq!(status, StatusCode::NOT_FOUND, "{body}");
        let (status, body) = self_call(
            &app,
            &token,
            Method::DELETE,
            format!("{uri}/{hidden}"),
            None,
        )
        .await;
        assert_eq!(status, StatusCode::NOT_FOUND, "{body}");
    }
}

#[tokio::test]
#[ignore = "needs postgres, see docs/testing.md"]
async fn session_member_occupation_invalid_input() {
    let app = TestApp::with_db().await;
    let id = app.insert_member("m", None).await;
    let token = FakeProvider::token(app.set_sub(id).await, &[]);
    let uri = "/session/current/member/occupations";
    let own = app
        .insert_occupation(id, "Own", "member-panel", "2021-01-01", None)
        .await;

    for invalid in [
        json!({ "company_name": "X", "start": "2026-05", "end": "2026-04" }),
        json!({ "company_name": "X", "start": "2026", "end": "2025" }),
        json!({ "company_name": "X", "start": "2026-05-12" }),
        json!({ "company_name": "X", "start": "05/2026" }),
        json!({ "company_name": "X" }),
        json!({ "company_name": "  ", "start": "2026" }),
        json!({ "start": "2026" }),
    ] {
        let (status, body) = self_call(
            &app,
            &token,
            Method::POST,
            uri.to_owned(),
            Some(invalid.clone()),
        )
        .await;
        assert_eq!(
            status,
            StatusCode::UNPROCESSABLE_ENTITY,
            "{invalid}: {body}"
        );
    }
    let (status, body) = self_call(
        &app,
        &token,
        Method::PATCH,
        format!("{uri}/{own}"),
        Some(json!({ "company_name": "Own", "start": "2026", "end": "2025-12" })),
    )
    .await;
    assert_eq!(status, StatusCode::UNPROCESSABLE_ENTITY, "{body}");

    // An end period overlapping the start period is fine
    let overlap = json!({ "company_name": "X", "start": "2026-05", "end": "2026" });
    let (status, body) = self_call(&app, &token, Method::POST, uri.to_owned(), Some(overlap)).await;
    assert_eq!(status, StatusCode::OK, "{body}");
}
