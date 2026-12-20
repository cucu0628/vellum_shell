//! Megosztott, lustan letrehozott HTTP-kliens.
//!
//! A `weather`, `calendar` es `ai` modulok mind lustak: csak feliratkozaskor
//! futnak. Ha a konstruktorukban kulon `reqwest::Client`-et epitenenek, a daemon
//! indulaskor haromszor toltene be a TLS root tanusitvanytarat es epitene ki
//! kapcsolat-poolt akkor is, ha egyik modul sem hasznalt.

use reqwest::Client;
use std::sync::OnceLock;

static CLIENT: OnceLock<Client> = OnceLock::new();

pub fn client() -> &'static Client {
    CLIENT.get_or_init(|| Client::builder().user_agent("vellum-shell").build().unwrap_or_default())
}
