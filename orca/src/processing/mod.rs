//! This is done using `tokio::sync::mpsc` channels
//! We spam to run outside of request processing threads (workers).
//! This also might be called `queue` or `worker`
use phf::phf_map;

use chrono::NaiveDate;
use tokio::fs;
use tokio::io::{self, AsyncWriteExt};
use tokio::process;
use tokio::sync::mpsc;
use tokio::sync::mpsc::Sender;

use lettre::{
    AsyncSmtpTransport, AsyncTransport, Message, Tokio1Executor, address, message::Attachment,
    message::Mailbox, message::MultiPart, message::SinglePart,
    transport::smtp::authentication::Credentials,
};
use log::{error, info, warn};
use std::process::{ExitStatus, Stdio};
use thiserror::Error;

pub(crate) mod query;
pub mod workplace_documents;

use crate::civicrm::CiviCrm;
use crate::config::Config;
use crate::config::templates;
use crate::data::{Id, Member, RegistrationRequest, Workplace};
use crate::db::DbPool;
use crate::media::{ImageData, TexEscape};
use crate::newsletter::Newsletter;
use crate::server::oid::{JwtToken, Provider};
use uuid::Uuid;

#[derive(Debug)]
pub struct EmailChange {
    pub member_id: Id<Member>,
    pub first_name: Option<String>,
    pub language: Option<String>,
    pub old_email: String,
    pub new_email: String,
}

/// Email change a member asked for in the members panel, to be confirmed from
/// the new address
#[derive(Debug)]
pub struct EmailChangeRequest {
    pub member_id: Id<Member>,
    pub first_name: Option<String>,
    pub language: Option<String>,
    pub new_email: String,
    pub code: String,
}

#[derive(Debug)]
pub enum Command {
    NewRegistrationRequest(Id<RegistrationRequest>, ImageData),
    ResentRegistrationEmail(Id<RegistrationRequest>),
    SendEmailAsTreasurer(String, String, String, String),
    /// Missing dues email with the QR Platba PNG attached; replies and a Bcc copy go to the fees inbox
    /// Logged in `member_reminders` once sent.
    SendMissingDuesEmail {
        member_id: Id<Member>,
        full_name: String,
        subject: String,
        email: String,
        message_mjml: String,
        qr_png: Vec<u8>,
        sent_by_sub: Uuid,
        sent_by_name: String,
    },
    /// Create the member's Keycloak account. With the accepting admin's token, the member
    /// is then sent to newsletter-system, `keycloak_sub` included; without one (startup
    /// backfill, manual account creation) newsletter-system's daily sync picks it up.
    NewMemberCreated(Id<Member>, Option<JwtToken>),
    /// Member got paired with an existing Keycloak account (`sub`): join the members
    /// group and their workplace groups, as `NewMemberCreated` does for a new account
    JoinMemberGroups(Id<Member>, Uuid),
    SendNotificationToTreasurer,
    /// Tell the old and the new address that a member's email changed
    MemberEmailChanged(EmailChange),
    /// Send the confirmation link of a requested email change to the new address
    MemberEmailChangeRequested(EmailChangeRequest),
    NewWorkplaceDocument(Id<Workplace>, workplace_documents::WorkplaceDocument),
    /// Push the member's current state to `CiviCRM` (also handles a member who left)
    SyncCiviCrmMember(Id<Member>),
    /// Workplace renamed: rename its `CiviCRM` Organization, if it has one
    RenameCiviCrmWorkplace(Id<Workplace>, String),
}

