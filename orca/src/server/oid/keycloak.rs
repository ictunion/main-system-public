/// These implementations are very keycloak specific
/// We're not using keycloak library from crates io because we want these to work differently
use jsonwebtoken::{Algorithm, DecodingKey, TokenData, Validation};
use log::{debug, error, warn};
use reqwest::Url;
use serde::Deserialize;
use serde_json::json;
use uuid::Uuid;

use super::{Error, JwtClaims, JwtToken, NewUser, OidProvider, Role, User};
use crate::server::jwk;

const ORCA_AUDIENCE: &str = "orca";

fn keycloak_url(host: &str, realm: &str) -> String {
    format!("{host}/realms/{realm}")
}

#[derive(Clone)]
pub struct KeycloakProvider {
    key: DecodingKey,
    validation: Validation,
    client_id: String,
    host: String,
    realm: String,
    /// `(client_id, client_secret)` for the client credentials grant
    service_account: (String, String),
}

impl KeycloakProvider {
    pub async fn fetch(
        host: &str,
        realm: &str,
        client_id: String,
        service_account: (String, String),
    ) -> Result<Self, Error> {
        let url = keycloak_url(host, realm);
        let key = jwk::fetch_jwk(&format!("{url}/protocol/openid-connect/certs")).await?;

        // Configure validations
        let mut validation = Validation::new(Algorithm::RS256);
        validation.set_issuer(&[keycloak_url(host, realm)]);
        validation.set_audience(&[ORCA_AUDIENCE]);

        let provider = Self {
            key,
            validation,
            client_id,
            host: host.into(),
            realm: realm.into(),
            service_account,
        };

        // Fail at startup, not on every admin call, when the service client is
        // missing in this realm, the secret is wrong, or its token is refused by
        // the Admin API (missing `kc-admin-api` scope or `manage-users` role).
        provider.check_admin_api().await?;

        Ok(provider)
    }

    /// Token checks (`decode_jwt`, `require_role`) of the real provider, but
    /// with an HS256 shared secret instead of Keycloak's JWKS. Admin API calls
    /// are never made on it: `FakeProvider` answers those.
    #[cfg(test)]
    pub(super) fn for_test(secret: &[u8], issuer: &str) -> Self {
        let mut validation = Validation::new(Algorithm::HS256);
        validation.set_issuer(&[issuer]);
        validation.set_audience(&[ORCA_AUDIENCE]);

        Self {
            key: DecodingKey::from_secret(secret),
            validation,
            client_id: ORCA_AUDIENCE.into(),
            host: String::new(),
            realm: String::new(),
            service_account: (String::new(), String::new()),
        }
    }

    /// Cheapest read-only Admin API call, made with the service token.
    async fn check_admin_api(&self) -> Result<(), Error> {
        let token = self.service_token().await?;
        let response = reqwest::Client::new()
            .get(format!(
                "{}/admin/realms/{}/users?max=1&briefRepresentation=true",
                self.host, self.realm
            ))
            .header("Authorization", format!("Bearer {}", token.string))
            .send()
            .await?;

        let status = response.status();
        if !status.is_success() {
            error!(
                "Keycloak Admin API refused the service account token: {status}. \
                 Check that the service client has the `kc-admin-api` default client scope \
                 and the realm-management `manage-users` role"
            );
            return Err(Error::Proxy(status));
        }

        Ok(())
    }

    /// Fresh token via the client credentials grant, used for every Admin API call.
    /// Fetched per call on purpose: caching would bring back expiry issues.
    async fn service_token(&self) -> Result<JwtToken, Error> {
        #[derive(Deserialize)]
        struct TokenResponse {
            access_token: String,
        }

        let (client_id, client_secret) = &self.service_account;

        let response = reqwest::Client::new()
            .post(format!(
                "{}/protocol/openid-connect/token",
                keycloak_url(&self.host, &self.realm)
            ))
            .form(&[
                ("grant_type", "client_credentials"),
                ("client_id", client_id),
                ("client_secret", client_secret),
            ])
            .send()
            .await?;

        let status = response.status();
        if !status.is_success() {
            error!("Keycloak refused service account token: {status}");
            return Err(Error::Proxy(status));
        }

        let body: TokenResponse = response.json().await?;
        Ok(JwtToken::new(body.access_token))
    }

