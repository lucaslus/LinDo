// DO NOT ADD LOGIC: pure re-export facade for coordinators/* submodules.
mod bounded_collections;
mod chat_read;
mod notification_read;

pub use self::chat_read::{global_chat_read_coordinator, ChatChannelSnapshotInput, ChatReadCoordinatorState};
pub use self::notification_read::{global_notification_read_coordinator, NotificationOverlayItemInput, NotificationReadCoordinatorState};
#[cfg(test)]
pub(crate) use self::chat_read::CHAT_MAX_PENDING_CHANNELS;