impl std::fmt::Display for Command {
    fn fmt(&self, f: &mut std::fmt::Formatter) -> Result<(), std::fmt::Error> {
        match self {
            Self::NewRegistrationRequest(id, _) => {
                write!(f, "NewRegistrationRequest id: {id}")
            }
            Self::ResentRegistrationEmail(id) => {
                write!(f, "ResentRegistrationEmail id: {id}")
            }
            Self::SendEmailAsTreasurer(_, _, email, _) => {
                write!(f, "SendEmailAsTreasurer to member with email: {email}")
            }
            Self::SendMissingDuesEmail { email, .. } => {
                write!(f, "SendMissingDuesEmail to member with email: {email}")
            }
            Self::NewMemberCreated(id, _) => {
                write!(f, "NewMemberCreated id: {id}")
            }
            Self::JoinMemberGroups(id, sub) => {
                write!(f, "JoinMemberGroups id: {id} sub: {sub}")
            }
            Self::SendNotificationToTreasurer => {
                write!(f, "SendNotificationToTreasurer")
            }
            Self::MemberEmailChanged(change) => {
                write!(f, "MemberEmailChanged id: {}", change.member_id)
            }
            Self::MemberEmailChangeRequested(request) => {
                write!(f, "MemberEmailChangeRequested id: {}", request.member_id)
            }
            Self::SyncCiviCrmMember(id) => write!(f, "SyncCiviCrmMember id: {id}"),
            Self::RenameCiviCrmWorkplace(id, _) => {
                write!(f, "RenameCiviCrmWorkplace id: {id}")
            }
            Self::NewWorkplaceDocument(id, document) => {
                write!(
                    f,
                    "NewWorkplaceDocument {} workplace id: {id}",
                    document.name()
                )
            }
        }
    }
}

#[derive(Clone)]
pub struct QueueSender(pub(crate) Sender<Command>);

#[derive(Debug, Error)]
pub enum SenderError {
    #[error(transparent)]
    Mpsc(#[from] mpsc::error::SendError<Command>),
}

impl QueueSender {
    pub async fn send(&self, cmd: Command) -> Result<(), SenderError> {
        self.0.send(cmd).await.map_err(SenderError::Mpsc)
    }

