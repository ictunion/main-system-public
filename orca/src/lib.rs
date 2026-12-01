mod api;
pub mod civicrm;
pub mod config;
mod data;
mod db;
mod generate;
mod logging;
mod media;
mod newsletter;
mod processing;
mod server;
mod validation;

use std::net::SocketAddr;
use std::sync::Arc;

use axum::ServiceExt;
use axum::extract::Request;
use config::Config;
use log::{error, info};
use server::oid::Provider;
use thiserror::Error;
use tokio::net::TcpListener;
use tower_http::normalize_path::NormalizePath;

#[derive(Debug, Error)]
pub enum StartupError {
    #[error("SQL error: {0}")]
    Database(#[from] sqlx::Error),
    #[error("Server error: {0}")]
    Server(#[from] std::io::Error),
    #[error("Logger error: {0}")]
    Logger(#[from] fern::InitError),
    #[error("Keycloak error: {0}")]
    Keycloak(#[from] server::oid::Error),
    #[error("CiviCRM is not configured: set civicrm_host and civicrm_api_sync_key")]
    CiviCrmNotConfigured,
    #[error("CiviCRM error: {0}")]
    CiviCrm(#[from] civicrm::Error),
}

/// One-off `orca civicrm-backfill [MEMBER_NUMBER…]`: sync all current members
/// (or only the given ones) to `CiviCRM`, see `docs/civicrm-plan.md` Step 7.
///
/// # Errors
///
/// When the logger, DB or `CiviCRM` config can't be set up, or members can't be
/// loaded. Failures of single members are only counted in the summary.
pub async fn civicrm_backfill(
    config: &Config,
    member_numbers: &[i32],
) -> Result<civicrm::Summary, StartupError> {
    logging::setup_logger(config.log_level)?;
    let civicrm = civicrm::CiviCrm::new(
        config.civicrm_host.as_deref(),
        config.civicrm_api_sync_key.as_deref(),
    )
    .ok_or(StartupError::CiviCrmNotConfigured)?;
    let pool = db::connect(db::Config {
        connection_url: &config.postgres,
        max_connections: 1,
    })
    .await?;
    Ok(civicrm.backfill(&pool, member_numbers).await?)
}

/// Start serving the Orca API
///
/// # Errors
///
/// When the initialization fails
pub async fn start(config: Config) -> Result<(), StartupError> {
    // Configure logger
    logging::setup_logger(config.log_level)?;

    let provider = Arc::new(Provider::init(&config).await?);

    let web_db_pool = db::connect(db::Config {
        connection_url: &config.postgres,
        max_connections: config.web_db_pool,
    })
    .await?;

    let processing_db_pool = db::connect(db::Config {
        connection_url: &config.postgres,
        max_connections: config.processing_db_pool,
    })
    .await?;

    let queue = processing::start(&config, processing_db_pool, &provider);

    // Only does anything with the Keycloak service account configured.
    // Spawned: filling the bounded queue must not hold back the listener.
    let (subs_pool, subs_queue) = (web_db_pool.clone(), queue.clone());
    tokio::spawn(async move { processing::ensure_member_subs(&subs_pool, &subs_queue).await });

    let address = SocketAddr::new(config.address, config.port);

    let app = NormalizePath::trim_trailing_slash(api::router(api::AppState {
        db: web_db_pool,
        queue,
        newsletter: newsletter::Newsletter::new(config.newsletter_host.as_deref()),
        config: Arc::new(config),
        provider,
    }));

    let listener = TcpListener::bind(address).await?;
    info!("Listening on http://{address}");

    axum::serve(
        listener,
        ServiceExt::<Request>::into_make_service_with_connect_info::<SocketAddr>(app),
    )
    .with_graceful_shutdown(shutdown_signal())
    .await?;

    Ok(())
}

/// Resolves on Ctrl+C or SIGTERM
async fn shutdown_signal() {
    let ctrl_c = async {
        if let Err(err) = tokio::signal::ctrl_c().await {
            error!("Failed to listen for Ctrl+C: {err}");
            std::future::pending::<()>().await;
        }
    };

    #[cfg(unix)]
    let terminate = async {
        use tokio::signal::unix::{SignalKind, signal};

        match signal(SignalKind::terminate()) {
            Ok(mut stream) => {
                stream.recv().await;
            }
            Err(err) => {
                error!("Failed to listen for SIGTERM: {err}");
                std::future::pending::<()>().await;
            }
        }
    };

    #[cfg(not(unix))]
    let terminate = std::future::pending::<()>();

    tokio::select! {
        () = ctrl_c => {},
        () = terminate => {},
    }

    info!("Shutting down");
}
