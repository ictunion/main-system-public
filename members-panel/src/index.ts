import { make as App } from './App.bs';
import { createRoot } from 'react-dom/client';
import * as React from "react";
import config from "../config.json";
import { UserManager, WebStorageStateStore } from 'oidc-client-ts';
import Oidc from "../../shared/Lib/OidcClient";

import "../../shared/static/css/main.css";

const authorityUrl = `${config.keycloak_url}/realms/${config.keycloak_realm}`;

const oidcManager = new UserManager({
    authority: authorityUrl,
    client_id: config.keycloak_client_id,
    redirect_uri: `${window.location.origin}/`,
    scope: "openid profile email",
    automaticSilentRenew: true,
    // Same as melon-head: localStorage keeps the session across tabs.
    userStore: new WebStorageStateStore({ store: window.localStorage })
});

window.addEventListener("load", async () => {
    const root = createRoot(document.getElementById('app') as HTMLElement);
    const oidc = new Oidc(oidcManager);

    try {
        await oidc.authenticate();
        root.render(React.createElement(App, {
            oidc,
            apiUrl: config.api_url,
            // Optional: without it the panel shows no dues and never calls bank-system
            bankApiUrl: (config as { bank_api_url?: string }).bank_api_url,
            // Optional: without it the panel hides Newsletters and never calls newsletter-system
            newsletterApiUrl: (config as { newsletter_api_url?: string }).newsletter_api_url,
            // Optional too: no account, no payment instructions; no URL, no budget link
            unionBankAccount: (config as { union_bank_account?: string }).union_bank_account,
            budgetUrl: (config as { budget_url?: string }).budget_url,
        }));
    } catch (error) {
        console.error("Initialization error", error);
        oidc.signIn();
    }
});
