use crate::discourse::error_codec::is_discourse_unauthenticated;
use crate::discourse::types::{
    DiscourseError, DiscourseStepOutput, HttpRequestSpec, HttpResponseInput, LINUX_DO_ORIGIN,
};
use serde_json::{json, Value};
use std::collections::BTreeMap;

pub fn step_site_meta(
    op: &str,
    params: &Value,
    http: Option<&HttpResponseInput>,
) -> DiscourseStepOutput {
    match op {
        "record_template_use" => {
            let id = params.get("id").and_then(Value::as_i64).unwrap_or(0);
            if id <= 0 {
                return DiscourseStepOutput::Error {
                    error: DiscourseError::invalid_params("无效的模板 ID"),
                };
            }
            if let Some(resp) = http {
                let unauth = resp.is_unauthenticated
                    || is_discourse_unauthenticated(resp.status, &resp.body, resp.is_challenge);
                if resp.is_challenge || !(200..300).contains(&resp.status) {
                    return DiscourseStepOutput::Error {
                        error: DiscourseError::from_http_write(
                            resp.status,
                            &resp.body,
                            resp.is_challenge,
                            unauth,
                            "记录模板使用失败",
                        ),
                    };
                }
                if let Some(err) = DiscourseError::check_2xx_business_error(
                    resp.status,
                    &resp.body,
                    unauth,
                    "记录模板使用失败",
                ) {
                    return DiscourseStepOutput::Error { error: err };
                }
                return DiscourseStepOutput::Done {
                    data: json!({ "ok": true }),
                };
            }
            DiscourseStepOutput::Http {
                request: HttpRequestSpec::post_form(
                    format!("{LINUX_DO_ORIGIN}/discourse_templates/{id}/use"),
                    BTreeMap::new(),
                    "record_template_use",
                )
                .with_background(true),
                next_state: json!({ "step": 1 }),
            }
        }
        _ => DiscourseStepOutput::Error {
            error: DiscourseError::invalid_params(format!("unknown site_meta op: {op}")),
        },
    }
}