    /// Enqueue a `CiviCRM` sync of the member. Never fails the caller's action:
    /// errors are only logged.
    pub async fn sync_civicrm_member(&self, member_id: Id<Member>) {
        if let Err(err) = self.send(Command::SyncCiviCrmMember(member_id)).await {
            error!("Failed to enqueue CiviCRM sync of member {member_id}: {err}");
        }
    }
}

pub fn start(
    config: &Config,
    db_pool: DbPool,
    oid_provider: &Provider,
    newsletter: Newsletter,
) -> QueueSender {
    let (sender, mut receiver) = mpsc::channel::<Command>(config.processing_queue_size);
    let our_conf = config.clone();
    let cloned_oid_provider = oid_provider.clone();
    let civicrm = CiviCrm::new(
        config.civicrm_host.as_deref(),
        config.civicrm_api_sync_key.as_deref(),
    );

    if config.keycloak_members_group_id.is_none() {
        warn!(
            "keycloak_members_group_id is not configured (or not a UUID): members won't be added to the Keycloak members group"
        );
    }

    info!("Starting processing queue");
    tokio::spawn(async move {
        while let Some(cmd) = receiver.recv().await {
            let cmd_info = cmd.to_string();
            info!("Processiong command: {cmd_info}");
            match process(
                cmd,
                &our_conf,
                &db_pool,
                &cloned_oid_provider,
                civicrm.as_ref(),
                &newsletter,
            )
            .await
            {
                Ok(()) => info!("Command processed successfully"),
                Err(err) => error!("Processing of cmd: {cmd_info} failed with: {err:?}"),
            }
        }
    });

    QueueSender(sender)
}

pub async fn ensure_member_subs(db_pool: &DbPool, queue: &QueueSender) {
    match query::get_members_without_sub(db_pool).await {
        Ok(members) => {
            info!(
                "Ensuring OID subs for {} member(s) without sub",
                members.len()
            );
            for member_id in members {
                if let Err(e) = queue.send(Command::NewMemberCreated(member_id, None)).await {
                    error!("Failed to enqueue NewMemberCreated for member {member_id}: {e}");
                }
            }
        }
        Err(e) => error!("Failed to load members without sub: {e:?}"),
    }
}

#[derive(Debug, Error)]
enum ProcessingError {
    #[error("IO Error: {0}")]
    Io(#[from] io::Error),
    #[error("SQL Error: {0}")]
    Sql(#[from] sqlx::Error),
    #[error("Wrong e-mail address: {0}")]
    EmailAddress(#[from] address::AddressError),
    #[error("Failed rendering e-mail template: {0}")]
    EmailRendering(#[from] handlebars::RenderError),
    #[error("E-Mail client error: {0}")]
    Lettre(#[from] lettre::error::Error),
    #[error("SMTP error: {0}")]
    Smtp(#[from] lettre::transport::smtp::Error),
    #[error("Confirmation token missing")]
    MissingConfirmationToken,
    #[error("Failed to parse MJML template: {0}")]
    MjmlParse(String),
    #[error("Failed to render MJML template: {0}")]
    MjmlRender(String),
    #[error("OID provider error: {0}")]
    Oid(#[from] crate::server::oid::Error),
    #[error("TeX exited with: {0}")]
    Tex(ExitStatus),
    #[error("union_chairperson_member_id is not configured")]
    MissingChairpersonMemberId,
    #[error("Workplace {0} has no representatives")]
    NoRepresentatives(Id<Workplace>),
    #[error("union_chairperson_email is not configured")]
    MissingChairpersonEmail,
    #[error("union_chairperson_signature is not configured")]
    MissingChairpersonSignature,
    #[error("{0}")]
    CiviCrm(#[from] crate::civicrm::Error),
}

async fn process(
    command: Command,
    config: &Config,
    db_pool: &DbPool,
    oid_provider: &Provider,
    civicrm: Option<&CiviCrm>,
    newsletter: &Newsletter,
) -> Result<(), ProcessingError> {
    use Command::{
        JoinMemberGroups, MemberEmailChangeRequested, MemberEmailChanged, NewMemberCreated,
        NewRegistrationRequest, NewWorkplaceDocument, RenameCiviCrmWorkplace,
        ResentRegistrationEmail, SendEmailAsTreasurer, SendMissingDuesEmail,
        SendNotificationToTreasurer, SyncCiviCrmMember,
    };

    match command {
        NewRegistrationRequest(reg_id, signature) => {
            process_new_registration(reg_id, signature, config, db_pool).await?;
        }
        ResentRegistrationEmail(reg_id) => {
            let application_details = query::query_registration(db_pool, reg_id).await?;
            let pdf_data = query::fetch_registration_pdf(db_pool, reg_id).await?;

            send_verification_email(config, db_pool, &application_details, pdf_data).await?;
        }
        SendEmailAsTreasurer(full_name, subject, email, message_mjml) => {
            let message_html = render_mjml(&message_mjml)?;

            let sender_info: Mailbox = format!(
                "{} <{}>",
                config.email_sender_name.clone().unwrap_or_default(),
                config.email_sender_email
            )
            .parse()?;

            let reply_info: Mailbox = format!(
                "{} <{}>",
                config.treasurer_reply_name, config.treasurer_reply_email
            )
            .parse()?;

            let message = Message::builder()
                .from(sender_info.clone())
                .reply_to(reply_info.clone())
                .to(format!("{full_name} <{email}>").parse()?)
                .bcc(reply_info.clone())
                .subject(subject)
                .multipart(MultiPart::related().singlepart(SinglePart::html(message_html)))?;
            send_email(config, message).await?;
        }
        SendMissingDuesEmail {
            member_id,
            full_name,
            subject,
            email,
            message_mjml,
            qr_png,
            sent_by_sub,
            sent_by_name,
        } => {
            send_missing_dues_email(config, &full_name, subject, &email, &message_mjml, qr_png)
                .await?;
            query::insert_missing_dues_reminder(
                db_pool,
                member_id,
                &email,
                sent_by_sub,
                &sent_by_name,
            )
            .await?;
        }
        NewMemberCreated(member_id, token) => {
            process_new_member_created(
                member_id,
                token.as_ref(),
                config,
                db_pool,
                oid_provider,
                newsletter,
            )
            .await?;
        }
        JoinMemberGroups(member_id, sub) => {
            join_member_groups(member_id, sub, config, db_pool, oid_provider).await?;
        }
        SendNotificationToTreasurer => {
            process_confirmation_email_for_treasurer(config).await?;
        }
        MemberEmailChanged(change) => {
            process_email_changed(&change, config).await?;
        }
        MemberEmailChangeRequested(request) => {
            process_email_change_requested(&request, config).await?;
        }
        NewWorkplaceDocument(workplace_id, document) => {
            workplace_documents::process_new_document(workplace_id, &document, config, db_pool)
                .await?;
        }
        // CiviCRM not configured: nothing to do
        SyncCiviCrmMember(member_id) => {
            if let Some(civicrm) = civicrm {
                let outcome = civicrm.sync_member(db_pool, member_id).await?;
                info!("CiviCRM: member {member_id} {outcome:?}");
            }
        }
        RenameCiviCrmWorkplace(workplace_id, name) => {
            if let Some(civicrm) = civicrm {
                civicrm.rename_workplace(workplace_id.into(), &name).await?;
            }
        }
    }

    Ok(())
}

async fn process_new_member_created(
    member_id: Id<Member>,
    token: Option<&JwtToken>,
    config: &Config,
    db_pool: &DbPool,
    oid_provider: &Provider,
    newsletter: &Newsletter,
) -> Result<(), ProcessingError> {
    let oid_user = query::get_member_for_oid(db_pool, member_id).await?;

    let sub_uuid = match oid_provider.create_user(&oid_user).await {
        Ok(uuid) => uuid,
        Err(crate::server::oid::Error::Proxy(status)) if status.as_u16() == 409 => {
            info!("Keycloak user already exists for member {member_id}, looking up by email");
            let matching = oid_provider
                .get_matching_users(oid_user.email.clone())
                .await?;
            matching.first().map(|u| u.id).ok_or_else(|| {
                crate::server::oid::Error::Parsing(format!(
                    "No Keycloak user found for email of member {member_id}"
                ))
            })?
        }
        Err(e) => return Err(e.into()),
    };

    query::assign_member_oid_sub(db_pool, member_id, sub_uuid).await?;

    // Sent only now so the first payload already carries `keycloak_sub`
    if let Some(token) = token {
        newsletter.create_member(db_pool, token, member_id).await;
    }

    join_member_groups(member_id, sub_uuid, config, db_pool, oid_provider).await
}

/// Add the member's Keycloak account to the members group and to the groups of the
/// workplaces they were assigned to before the account was known. Keycloak's group
/// `PUT` is idempotent, so running it for an account already in a group is harmless.
async fn join_member_groups(
    member_id: Id<Member>,
    sub: Uuid,
    config: &Config,
    db_pool: &DbPool,
    oid_provider: &Provider,
) -> Result<(), ProcessingError> {
    if let Some(group_id) = config.keycloak_members_group_id {
        oid_provider
            .connect_keycloak_user_and_group(sub, group_id)
            .await?;
    }

    for group_id in query::list_member_workplace_group_ids(db_pool, member_id).await? {
        oid_provider
            .connect_keycloak_user_and_group(sub, group_id)
            .await?;
    }

    Ok(())
}

async fn send_missing_dues_email(
    config: &Config,
    full_name: &str,
    subject: String,
    email: &str,
    message_mjml: &str,
    qr_png: Vec<u8>,
) -> Result<(), ProcessingError> {
    let message_html = render_mjml(message_mjml)?;

    let sender_info: Mailbox = format!(
        "{} <{}>",
        config.email_sender_name.clone().unwrap_or_default(),
        config.email_sender_email
    )
    .parse()?;
    let fees_inbox: Mailbox = config.missing_dues_email_inbox.parse()?;

    let message = Message::builder()
        .from(sender_info)
        .reply_to(fees_inbox.clone())
        .to(format!("{full_name} <{email}>").parse()?)
        .bcc(fees_inbox)
        .subject(subject)
        .multipart(
            MultiPart::mixed()
                .singlepart(SinglePart::html(message_html))
                .singlepart(
                    Attachment::new(String::from("qr-platba.png"))
                        // This should never fail, the content type is a constant
                        .body(qr_png, "image/png".parse().unwrap()),
                ),
        )?;
    send_email(config, message).await
}

fn render_mjml(message_mjml: &str) -> Result<String, ProcessingError> {
    let opts = mrml::prelude::render::RenderOptions::default();
    mrml::parse(message_mjml)
        .map_err(|e| ProcessingError::MjmlParse(e.to_string()))?
        .element
        .render(&opts)
        .map_err(|e| ProcessingError::MjmlRender(e.to_string()))
}

async fn send_email(config: &Config, message: Message) -> Result<(), ProcessingError> {
    let creds = Credentials::new(config.smtp_user.clone(), config.smtp_password.clone());
    // A URL (e.g. `smtp://localhost:1025` for local Mailpit) picks port and TLS; a bare host is an implicit-TLS relay.
    let builder = if config.smtp_host.contains("://") {
        AsyncSmtpTransport::<Tokio1Executor>::from_url(&config.smtp_host)?
    } else {
        AsyncSmtpTransport::<Tokio1Executor>::relay(&config.smtp_host)?
    };
    let mailer: AsyncSmtpTransport<Tokio1Executor> = builder.credentials(creds).build();

    mailer.send(message).await?;
    Ok(())
}

async fn process_new_registration(
    reg_id: Id<RegistrationRequest>,
    signature: ImageData,
    config: &Config,
    db_pool: &DbPool,
) -> Result<(), ProcessingError> {
    // Prepare directory & image data for processing
    let processing_dir = format!("data/registration_requests/{reg_id}");
    fs::create_dir_all(&processing_dir).await?;
    signature
        .write_to_disk(&processing_dir, "signature")
        .await?;

    // Query for detail information about member
    // in theory we could also pass this in the command
    // but doing it this way means that all triggers & defaults etc are 100% applied to the data
    let application_details = query::query_registration(db_pool, reg_id).await?;

    // Generate PDF
    let pdf_data = print_pdf(config, &application_details, &processing_dir).await?;
    query::insert_registration_pdf(db_pool, reg_id, &pdf_data).await?;

    send_verification_email(config, db_pool, &application_details, pdf_data).await?;

    // We do this only if notification email is configured
    if let Some(notification_email) = &config.notification_email {
        let message = prepare_new_application_notification_message(
            config,
            notification_email,
            &application_details,
        )?;
        send_email(config, message).await?;
    }

    // Remove directory containing data for processing
    fs::remove_dir_all(processing_dir).await?;

    Ok(())
}

async fn process_confirmation_email_for_treasurer(config: &Config) -> Result<(), ProcessingError> {
    info!("Send notification email to the treasurer",);

    let sender_info: Mailbox = format!(
        "{} <{}>",
        config.email_sender_name.clone().unwrap_or_default(),
        config.email_sender_email
    )
    .parse()?;

    let to_info: Mailbox = format!(
        "{} <{}>",
        config.treasurer_reply_name, config.treasurer_reply_email
    )
    .parse()?;

    let subject = "New members to be processed";

    let renderer = config
        .templates
        .renderer(&templates::TREASURER_NOTIFICATION, "default");

    let message_html = config.templates.render(&renderer)?;

    let message = Message::builder()
        .from(sender_info.clone())
        .reply_to(sender_info)
        .to(to_info)
        .subject(subject)
        .multipart(MultiPart::related().singlepart(SinglePart::html(message_html)))?;

    send_email(config, message).await?;

    Ok(())
}

/// Same notice to both addresses: the new one confirms the change worked, the old
/// one lets the member notice a change they did not ask for
async fn process_email_changed(
    change: &EmailChange,
    config: &Config,
) -> Result<(), ProcessingError> {
    info!("Send email change notice to member {}", change.member_id);

    let sender_info: Mailbox = format!(
        "{} <{}>",
        config.email_sender_name.clone().unwrap_or_default(),
        config.email_sender_email
    )
    .parse()?;

    let language = change.language.as_deref().unwrap_or("default");
    let subject = config.email_changed_subject_for_local(language);

    let mut renderer = config
        .templates
        .renderer(&templates::EMAIL_CHANGED, language);
    renderer
        .bind("first_name", change.first_name.as_deref().unwrap_or(""))
        .bind("old_email", &change.old_email)
        .bind("new_email", &change.new_email);
    let message_html = config.templates.render(&renderer)?;

    for to in [&change.new_email, &change.old_email] {
        let message = Message::builder()
            .from(sender_info.clone())
            .reply_to(sender_info.clone())
            .to(to.parse()?)
            .subject(subject.clone())
            .multipart(MultiPart::related().singlepart(SinglePart::html(message_html.clone())))?;
        send_email(config, message).await?;
    }

    Ok(())
}

async fn process_email_change_requested(
    request: &EmailChangeRequest,
    config: &Config,
) -> Result<(), ProcessingError> {
    info!(
        "Send email change confirmation to member {}",
        request.member_id
    );

    let sender_info: Mailbox = format!(
        "{} <{}>",
        config.email_sender_name.clone().unwrap_or_default(),
        config.email_sender_email
    )
    .parse()?;

    let language = request.language.as_deref().unwrap_or("default");
    let subject = config.email_change_confirmation_subject_for_local(language);
    let confirm_link = format!(
        "{}/session/email-change/{}/confirm",
        config.host, request.code
    );

    let mut renderer = config
        .templates
        .renderer(&templates::EMAIL_CHANGE_CONFIRMATION, language);
    renderer
        .bind("first_name", request.first_name.as_deref().unwrap_or(""))
        .bind("new_email", &request.new_email)
        .bind("confirm_link", &confirm_link);
    let message_html = config.templates.render(&renderer)?;

    let message = Message::builder()
        .from(sender_info.clone())
        .reply_to(sender_info)
        .to(request.new_email.parse()?)
        .subject(subject)
        .multipart(MultiPart::related().singlepart(SinglePart::html(message_html)))?;
    send_email(config, message).await?;

    Ok(())
}

fn prepare_new_application_notification_message(
    config: &Config,
    notification_email: &str,
    application_details: &RegistrationDetails,
) -> Result<Message, ProcessingError> {
    let sender_info: Mailbox = format!(
        "{} <{}>",
        config.email_sender_name.clone().unwrap_or_default(),
        config.email_sender_email
    )
    .parse()?;

    let mut renderer = config
        .templates
        .renderer(&templates::NEW_APPLICATION_NOTICE, "default");

    let application_detail_url = format!(
        "{}/applications/{}",
        config.admin_host.as_deref().unwrap_or_default(),
        application_details.id
    );

    renderer.bind("application_detail_url", &application_detail_url);

    let message_html = config.templates.render(&renderer)?;

    let email_subject = format!(
        "New Application from {}",
        application_details
            .company_name
            .as_deref()
            .unwrap_or_default()
    );

    Ok(Message::builder()
        .from(sender_info.clone())
        .reply_to(sender_info)
        .to(format!("Notifications <{notification_email}>").parse()?)
        .subject(email_subject)
        .multipart(MultiPart::related().singlepart(SinglePart::html(message_html)))?)
}

async fn send_verification_email(
    config: &Config,
    db_pool: &DbPool,
    application_details: &RegistrationDetails,
    pdf_data: Vec<u8>,
) -> Result<(), ProcessingError> {
    info!("Send verification email to {}", application_details.email);

    let token = application_details
        .confirmation_token
        .as_ref()
        .ok_or(ProcessingError::MissingConfirmationToken)?;

    let verify_link = format!("{}/registration/{}/confirm", config.host, token,);

    let sender_info: Mailbox = format!(
        "{} <{}>",
        config.email_sender_name.clone().unwrap_or_default(),
        config.email_sender_email
    )
    .parse()?;

    let full_name = format!(
        "{} {}",
        application_details.first_name.as_deref().unwrap_or(""),
        application_details.last_name.as_deref().unwrap_or("")
    );
    let subject =
        config.email_confirmation_subject_for_local(&application_details.registration_local);

    let mut renderer = config.templates.renderer(
        &templates::EMAIL_VERIFICATION,
        &application_details.registration_local,
    );

    renderer
        .bind(
            "first_name",
            application_details.first_name.as_deref().unwrap_or(""),
        )
        .bind(
            "last_name",
            application_details.last_name.as_deref().unwrap_or(""),
        )
        .bind("verify_link", &verify_link);

    let message_html = config.templates.render(&renderer)?;

    let message = Message::builder()
        .from(sender_info.clone())
        .reply_to(sender_info)
        .to(format!("{} <{}>", full_name, application_details.email).parse()?)
        .subject(subject)
        .multipart(
            MultiPart::related()
                .singlepart(SinglePart::html(message_html))
                .singlepart(
                    Attachment::new(String::from("application.pdf"))
                        // This should never fail
                        // we generate the pdf ourselves so we know it will be valid
                        .body(pdf_data, "application/pdf".parse().unwrap()),
                ),
        )?;

    send_email(config, message).await?;

    // Update info in DB about email being sent
    query::track_verification_sent_at(db_pool, application_details.id).await?;

    Ok(())
}

#[derive(Debug, sqlx::FromRow)]
pub struct RegistrationDetails {
    pub id: Id<RegistrationRequest>,
    pub email: String,
    pub first_name: Option<String>,
    pub last_name: Option<String>,
    pub date_of_birth: Option<NaiveDate>,
    pub phone_number: Option<String>,
    pub address: Option<String>,
    pub city: Option<String>,
    pub postal_code: Option<String>,
    pub company_name: Option<String>,
    pub occupation: Option<String>,
    pub confirmation_token: Option<String>,
    pub registration_local: String,
}

fn print_tex_header(details: &RegistrationDetails) -> String {
    let signature = format!(
        "{} {}",
        details.first_name.as_deref().unwrap_or(""),
        details.last_name.as_deref().unwrap_or("")
    );
    format!(
        "\
\\def\\Name{{{}}}
\\def\\Surname{{{}}}
\\def\\DateOfBirth{{{}}}
\\def\\Phone{{{}}}
\\def\\Email{{{}}}
\\def\\Address{{{}}}
\\def\\City{{{}}}
\\def\\Zipcode{{{}}}
\\def\\Company{{{}}}
\\def\\Position{{{}}}
\\def\\Signature{{{}}}
",
        details.first_name.as_deref().escape_tex(),
        details.last_name.as_deref().escape_tex(),
        // This doesn't need to be escaped because
        // Date is not arbitrary string of characters.
        details.date_of_birth.escape_tex(),
        details.phone_number.as_deref().escape_tex(),
        details.email.as_str().escape_tex(),
        details.address.as_deref().escape_tex(),
        details.city.as_deref().escape_tex(),
        details.postal_code.as_deref().escape_tex(),
        details.company_name.as_deref().escape_tex(),
        details.occupation.as_deref().escape_tex(),
        &signature.escape_tex()
    )
}

const DEFAULT_PDF_TRANSLATION: &str = include_str!("../../latex/lang.en.tex");
static PDF_LOCALIZATIONS: phf::Map<&'static str, &'static str> = phf_map!(
    "en" => DEFAULT_PDF_TRANSLATION,
    "cs" => include_str!("../../latex/lang.cs.tex"),
);

fn get_pdf_localization(lang: &str) -> &'static str {
    PDF_LOCALIZATIONS
        .get(lang)
        .unwrap_or(&DEFAULT_PDF_TRANSLATION)
}

/// Given a member id, directory and `db_pool`
/// This will generate registration PDF for
/// application using xelatex and return its content
async fn print_pdf(
    config: &Config,
    application_details: &RegistrationDetails,
    dir: &str,
) -> Result<Vec<u8>, ProcessingError> {
    info!("Printing registration pdf at {dir}");

    // inline static files
    let form_tex = include_str!("../../latex/registration.tex");
    let logo_png = include_bytes!("../../latex/logo.png");

    // Write data file for tex
    let tex_header = print_tex_header(application_details);
    let mut tex_file = fs::File::create(format!("{dir}/data.tex")).await?;
    tex_file.write_all(tex_header.as_bytes()).await?;
    tex_file.flush().await?;

    // Write static content to directory
    fs::write(format!("{dir}/registration.tex"), form_tex).await?;
    fs::write(
        format!("{dir}/lang.tex"),
        get_pdf_localization(&application_details.registration_local),
    )
    .await?;
    fs::write(format!("{dir}/logo.png"), logo_png).await?;

    render_tex(config, dir, "registration").await
}

/// Compile `{dir}/{name}.tex` with xelatex and return content of the resulting PDF.
/// Everything the document references (data, images...) must already be in `dir`.
async fn render_tex(config: &Config, dir: &str, name: &str) -> Result<Vec<u8>, ProcessingError> {
    // Spawn xelatex process to print the pdf
    let mut child = process::Command::new(config.tex_exe.as_str())
        .current_dir(dir)
        .arg(format!("{name}.tex"))
        // On error exit right away instead of prompting -- xelatex would otherwise
        // wait on the inherited terminal and block the whole processing queue
        .arg("-interaction=nonstopmode")
        .arg("-halt-on-error")
        .arg("-no-shell-escape")
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .spawn()?;

    // Await until command completes
    // There is a problem with tokio detecting the exist status of the process
    // at least in cases where xelatex fails to find font in OSFONTDIR
    // like similar to https://users.rust-lang.org/t/tokio-child-wait-never-returning/96657
    let status = child.wait().await?;
    if !status.success() {
        return Err(ProcessingError::Tex(status));
    }
    info!("Tex command exited successfully: {status}");

    Ok(fs::read(format!("{dir}/{name}.pdf")).await?)
}
