#!/usr/bin/env python3
"""Validate website/public/harmony-version.json 1:1 against HarmonyPreview.ets rules."""

from __future__ import annotations

import argparse
from datetime import datetime, timedelta, timezone
import json
from pathlib import Path
import re
import sys

ALLOWED_KEYS = frozenset({
    "schemaVersion",
    "bundleName",
    "channel",
    "enabled",
    "versionCode",
    "versionName",
    "taskId",
    "startsAt",
    "endsAt",
    "releaseNotes",
})

EXPECTED_BUNDLE = "do.linux.lindo.preview"
EXPECTED_CHANNEL = "appgallery-preview"
MAX_BYTES = 16384
VERSION_NAME_RE = re.compile(r"^\d+\.\d+\.\d+(-[a-zA-Z0-9.-]+)?$")
TASK_ID_RE = re.compile(r"^[0-9a-fA-F]{32}$")
UTC_TS_RE = re.compile(r"^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$")
FORBIDDEN_NOTE_CHARS_RE = re.compile(r"[\u0000-\u001f\u007f\u202a-\u202e\u2066-\u2069]")


def parse_utc_timestamp(value: object, field_name: str) -> datetime:
    if not isinstance(value, str) or not UTC_TS_RE.fullmatch(value):
        raise ValueError(f"{field_name} must use exact YYYY-MM-DDTHH:MM:SSZ UTC format, got {value!r}")
    try:
        parsed = datetime.strptime(value, "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=timezone.utc)
    except ValueError as exc:
        raise ValueError(f"{field_name} is not a valid calendar UTC timestamp: {value!r}") from exc
    if parsed.strftime("%Y-%m-%dT%H:%M:%SZ") != value:
        raise ValueError(f"{field_name} normalized mismatch: {value!r}")
    return parsed


def validate_manifest_bytes(raw_bytes: bytes, source_label: str = "<input>") -> str:
    if len(raw_bytes) > MAX_BYTES:
        raise ValueError(f"{source_label}: file exceeds {MAX_BYTES} bytes ({len(raw_bytes)} bytes)")
    try:
        raw_text = raw_bytes.decode("utf-8")
    except UnicodeDecodeError as exc:
        raise ValueError(f"{source_label}: invalid UTF-8") from exc
    if len(raw_text) > MAX_BYTES:
        raise ValueError(f"{source_label}: UTF-16/text length check exceeded {MAX_BYTES}")

    try:
        root = json.loads(raw_text)
    except json.JSONDecodeError as exc:
        raise ValueError(f"{source_label}: invalid JSON ({exc})") from exc

    if not isinstance(root, dict):
        raise ValueError(f"{source_label}: top-level JSON value must be an object")

    unknown_keys = sorted(set(root.keys()) - ALLOWED_KEYS)
    if unknown_keys:
        raise ValueError(f"{source_label}: unexpected keys present: {unknown_keys}")

    schema_version = root.get("schemaVersion")
    if type(schema_version) is not int or schema_version != 1:
        raise ValueError(f"{source_label}: schemaVersion must equal integer 1, got {schema_version!r}")
    if root.get("bundleName") != EXPECTED_BUNDLE:
        raise ValueError(f"{source_label}: bundleName must be {EXPECTED_BUNDLE!r}, got {root.get('bundleName')!r}")
    if root.get("channel") != EXPECTED_CHANNEL:
        raise ValueError(f"{source_label}: channel must be {EXPECTED_CHANNEL!r}, got {root.get('channel')!r}")

    enabled = root.get("enabled")
    if type(enabled) is not bool:
        raise ValueError(f"{source_label}: enabled must be boolean, got {enabled!r}")

    if not enabled:
        return f"OK {source_label}: disabled channel (bundle={EXPECTED_BUNDLE}, channel={EXPECTED_CHANNEL})"

    code = root.get("versionCode")
    if type(code) is not int or code <= 0 or code > 2147483647:
        raise ValueError(f"{source_label}: versionCode must be 1..2147483647 integer, got {code!r}")

    name = root.get("versionName")
    if not isinstance(name, str) or len(name) > 40 or not VERSION_NAME_RE.fullmatch(name):
        raise ValueError(f"{source_label}: invalid versionName {name!r}")

    task_id = root.get("taskId")
    if not isinstance(task_id, str) or not TASK_ID_RE.fullmatch(task_id):
        raise ValueError(f"{source_label}: taskId must be 32 hex chars, got {task_id!r}")

    start_dt = parse_utc_timestamp(root.get("startsAt"), "startsAt")
    end_dt = parse_utc_timestamp(root.get("endsAt"), "endsAt")
    if end_dt <= start_dt:
        raise ValueError(f"{source_label}: endsAt ({root.get('endsAt')}) must be strictly after startsAt ({root.get('startsAt')})")

    notes = root.get("releaseNotes")
    if not isinstance(notes, list) or len(notes) > 6:
        raise ValueError(f"{source_label}: releaseNotes must be a list of at most 6 items")
    for idx, note in enumerate(notes):
        if not isinstance(note, str) or len(note.strip()) == 0:
            raise ValueError(f"{source_label}: releaseNotes[{idx}] must be a non-empty string")
        utf16_units = len(note.encode("utf-16-le")) // 2
        if utf16_units > 120:
            raise ValueError(f"{source_label}: releaseNotes[{idx}] exceeds 120 UTF-16 code units ({utf16_units})")
        if FORBIDDEN_NOTE_CHARS_RE.search(note):
            raise ValueError(f"{source_label}: releaseNotes[{idx}] contains control or bidi-override characters")

    cst = timezone(timedelta(hours=8))
    window_cst = f"{start_dt.astimezone(cst).strftime('%Y-%m-%d %H:%M:%S CST')} -> {end_dt.astimezone(cst).strftime('%Y-%m-%d %H:%M:%S CST')}"
    return (
        f"OK {source_label}: enabled versionName={name} versionCode={code} "
        f"taskId={task_id[:6]}...{task_id[-4:]} notes={len(notes)} window=({window_cst})"
    )


def run_self_test() -> None:
    disabled_ok = json.dumps({
        "schemaVersion": 1,
        "bundleName": EXPECTED_BUNDLE,
        "channel": EXPECTED_CHANNEL,
        "enabled": False,
    }).encode("utf-8")
    assert "disabled channel" in validate_manifest_bytes(disabled_ok, "self-test-disabled")

    valid_enabled = {
        "schemaVersion": 1,
        "bundleName": EXPECTED_BUNDLE,
        "channel": EXPECTED_CHANNEL,
        "enabled": True,
        "versionCode": 1001211,
        "versionName": "1.1.68-beta.1",
        "taskId": "0123456789abcdef0123456789ABCDEF",
        "startsAt": "2026-12-18T02:00:00Z",
        "endsAt": "2027-01-17T02:00:00Z",
        "releaseNotes": ["修复通知检查", "支持 6 条纯文本日志"],
    }
    assert "enabled versionName=1.1.68-beta.1" in validate_manifest_bytes(
        json.dumps(valid_enabled).encode("utf-8"),
        "self-test-enabled",
    )

    bad_cases = []
    for label, mutator in [
        ("bool_schema", lambda d: d.update({"schemaVersion": True})),
        ("wrong_bundle", lambda d: d.update({"bundleName": "do.linux.lindo"})),
        ("wrong_channel", lambda d: d.update({"channel": "stable"})),
        ("non_bool_enabled", lambda d: d.update({"enabled": "true"})),
        ("str_version_code", lambda d: d.update({"versionCode": "1001211"})),
        ("bool_version_code", lambda d: d.update({"versionCode": True})),
        ("bad_semver", lambda d: d.update({"versionName": "v1.1.68"})),
        ("url_task_id", lambda d: d.update({"taskId": "https://appgallery.huawei.com/app/test?taskId=0123456789abcdef0123456789abcdef"})),
        ("offset_timestamp", lambda d: d.update({"startsAt": "2026-12-18T10:00:00+08:00"})),
        ("millis_timestamp", lambda d: d.update({"startsAt": "2026-12-18T02:00:00.000Z"})),
        ("invalid_calendar_date", lambda d: d.update({"startsAt": "2026-11-31T02:00:00Z"})),
        ("inverted_window", lambda d: d.update({"endsAt": "2026-12-18T02:00:00Z"})),
        ("too_many_notes", lambda d: d.update({"releaseNotes": ["a"] * 7})),
        ("note_too_long", lambda d: d.update({"releaseNotes": ["x" * 121]})),
        ("note_surrogate_len", lambda d: d.update({"releaseNotes": ["😀" * 61]})),
        ("note_newline", lambda d: d.update({"releaseNotes": ["line1\nline2"]})),
        ("note_bidi", lambda d: d.update({"releaseNotes": ["bad\u202etext"]})),
        ("unknown_key", lambda d: d.update({"inviteCode": "secret"})),
    ]:
        payload = json.loads(json.dumps(valid_enabled))
        mutator(payload)
        bad_cases.append((label, json.dumps(payload).encode("utf-8")))

    bad_cases.append(("oversized", b" " * (MAX_BYTES + 1)))
    for label, raw in bad_cases:
        try:
            validate_manifest_bytes(raw, f"self-test-{label}")
        except ValueError:
            continue
        raise AssertionError(f"Expected validation failure for {label}")

    print(f"OK harmony-version.json validator self-test passed ({len(bad_cases) + 2} cases)")


def main() -> int:
    parser = argparse.ArgumentParser(description="Validate HarmonyOS AppGallery preview manifest.")
    parser.add_argument("manifest", nargs="?", help="Path to harmony-version.json")
    parser.add_argument("--self-test", action="store_true", help="Run validator unit self-test suite")
    args = parser.parse_args()

    if args.self_test:
        run_self_test()
        if not args.manifest:
            return 0

    manifest_path = Path(args.manifest) if args.manifest else (
        Path(__file__).resolve().parent.parent / "website" / "public" / "harmony-version.json"
    )
    if not manifest_path.is_file():
        print(f"ERROR: Manifest file not found: {manifest_path}", file=sys.stderr)
        return 1

    try:
        summary = validate_manifest_bytes(manifest_path.read_bytes(), str(manifest_path))
    except ValueError as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1

    print(summary)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