    /// Reads the user, lets `change` edit it and writes it back. PUT replaces the
    /// representation, so the whole user goes back with only those fields changed;
    /// a partial body could drop other attributes. `what` names the change in the log.
    async fn modify_user(
        &self,
        id: Uuid,
        what: &str,
        change: impl FnOnce(&mut serde_json::Value) + Send,
    ) -> Result<(), Error> {
        let token = self.service_token().await?;
        let client = reqwest::Client::new();
        let url = format!("{}/admin/realms/{}/users/{}", self.host, self.realm, id);

        let response = client
            .get(&url)
            .header("Authorization", format!("Bearer {}", token.string))
            .send()
            .await?;
        let status = response.status();
        if !status.is_success() {
            let body = response.text().await.unwrap_or_default();
            error!("Keycloak refused reading user {id} ({status}): {body}");
            return Err(Error::Proxy(status));
        }
        let mut user = response.json::<serde_json::Value>().await?;
        change(&mut user);

        let response = client
            .put(&url)
            .json(&user)
            .header("Authorization", format!("Bearer {}", token.string))
            .send()
            .await?;

        let status = response.status();
        debug!("Keycloak response status: {status}");

        if status.is_success() {
            Ok(())
        } else {
            // Keycloak says why in the body (e.g. which attribute it refused)
            let body = response.text().await.unwrap_or_default();
            error!("Keycloak refused changing the {what} of user {id} ({status}): {body}");
            Err(Error::Proxy(status))
        }
    }

    // FIXME: Might be better either as a method on a newtype wrapping `TokenData`, or extension trait
    fn has_role(&self, claims: &JwtClaims, role: &str) -> bool {
        match claims.resource_access.get(&self.client_id) {
            Some(r) => r.roles.iter().any(|x| *x == role),
            None => false,
        }
    }
}

impl OidProvider for KeycloakProvider {
    fn decode_jwt(
        &self,
        token: &JwtToken,
    ) -> Result<TokenData<JwtClaims>, jsonwebtoken::errors::Error> {
        let res = jsonwebtoken::decode::<JwtClaims>(token.as_str(), &self.key, &self.validation);
        if let Err(err) = &res {
            warn!("Faild to decode JWT token {}", token.string);
            warn!("Error: {err:?}");
        }

        res
    }

    fn require_role(&self, token: &JwtToken, role: Role) -> Result<TokenData<JwtClaims>, Error> {
        let token_data = self.decode_jwt(token)?;
        if self.has_role(&token_data.claims, role.to_json_val()) {
            Ok(token_data)
        } else {
            Err(Error::MissingRole(role))
        }
    }

    fn require_any_role(
        &self,
        token: &JwtToken,
        roles: &[Role],
    ) -> Result<TokenData<JwtClaims>, Error> {
        let token_data = self.decode_jwt(token)?;

        if roles
            .iter()
            .any(|role| self.has_role(&token_data.claims, role.to_json_val()))
        {
            return Ok(token_data);
        }

        Err(Error::MissingOneOfRoles(roles.to_vec()))
    }

    async fn create_user(&self, user: &NewUser) -> Result<Uuid, Error> {
        // Keycloak expects json body with data about user
        let json = json!({
            "firstName": user.first_name,
            "lastName": user.last_name,
            "email": user.email,
            "enabled": true,
            "username": user.email,
            "emailVerified": true
        });

        // Send request to create a new user
        let token = self.service_token().await?;
        let client = reqwest::Client::new();
        let response = client
            .post(format!("{}/admin/realms/{}/users", self.host, self.realm))
            .json(&json)
            .header("Authorization", format!("Bearer {}", token.string))
            .send()
            .await?;

        let status = response.status();
        debug!("Keycloak response status: {status}");
        debug!("Keycloak response: {response:?}");

        if status.is_success() {
            // Keycloak responds with empty body but it includes `Location` with full
            // api path to new user resource.
            // Last segment of this path is uuid identifying new user so we can parse it out of this header.
            match response.headers().get("Location") {
                Some(header) => {
                    let string = header.to_str().map_err(|e| {
                        error!("Bad header {header:?}; {e:?}");
                        Error::Parsing(format!("Bad header {header:?}"))
                    })?;
                    let url = Url::parse(string)
                        .map_err(|_e| Error::Parsing(format!("Expected URL got {string}")))?;
                    let uuid = url
                        .path_segments()
                        .ok_or(Error::Parsing(format!("Bad url {url}")))?
                        .next_back()
                        .ok_or(Error::Parsing(format!("Bad url {url}")))?;

                    Uuid::parse_str(uuid)
                        .map_err(|_e| Error::Parsing(format!("Cannot parse UUID from {uuid}")))
                }
                None => Err(Error::Parsing("Missing Location header".to_string())),
            }
        } else {
            Err(Error::Proxy(status))
        }
    }

    async fn remove_user(&self, id: Uuid) -> Result<(), Error> {
        // Send request to create a new user
        let token = self.service_token().await?;
        let client = reqwest::Client::new();
        let response = client
            .delete(format!(
                "{}/admin/realms/{}/users/{}",
                self.host, self.realm, id
            ))
            .header("Authorization", format!("Bearer {}", token.string))
            .send()
            .await?;

        let status = response.status();

        debug!("Keycloak response status: {status}");
        debug!("Keycloak response: {response:?}");

        if status.is_success() {
            Ok(())
        } else {
            Err(Error::Proxy(status))
        }
    }

