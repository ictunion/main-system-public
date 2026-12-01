//! We use axum and sqlx so please refer to documentation of these 2 crates
//!
//! ## Client IP
//! The client IP recorded for registrations is taken from the `X-Real-IP`
//! header when present, otherwise from the connection. The header is always
//! trusted, so Orca must only be reachable through a reverse proxy that sets it.
//!
//! ## Features
//! ### Reverse Proxy Support
//! The `proxy-support` feature only reports `proxy_support_enabled` in `/status`;
//! it does not change how the client IP is read.
//! ```
//! cargo build --features proxy-support
//! ```

use orca::config::Config;
use orca::{StartupError, civicrm_backfill, start};

#[tokio::main]
async fn main() -> Result<(), Box<StartupError>> {
    let mut args = std::env::args().skip(1);
    let command = args.next();
    // Read cofiguration
    let config = Config::get();
    match command.as_deref() {
        None => start(config).await?,
        Some("civicrm-backfill") => {
            let member_numbers: Vec<i32> = args
                .map(|arg| {
                    arg.parse().unwrap_or_else(|_| {
                        eprintln!("civicrm-backfill: `{arg}` is not a member number");
                        std::process::exit(2);
                    })
                })
                .collect();
            let summary = civicrm_backfill(&config, &member_numbers).await?;
            println!(
                "CiviCRM backfill: {} created, {} updated, {} skipped (shared email), {} failed",
                summary.created, summary.updated, summary.skipped, summary.failed
            );
            if summary.failed > 0 || summary.skipped > 0 {
                std::process::exit(1);
            }
        }
        Some(other) => {
            eprintln!("unknown command `{other}`; usage: orca [civicrm-backfill [MEMBER_NUMBER…]]");
            std::process::exit(2);
        }
    }
    Ok(())
}
