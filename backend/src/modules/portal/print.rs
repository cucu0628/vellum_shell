//! Print: valtozatlanul a GTK backendnek adjuk tovabb.
//!
//! A nyomtatasi parbeszed (CUPS, oldalbeallitas) a GTK-ban marad. Azert megy
//! megis rajtunk at, mert a frontend az inditaskor minden kijelolt backendet
//! elinditana: igy a GTK portal csak egy tenyleges nyomtataskor indul el.

use super::{Portal, Vardict, authorize, forward};
use std::sync::Arc;
use zbus::message::Header;
use zbus::zvariant::{OwnedFd, OwnedObjectPath};

const PRINT_IFACE: &str = "org.freedesktop.impl.portal.Print";

pub(super) struct Iface {
    pub(super) portal: Arc<Portal>,
}

#[zbus::interface(name = "org.freedesktop.impl.portal.Print")]
impl Iface {
    #[allow(clippy::too_many_arguments)]
    #[zbus(out_args("response", "results"))]
    async fn prepare_print(
        &self,
        #[zbus(connection)] bus: &zbus::Connection,
        #[zbus(header)] header: Header<'_>,
        handle: OwnedObjectPath,
        app_id: String,
        parent_window: String,
        title: String,
        settings: Vardict,
        page_setup: Vardict,
        options: Vardict,
    ) -> zbus::fdo::Result<(u32, Vardict)> {
        authorize(bus, &header).await?;
        let body = (&handle, &app_id, &parent_window, &title, &settings, &page_setup, &options);
        let id = self.portal.next_id();
        let call = forward(bus, PRINT_IFACE, "PreparePrint", &body);
        Ok(self.portal.with_request(bus, &handle, id, call).await)
    }

    #[allow(clippy::too_many_arguments)]
    #[zbus(out_args("response", "results"))]
    async fn print(
        &self,
        #[zbus(connection)] bus: &zbus::Connection,
        #[zbus(header)] header: Header<'_>,
        handle: OwnedObjectPath,
        app_id: String,
        parent_window: String,
        title: String,
        fd: OwnedFd,
        options: Vardict,
    ) -> zbus::fdo::Result<(u32, Vardict)> {
        authorize(bus, &header).await?;
        let body = (&handle, &app_id, &parent_window, &title, &fd, &options);
        let id = self.portal.next_id();
        let call = forward(bus, PRINT_IFACE, "Print", &body);
        Ok(self.portal.with_request(bus, &handle, id, call).await)
    }
}
