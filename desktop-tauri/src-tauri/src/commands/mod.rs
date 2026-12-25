// DO NOT ADD LOGIC: pure re-export facade for commands/* submodules.
pub mod account;
pub mod app_icon;
pub mod bootstrap;
pub mod clipboard_topic;
pub mod diagnostics;
pub mod discourse;
pub mod preferences;
pub mod qr_login;
pub mod update;
pub mod update_manifest;

pub use self::account::*;
pub use self::app_icon::*;
pub use self::bootstrap::*;
pub use self::clipboard_topic::*;
pub use self::diagnostics::*;
pub use self::discourse::*;
pub use self::preferences::*;
pub use self::qr_login::*;
pub use self::update::*;
pub use self::update_manifest::*;
