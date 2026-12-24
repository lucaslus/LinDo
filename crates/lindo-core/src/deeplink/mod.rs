// DO NOT ADD LOGIC: pure re-export facade for deeplink/* submodules.
mod route_url;

pub use self::route_url::{extract_first_shared_in_app_route_url, extract_in_app_route_url, resolve_feature_url, CoordinatorPairOutput};