    async fn update_user_email(&self, id: Uuid, email: &str) -> Result<(), Error> {
        self.modify_user(id, "email", |user| {
            // The username is left alone: the realm keeps it read-only ("Edit username" off),
            // so Keycloak refuses any change to it, admin API included. Login by email works.
            user["email"] = json!(email);
            user["emailVerified"] = json!(true);
        })
        .await
    }

    async fn update_user_name(
        &self,
        id: Uuid,
        first_name: Option<&str>,
        last_name: Option<&str>,
    ) -> Result<(), Error> {
        self.modify_user(id, "name", |user| {
            user["firstName"] = json!(first_name);
            user["lastName"] = json!(last_name);
        })
        .await
    }

    async fn get_matching_users(&self, email: String) -> Result<Vec<User>, Error> {
        // query keycloak for user using email filtering
        let token = self.service_token().await?;
        let client = reqwest::Client::new();
        // .query() encodes the email; a raw `+` would reach Keycloak as a space.
        let response = client
            .get(format!("{}/admin/realms/{}/users", self.host, self.realm))
            .query(&[("exact", "true"), ("email", email.as_str())])
            .header("Authorization", format!("Bearer {}", token.string))
            .send()
            .await?;

        debug!("Keycloak response response {response:?}");

        Ok(response.json::<Vec<User>>().await?)
    }

    async fn connect_keycloak_user_and_group(
        &self,
        keycloak_user_id: Uuid,
        keycloak_group_id: Uuid,
    ) -> Result<(), Error> {
        let token = self.service_token().await?;
        let client = reqwest::Client::new();
        let response = client
            .put(format!(
                "{}/admin/realms/{}/users/{}/groups/{}",
                self.host, self.realm, keycloak_user_id, keycloak_group_id
            ))
            .header("Authorization", format!("Bearer {}", token.string))
            .send()
            .await?;

        let status = response.status();

        debug!("Keycloak response status: {status}");
        debug!("Keycloak response: {response:?}");

        if status.is_success() {
            Ok(())
        } else {
            Err(Error::Proxy(status))
        }
    }

    async fn remove_keycloak_user_from_group(
        &self,
        keycloak_user_id: Uuid,
        keycloak_group_id: Uuid,
    ) -> Result<(), Error> {
        let token = self.service_token().await?;
        let client = reqwest::Client::new();
        let response = client
            .delete(format!(
                "{}/admin/realms/{}/users/{}/groups/{}",
                self.host, self.realm, keycloak_user_id, keycloak_group_id
            ))
            .header("Authorization", format!("Bearer {}", token.string))
            .send()
            .await?;

        let status = response.status();

        debug!("Keycloak response status: {status}");
        debug!("Keycloak response: {response:?}");

        if status.is_success() {
            Ok(())
        } else {
            Err(Error::Proxy(status))
        }
    }

    async fn get_group_members(&self, group_id: Uuid) -> Result<Vec<Uuid>, Error> {
        #[derive(serde::Deserialize)]
        struct GroupMember {
            id: Uuid,
        }

        let token = self.service_token().await?;
        let client = reqwest::Client::new();
        let response = client
            .get(format!(
                "{}/admin/realms/{}/groups/{}/members?first=0&max=10000",
                self.host, self.realm, group_id
            ))
            .header("Authorization", format!("Bearer {}", token.string))
            .send()
            .await?;

        let status = response.status();
        debug!("Keycloak response status: {status}");

        if status.is_success() {
            let members = response.json::<Vec<GroupMember>>().await?;
            Ok(members.into_iter().map(|m| m.id).collect())
        } else {
            Err(Error::Proxy(status))
        }
    }

    async fn get_own_groups(&self, token: &JwtToken) -> Result<Vec<Uuid>, Error> {
        #[derive(serde::Deserialize)]
        struct Group {
            id: Uuid,
        }

        // The Account REST API, unlike the Admin API, is self-scoped: it answers
        // only for the bearer of the token, so no service account or elevated
        // privilege is needed. It does require the `view-groups` role on the
        // `account` client (granted realm-wide via `default-roles-*`), and it
        // returns the account console HTML unless JSON is requested explicitly.
        let client = reqwest::Client::new();
        let response = client
            .get(format!(
                "{}/realms/{}/account/groups",
                self.host, self.realm
            ))
            .header("Authorization", format!("Bearer {}", token.string))
            .header("Accept", "application/json")
            .send()
            .await?;

        let status = response.status();
        debug!("Keycloak response status: {status}");

        if status.is_success() {
            let groups = response.json::<Vec<Group>>().await?;
            Ok(groups.into_iter().map(|g| g.id).collect())
        } else {
            Err(Error::Proxy(status))
        }
    }
}
