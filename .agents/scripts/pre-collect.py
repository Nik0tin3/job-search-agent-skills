#!/usr/bin/env python3
"""Local pre-collector for job-search-agent-skills (Python 3 stdlib only).

Reads config.md, indexes Applications/*.md and optional Google Sheets (with 429
retry and local fallback), fetches email via gmail CLI, read-only IMAP (--imap),
or JSON input (--from-stdin-json / --input-json), strips HTML/tracking clutter,
redacts JWTs, tracks seen message IDs, and prints a compact digest.
"""

from __future__ import annotations

import argparse
import contextlib
import datetime as dt
import email
import hashlib
import html
import imaplib
import json
import os
import re
import shutil
import ssl
import subprocess
import sys
import time
from collections.abc import Callable, Sequence
from email.header import decode_header
from email.message import Message
from pathlib import Path
from typing import Any
from urllib.parse import parse_qsl, urlencode, urlsplit, urlunsplit

MAX_SEEN_IDS = 500
MAX_REPLY_BODY_CHARS = 1800
MAX_RECEIPT_BODY_CHARS = 380

VALID_ID_RE = re.compile(r"^[A-Za-z0-9_-]{6,64}$")
JWT_RE = re.compile(r"eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{8,}")
SECRET_PARAM_RE = re.compile(
    r"(?i)([?&](?:access_token|id_token|refresh_token|auth_token|jwt|session_token|token)=)([^&\s]+)"
)
LONG_URL_RE = re.compile(r"https?://\S{140,}")
LINKEDIN_JOB_RE = re.compile(
    r"https?://[^\s<>\"']*linkedin\.com/(?:comm/)?jobs/view/(\d+)[^\s<>\"']*",
    re.IGNORECASE,
)
INDEED_VIEW_RE = re.compile(
    r"https?://(?:[a-z0-9-]+\.)?indeed\.[a-z.]+/(?:rc/clk|viewjob|pagead/clk)\?[^\s<>\"']*\bjk=([A-Za-z0-9_-]+)",
    re.IGNORECASE,
)
TRACKING_PARAMS = {
    "trackingid",
    "refid",
    "lipi",
    "trk",
    "trkemail",
    "midtoken",
    "midsig",
    "otptoken",
    "eid",
    "fbclid",
    "gclid",
    "mc_cid",
    "mc_eid",
    "tk",
    "alid",
    "from",
    "bb",
}

NOISE_SUBJECT_RE = re.compile(
    r"(?i)(?:\b(?:otp code|one[- ]time (?:pass)?code|verification code|security code|"
    r"sign[- ]in code|2fa code|viewed your profile|keep track of your application|"
    r"who viewed your profile)\b|trending on linkedin|someone at .* you might know)"
)
NOISE_FROM_RE = re.compile(r"(?i)(?:marketing@|newsletter@|deals@|offers@|promo@)")
RECEIPT_SUBJECT_RE = re.compile(
    r"(?i)(?:thank you for applying|thanks for applying|application received|"
    r"we(?:'ve| have) received your application|your application (?:to|for|at))"
)
FOOTER_SPLIT_RE = re.compile(
    r"(?i)(?:is an equal opportunity employer|this email was intended for|"
    r"please do(?:n't| not) reply to this email|check out our additional openings|"
    r"you are receiving this email because|manage your email preferences|"
    r"do not share this email|manage your notifications|unsubscribe)"
)

GMAIL_TABLE_RE = re.compile(
    r"^([0-9A-Za-z_-]{10,32})\s{2,}(.+?)\s{2,}(.+?)\s{2,}([A-Z][a-z]{2},\s+\d{1,2}\s+[A-Z][a-z]{2}\s+\d{4}.*)$"
)
IMAP_LIST_RE = re.compile(r'^\(([^)]*)\)\s+(?:"([^"]*)"|NIL)\s+(.+)$')

OA_CHANNEL_RE = re.compile(
    r"(?i)(?:hackerrank|codesignal|codility|hirevue|karat|coderpad|testgorilla|shl|pymetrics|goodtime|modernloop|calendly)"
)
LI_INDEED_REPLY_RE = re.compile(
    r"(?i)(?:jobs-noreply@linkedin\.com|messages-noreply@linkedin\.com|inmail-hit-reply@linkedin\.com|"
    r"hit-reply@linkedin\.com|indeedemail\.com|do-not-reply@indeed\.com|messages@indeed\.com)"
)
ATS_CHANNEL_RE = re.compile(
    r"(?i)(?:workday|myworkday|greenhouse|lever|smartrecruiters|icims|ashby|recruitee|bamboohr)"
)

DEFAULT_CONFIG: dict[str, Any] = {
    "gmail_label": "JobAlerts",
    "gmail_extra_senders": [
        "donotreply@jobalert.indeed.com",
        "donotreply@match.indeed.com",
        "jobalerts-noreply@linkedin.com",
    ],
    "default_lookback": "3d",
    "sheets_enabled": False,
    "spreadsheet_id": "",
    "applications_tab": "Applications",
    "reject_protected_category_only": False,
    "pre_filter_foreign_lang_keywords": [],
    "pre_filter_protected_category_keywords": [],
    "pre_filter_aggregator_keywords": [],
    "pre_filter_non_it_keywords": [
        "accountant",
        "accounting",
        "bookkeeping",
        "cashier",
        "warehouse worker",
        "store clerk",
        "call center",
        "telemarketing",
        "receptionist",
        "waitress",
        "waiter",
        "barista",
        "chef",
        "driver",
        "courier",
        "nurse",
        "pharmacist",
        "hairdresser",
        "beautician",
        "sales representative",
        "human resources",
        "payroll specialist",
        "back office",
    ],
    "software_title_safeguard_keywords": [
        "software",
        "developer",
        "engineer",
        "programming",
        "programmer",
        "firmware",
        "embedded",
        "backend",
        "frontend",
        "full stack",
        "full-stack",
        "devops",
        "sre",
        "sde",
        "swe",
        "java",
        "c++",
        "python",
        "rust",
        "golang",
        "cloud",
        "data engineer",
        "computer science",
    ],
    "stale_applied_reminder_days": 7,
    "tracked_watch_companies": [],
    "silent_ats_portals": [],
    "watch_phone_prefixes": [],
}

LIST_CONFIG_KEYS = {
    "gmail_extra_senders",
    "pre_filter_foreign_lang_keywords",
    "pre_filter_protected_category_keywords",
    "pre_filter_aggregator_keywords",
    "pre_filter_non_it_keywords",
    "software_title_safeguard_keywords",
    "tracked_watch_companies",
    "silent_ats_portals",
    "watch_phone_prefixes",
}
BOOL_CONFIG_KEYS = {"sheets_enabled", "reject_protected_category_only"}
INT_CONFIG_KEYS = {"stale_applied_reminder_days"}


def parse_csv_list(raw: str) -> list[str]:
    return [item.strip() for item in raw.split(",") if item.strip()]


def load_config(workspace_root: Path) -> dict[str, Any]:
    cfg: dict[str, Any] = {
        k: (list(v) if isinstance(v, list) else v) for k, v in DEFAULT_CONFIG.items()
    }
    cfg_path = workspace_root / "config.md"
    if not cfg_path.is_file():
        cfg_path = workspace_root / "config.example.md"
    if not cfg_path.is_file():
        return cfg

    text = cfg_path.read_text(encoding="utf-8", errors="replace")
    kv_re = re.compile(r"^\s*-\s*`([a-z0-9_]+)`\s*:\s*`([^`]*)`", re.MULTILINE)
    for key, val in kv_re.findall(text):
        val = val.strip()
        if key in LIST_CONFIG_KEYS:
            cfg[key] = parse_csv_list(val)
        elif key in BOOL_CONFIG_KEYS:
            cfg[key] = val.lower() in ("true", "1", "yes")
        elif key in INT_CONFIG_KEYS:
            try:
                cfg[key] = max(1, int(val))
            except ValueError:
                pass
        else:
            cfg[key] = val
    return cfg


def parse_lookback_days(raw: str, fallback: int = 3) -> int:
    m = re.search(r"(\d+)", str(raw or ""))
    if not m:
        return fallback
    return max(1, int(m.group(1)))


def redact_secrets(text: str) -> str:
    if not text:
        return ""
    out = JWT_RE.sub("[REDACTED_TOKEN]", text)
    out = SECRET_PARAM_RE.sub(r"\1[REDACTED_TOKEN]", out)
    return out


def sanitize_gmail_term(term: str) -> str:
    cleaned = re.sub(r'["():\\\r\n\t\x00-\x1f]+', " ", term or "")
    for token in cleaned.split():
        token = token.lstrip("-+")
        if len(token) >= 3:
            return token
    return ""


def canonicalize_url(url: str) -> str:
    if not url or not url.strip():
        return ""
    u = url.strip().strip("<>\"'()")
    m_li = LINKEDIN_JOB_RE.search(u)
    if m_li:
        return f"https://www.linkedin.com/jobs/view/{m_li.group(1)}/"

    m_in = INDEED_VIEW_RE.search(u)
    if m_in:
        return f"https://www.indeed.com/viewjob?jk={m_in.group(1)}"

    # Drop opaque Indeed redirect URLs without a jk= job key
    if re.search(r"(?i)indeed\.[a-z.]+/(?:rc/clk|pagead|clk|r/)", u) and len(u) > 100:
        return ""

    u = redact_secrets(u)
    try:
        parts = urlsplit(u)
        if parts.scheme.lower() not in ("http", "https"):
            return ""
        clean_params: list[tuple[str, str]] = []
        for k, v in parse_qsl(parts.query, keep_blank_values=False):
            kl = k.lower()
            if kl.startswith("utm_") or kl in TRACKING_PARAMS:
                continue
            if kl in (
                "access_token",
                "id_token",
                "refresh_token",
                "auth_token",
                "jwt",
                "session_token",
                "token",
            ):
                clean_params.append((k, "[REDACTED_TOKEN]"))
            else:
                clean_params.append((k, redact_secrets(v)))
        return urlunsplit((parts.scheme, parts.netloc, parts.path, urlencode(clean_params), ""))
    except ValueError:
        return redact_secrets(u)


def clean_html_to_text(raw: str) -> str:
    if not raw:
        return ""
    text = re.sub(r"(?is)<style[^>]*>.*?</style>", " ", raw)
    text = re.sub(r"(?is)<script[^>]*>.*?</script>", " ", text)
    text = re.sub(r"(?is)<head[^>]*>.*?</head>", " ", text)
    text = re.sub(r"(?is)<!--.*?-->", " ", text)
    text = re.sub(r"<[^>]+>", " ", text)
    text = html.unescape(text)
    text = FOOTER_SPLIT_RE.split(text, maxsplit=1)[0]
    text = redact_secrets(text)
    text = LONG_URL_RE.sub("[LONG_URL_STRIPPED]", text)
    return re.sub(r"\s+", " ", text).strip()


def html_to_lines(raw: str) -> str:
    if not raw:
        return ""
    text = re.sub(r"(?is)<style[^>]*>.*?</style>", " ", raw)
    text = re.sub(r"(?is)<script[^>]*>.*?</script>", " ", text)
    text = re.sub(r"(?is)<head[^>]*>.*?</head>", " ", text)
    text = re.sub(r"(?i)<br\s*/?>", "\n", text)
    text = re.sub(r"(?i)</(?:p|div|tr|li|td|h[1-6])>", "\n", text)
    text = re.sub(r"<[^>]+>", " ", text)
    return html.unescape(text)


def normalize_key(text: str) -> str:
    return re.sub(r"[^a-z0-9]+", " ", (text or "").lower()).strip()


def truncate_str(text: str, max_len: int) -> str:
    if not text or len(text) <= max_len:
        return text or ""
    return text[: max_len - 3].rstrip() + "..."


def compile_keyword_pattern(keywords: Sequence[str]) -> re.Pattern[str] | None:
    cleaned = [kw.strip() for kw in keywords if kw and kw.strip()]
    if not cleaned:
        return None
    parts: list[str] = []
    for kw in cleaned:
        esc = re.escape(kw)
        prefix = r"(?<!\w)" if re.match(r"^\w", kw) else ""
        suffix = r"(?!\w)" if re.search(r"\w$", kw) else ""
        parts.append(f"{prefix}{esc}{suffix}")
    return re.compile("(?i)(?:" + "|".join(parts) + ")")


def load_state(state_file: Path) -> dict[str, Any]:
    if state_file.is_file():
        try:
            data = json.loads(state_file.read_text(encoding="utf-8"))
            if isinstance(data, dict) and isinstance(data.get("seen"), list):
                return data
        except (OSError, json.JSONDecodeError):
            pass
    return {"last_run_utc": "", "seen": []}


def save_state(state_file: Path, state_obj: dict[str, Any], dry_run: bool) -> dict[str, Any]:
    seen = list(state_obj.get("seen", []))
    if len(seen) > MAX_SEEN_IDS:
        seen = seen[-MAX_SEEN_IDS:]
    out = {
        "last_run_utc": dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "seen": seen,
    }
    if not dry_run:
        state_file.parent.mkdir(parents=True, exist_ok=True)
        state_file.write_text(json.dumps(out, indent=2) + "\n", encoding="utf-8")
    return out


def mark_processed_ids(state_file: Path, raw_ids: str, dry_run: bool) -> tuple[int, int]:
    state = load_state(state_file)
    seen_list: list[dict[str, str]] = [
        e for e in state.get("seen", []) if isinstance(e, dict) and e.get("id")
    ]
    existing: set[str] = {str(e["id"]) for e in seen_list}
    now_utc = dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    added = 0
    for token in re.split(r"[,\s;]+", raw_ids.strip()):
        msg_id = token.strip()
        if msg_id and VALID_ID_RE.match(msg_id) and msg_id not in existing:
            existing.add(msg_id)
            seen_list.append({"id": msg_id, "at": now_utc})
            added += 1
    state["seen"] = seen_list
    final_state = save_state(state_file, state, dry_run=dry_run)
    return added, len(final_state["seen"])


def _extract_frontmatter_field(head: str, key: str) -> str:
    m = re.search(rf'(?m)^{re.escape(key)}:\s*"?([^"\r\n]+)"?', head)
    return m.group(1).strip() if m else ""


def read_local_vault_applications(workspace_root: Path) -> list[dict[str, str]]:
    apps_dir = workspace_root / "Applications"
    if not apps_dir.is_dir():
        return []
    rows: list[dict[str, str]] = []
    for md_file in sorted(apps_dir.glob("*.md")):
        try:
            lines = md_file.read_text(encoding="utf-8", errors="replace").splitlines()[:40]
        except OSError:
            continue
        head = "\n".join(lines)
        rows.append(
            {
                "row": "Vault",
                "date": _extract_frontmatter_field(head, "date_detected"),
                "company": _extract_frontmatter_field(head, "company"),
                "role": _extract_frontmatter_field(head, "role"),
                "status": _extract_frontmatter_field(head, "status"),
                "url": canonicalize_url(_extract_frontmatter_field(head, "posting_url")),
            }
        )
    return rows


def infer_reply_channel(sender: str, subject: str) -> str:
    combined = f"{sender} {subject}"
    if OA_CHANNEL_RE.search(combined):
        return "OA_SCHEDULE"
    if LI_INDEED_REPLY_RE.search(sender or ""):
        return "LINKEDIN_INDEED"
    return "ATS_COMPANY"


def _decode_mime_header(raw_val: str | None) -> str:
    if not raw_val:
        return ""
    chunks: list[str] = []
    for part, charset in decode_header(raw_val):
        if isinstance(part, bytes):
            enc = charset or "utf-8"
            try:
                chunks.append(part.decode(enc, errors="replace"))
            except LookupError:
                chunks.append(part.decode("utf-8", errors="replace"))
        else:
            chunks.append(str(part))
    return "".join(chunks).strip()


def _extract_email_body(msg: Message) -> str:
    html_parts: list[str] = []
    plain_parts: list[str] = []
    if msg.is_multipart():
        for part in msg.walk():
            disp = str(part.get("Content-Disposition") or "").lower()
            if "attachment" in disp:
                continue
            ctype = part.get_content_type()
            if ctype not in ("text/plain", "text/html"):
                continue
            payload = part.get_payload(decode=True)
            if not isinstance(payload, bytes):
                continue
            charset = part.get_content_charset() or "utf-8"
            try:
                decoded = payload.decode(charset, errors="replace")
            except LookupError:
                decoded = payload.decode("utf-8", errors="replace")
            if ctype == "text/html":
                html_parts.append(decoded)
            else:
                plain_parts.append(decoded)
    else:
        payload = msg.get_payload(decode=True)
        if isinstance(payload, bytes):
            charset = msg.get_content_charset() or "utf-8"
            try:
                decoded = payload.decode(charset, errors="replace")
            except LookupError:
                decoded = payload.decode("utf-8", errors="replace")
            if msg.get_content_type() == "text/html":
                html_parts.append(decoded)
            else:
                plain_parts.append(decoded)
    if html_parts:
        return "\n".join(html_parts)
    return "\n".join(plain_parts)


def _stable_imap_msg_id(msg: Message, fallback_key: str) -> str:
    raw_mid = str(msg.get("Message-ID") or "").strip()
    basis = raw_mid if raw_mid else fallback_key
    return "imap_" + hashlib.sha256(basis.encode("utf-8", errors="replace")).hexdigest()[:20]


def _quote_imap_mailbox(mailbox: str) -> str:
    name = mailbox.strip()
    if " " in name and not (name.startswith('"') and name.endswith('"')):
        return f'"{name}"'
    return name


def _discover_imap_special_mailboxes(conn: Any) -> tuple[str | None, str | None]:
    """Detect RFC 6154 \\Junk and \\All mailboxes from IMAP LIST output."""
    junk_box: str | None = None
    all_box: str | None = None
    try:
        status, lines = conn.list()
    except (AttributeError, imaplib.IMAP4.error, OSError):
        return None, None
    if status != "OK" or not lines:
        return None, None
    for raw_line in lines:
        if isinstance(raw_line, bytes):
            line = raw_line.decode("utf-8", errors="replace").strip()
        elif isinstance(raw_line, str):
            line = raw_line.strip()
        else:
            continue
        m = IMAP_LIST_RE.match(line)
        if not m:
            continue
        flags = {tok.lower() for tok in m.group(1).split()}
        name = m.group(3).strip()
        if name.startswith('"') and name.endswith('"') and len(name) >= 2:
            name = name[1:-1]
        if r"\junk" in flags and junk_box is None:
            junk_box = name
        if r"\all" in flags and all_box is None:
            all_box = name
    return junk_box, all_box


def fetch_via_imap(
    cfg: dict[str, Any],
    days: int,
    active_companies: set[str],
    now_local: dt.datetime,
    imap_factory: Callable[[str, int, ssl.SSLContext], Any] | None = None,
) -> tuple[list[dict[str, Any]], list[dict[str, Any]], list[str]]:
    """Fetch replies and alerts via read-only IMAP using env-var credentials."""
    user = os.environ.get("JOB_SEARCH_IMAP_USER", "").strip()
    password = os.environ.get("JOB_SEARCH_IMAP_APP_PASSWORD", "").strip()
    host = os.environ.get("JOB_SEARCH_IMAP_HOST", "imap.gmail.com").strip() or "imap.gmail.com"
    try:
        port = int(os.environ.get("JOB_SEARCH_IMAP_PORT", "993").strip() or "993")
    except ValueError:
        port = 993

    if not user or not password:
        return (
            [],
            [],
            [
                (
                    "IMAP credentials missing: export JOB_SEARCH_IMAP_USER and "
                    "JOB_SEARCH_IMAP_APP_PASSWORD in your environment."
                )
            ],
        )

    since_date = (now_local - dt.timedelta(days=max(1, days))).strftime("%d-%b-%Y")
    label = str(cfg.get("gmail_label") or "JobAlerts").strip()
    alert_senders = [s.lower() for s in cfg.get("gmail_extra_senders", []) if s]
    comp_re = compile_keyword_pattern(sorted(active_companies))

    raw_replies: list[dict[str, Any]] = []
    raw_alerts: list[dict[str, Any]] = []
    errors: list[str] = []

    ssl_ctx = ssl.create_default_context()
    factory = imap_factory or (lambda h, p, ctx: imaplib.IMAP4_SSL(h, p, ssl_context=ctx))
    conn: Any = None
    try:
        conn = factory(host, port, ssl_ctx)
        conn.login(user, password)

        def _scan_mailbox(mailbox: str) -> tuple[bool, list[tuple[str, Message]]]:
            out: list[tuple[str, Message]] = []
            quoted = _quote_imap_mailbox(mailbox)
            try:
                status, _ = conn.select(quoted, readonly=True)
            except (imaplib.IMAP4.error, OSError):
                return False, out
            if status != "OK":
                return False, out
            status, data = conn.search(None, "SINCE", since_date)
            if status != "OK" or not data or not data[0]:
                return True, out
            for seq in data[0].split():
                f_status, f_data = conn.fetch(seq, "(RFC822)")
                if f_status != "OK" or not f_data:
                    continue
                raw_bytes = None
                for entry in f_data:
                    if isinstance(entry, tuple) and len(entry) >= 2 and isinstance(entry[1], bytes):
                        raw_bytes = entry[1]
                        break
                if not raw_bytes:
                    continue
                parsed = email.message_from_bytes(raw_bytes)
                msg_id = _stable_imap_msg_id(parsed, f"{mailbox}:{seq.decode('ascii', errors='ignore')}")
                out.append((msg_id, parsed))
            return True, out

        def _scan_first_available(candidates: Sequence[str | None]) -> list[tuple[str, Message]]:
            tried: set[str] = set()
            for cand in candidates:
                if not cand or cand in tried:
                    continue
                tried.add(cand)
                ok, msgs = _scan_mailbox(cand)
                if ok:
                    return msgs
            return []

        spam_override = os.environ.get("JOB_SEARCH_IMAP_SPAM_MAILBOX", "").strip()
        all_override = os.environ.get("JOB_SEARCH_IMAP_ALL_MAILBOX", "").strip()
        discovered_junk, discovered_all = _discover_imap_special_mailboxes(conn)

        spam_candidates: list[str | None] = (
            [spam_override] if spam_override else [discovered_junk, "[Gmail]/Spam", "Spam", "Junk"]
        )
        all_candidates: list[str | None] = (
            [all_override]
            if all_override
            else [discovered_all, "[Gmail]/All Mail", "All Mail", "INBOX"]
        )

        spam_ids: set[str] = set()
        seen_alert_ids: set[str] = set()
        seen_reply_ids: set[str] = set()

        _, alert_box_messages = _scan_mailbox(label)
        for msg_id, parsed in alert_box_messages:
            seen_alert_ids.add(msg_id)
            raw_alerts.append(
                {
                    "id": msg_id,
                    "from": _decode_mime_header(parsed.get("From")),
                    "subject": _decode_mime_header(parsed.get("Subject")),
                    "date": _decode_mime_header(parsed.get("Date")),
                    "body": _extract_email_body(parsed),
                }
            )

        spam_messages = _scan_first_available(spam_candidates)
        for msg_id, _ in spam_messages:
            spam_ids.add(msg_id)

        all_messages = _scan_first_available(all_candidates)

        for msg_id, parsed in spam_messages + all_messages:
            sender = _decode_mime_header(parsed.get("From"))
            subject = _decode_mime_header(parsed.get("Subject"))
            date_str = _decode_mime_header(parsed.get("Date"))
            body = _extract_email_body(parsed)
            sender_low = sender.lower()

            if msg_id in seen_alert_ids:
                continue
            if any(s in sender_low for s in alert_senders):
                seen_alert_ids.add(msg_id)
                raw_alerts.append(
                    {
                        "id": msg_id,
                        "from": sender,
                        "subject": subject,
                        "date": date_str,
                        "body": body,
                    }
                )
                continue

            if msg_id in seen_reply_ids:
                continue
            combined_hdr = f"{sender} {subject}"
            is_oa = bool(OA_CHANNEL_RE.search(combined_hdr))
            is_li_in = bool(LI_INDEED_REPLY_RE.search(sender))
            is_ats = bool(ATS_CHANNEL_RE.search(combined_hdr)) or bool(
                comp_re and comp_re.search(combined_hdr)
            )
            if is_oa or is_li_in or is_ats:
                seen_reply_ids.add(msg_id)
                raw_replies.append(
                    {
                        "id": msg_id,
                        "channel": infer_reply_channel(sender, subject),
                        "from": sender,
                        "subject": subject,
                        "date": date_str,
                        "in_spam": msg_id in spam_ids,
                        "body": body,
                    }
                )
    except (imaplib.IMAP4.error, OSError, ssl.SSLError) as exc:
        errors.append(f"IMAP_FETCH_ERROR: {type(exc).__name__}: {exc}")
    finally:
        if conn is not None:
            with contextlib.suppress(imaplib.IMAP4.error, OSError):
                conn.logout()

    return raw_replies, raw_alerts, errors


def read_google_sheets(
    cfg: dict[str, Any],
    fixtures_dir: Path | None,
    retry_delay_sec: float,
    sheets_payload_override: dict[str, Any] | None = None,
) -> tuple[list[dict[str, str]], str, int]:
    """Return (rows, warning_or_error, attempts_made)."""
    if not cfg.get("sheets_enabled"):
        return [], "", 0
    sheet_id = str(cfg.get("spreadsheet_id") or "").strip()
    if not sheet_id or sheet_id.startswith("<YOUR_"):
        return [], "", 0
    tab = str(cfg.get("applications_tab") or "Applications").strip()

    payload: dict[str, Any] | None = sheets_payload_override
    if payload is None and fixtures_dir is not None:
        fixture_file = fixtures_dir / "sheets.json"
        if not fixture_file.is_file():
            return [], "", 0
        payload = json.loads(fixture_file.read_text(encoding="utf-8"))

    if payload is not None:
        statuses = payload.get("attempt_statuses")
        if not isinstance(statuses, list) or not statuses:
            statuses = [payload.get("status", 200)]
        attempts = 0
        last_err = ""
        for idx, status in enumerate(statuses[:2]):
            attempts = idx + 1
            if int(status) == 200:
                rows = []
                for r_idx, raw_r in enumerate(payload.get("rows", []), start=2):
                    rows.append(
                        {
                            "row": f"R{r_idx}",
                            "date": str(raw_r.get("date", "")).strip(),
                            "company": str(raw_r.get("company", "")).strip(),
                            "role": str(raw_r.get("role", "")).strip(),
                            "status": str(raw_r.get("status", "")).strip(),
                            "url": canonicalize_url(str(raw_r.get("url", ""))),
                        }
                    )
                return rows, "", attempts
            last_err = str(payload.get("error", f"HTTP {status} Quota exceeded"))
            if attempts == 1 and re.search(r"429|quota|rate|exhausted", last_err, re.IGNORECASE):
                if retry_delay_sec > 0:
                    time.sleep(retry_delay_sec)
            else:
                break
        return [], last_err, attempts

    gsheets_bin = shutil.which("gsheets")
    if not gsheets_bin:
        return [], "gsheets CLI not found (falling back to local Applications/*.md)", 0

    last_err = ""
    attempts = 0
    for attempt in (1, 2):
        attempts = attempt
        try:
            proc = subprocess.run(
                [gsheets_bin, "readonly", "read", sheet_id, f"{tab}!A1:J500"],
                capture_output=True,
                text=True,
                encoding="utf-8",
                errors="replace",
                timeout=30,
                check=False,
            )
            combined = (proc.stdout or "") + ("\n" + proc.stderr if proc.stderr else "")
            if proc.returncode == 0:
                rows = []
                lines = [ln for ln in (proc.stdout or "").splitlines() if ln.strip()]
                for i, ln in enumerate(lines[1:], start=2):
                    cols = ln.split("\t")
                    if len(cols) < 3:
                        continue
                    rows.append(
                        {
                            "row": f"R{i}",
                            "date": cols[0].strip(),
                            "company": cols[1].strip(),
                            "role": cols[2].strip(),
                            "status": cols[7].strip() if len(cols) >= 8 else "",
                            "url": canonicalize_url(cols[8]) if len(cols) >= 9 else "",
                        }
                    )
                return rows, "", attempts
            last_err = combined.strip() or f"gsheets exited with code {proc.returncode}"
            if attempt == 1 and re.search(r"429|quota|rate|exhausted", last_err, re.IGNORECASE):
                if retry_delay_sec > 0:
                    time.sleep(retry_delay_sec)
            else:
                break
        except (OSError, subprocess.SubprocessError) as exc:
            last_err = str(exc)
            break
    return [], last_err, attempts


def parse_gmail_search_table(text: str) -> list[dict[str, str]]:
    rows: list[dict[str, str]] = []
    for line in (text or "").splitlines():
        m = GMAIL_TABLE_RE.match(line.strip())
        if m:
            rows.append(
                {
                    "id": m.group(1).strip(),
                    "from": m.group(2).strip(),
                    "subject": m.group(3).strip(),
                    "date": m.group(4).strip(),
                }
            )
    return rows


def run_gmail_search(gmail_bin: str, query: str) -> tuple[list[dict[str, str]], str]:
    try:
        proc = subprocess.run(
            [gmail_bin, "readonly", "search", query],
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=30,
            check=False,
        )
        if proc.returncode != 0:
            err = (proc.stderr or proc.stdout or f"gmail exited {proc.returncode}").strip()
            return [], err
        return parse_gmail_search_table(proc.stdout or ""), ""
    except (OSError, subprocess.SubprocessError) as exc:
        return [], str(exc)


def run_gmail_get(gmail_bin: str, msg_id: str) -> tuple[str, str, str]:
    try:
        proc = subprocess.run(
            [gmail_bin, "readonly", "get", msg_id],
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=30,
            check=False,
        )
        raw = proc.stdout or ""
    except (OSError, subprocess.SubprocessError):
        return "", "", ""
    parts = re.split(r"(?m)^---\s*$", raw, maxsplit=1)
    header = parts[0]
    body = parts[1] if len(parts) > 1 else raw
    m_from = re.search(r"(?m)^From:\s*(.+)$", header)
    m_subj = re.search(r"(?m)^Subject:\s*(.+)$", header)
    return (
        m_from.group(1).strip() if m_from else "",
        m_subj.group(1).strip() if m_subj else "",
        body,
    )


def extract_offers_from_alert(
    email_id: str, sender: str, subject: str, body: str
) -> list[dict[str, str]]:
    offers: list[dict[str, str]] = []
    sender_low = (sender or "").lower()

    # LinkedIn digest parser
    if "linkedin" in sender_low or LINKEDIN_JOB_RE.search(body or ""):
        plain = html_to_lines(body)
        seen_job_ids: set[str] = set()
        prev_end = 0
        noise_li_line = re.compile(
            r"(?i)(?:^(?:hi|hello)\b|recommended for you|is actively hiring|view job|"
            r"easy apply|apply with resume|see all jobs|manage your|your job alert|"
            r"new jobs match|you(?:'ll| will) receive|alumni)"
        )
        for m in LINKEDIN_JOB_RE.finditer(plain):
            job_id = m.group(1)
            if job_id in seen_job_ids:
                prev_end = m.end()
                continue
            seen_job_ids.add(job_id)
            chunk = plain[prev_end : m.start()]
            prev_end = m.end()
            raw_lines = [re.sub(r"\s+", " ", ln).strip() for ln in chunk.splitlines() if ln.strip()]
            chunk_lines = [
                ln
                for ln in raw_lines
                if not re.match(r"^-{4,}$", ln)
                and not ln.startswith('("')
                and not noise_li_line.search(ln)
            ]
            filtered = [
                ln
                for ln in chunk_lines
                if not re.match(r"^(?:[€$£]?\s*\d{1,3}[.,]\d{3}|.*(?:/year|per year)$)", ln, re.IGNORECASE)
            ]
            if len(filtered) > 3:
                filtered = filtered[-3:]
            title = filtered[0] if len(filtered) >= 1 else subject
            comp = filtered[1] if len(filtered) >= 2 else ""
            loc = filtered[2] if len(filtered) >= 3 else ""
            if comp and not loc:
                m_split = re.match(r"^(.+?)\s*[\u00b7\u2022|-]\s*(.+)$", comp)
                if m_split:
                    comp, loc = m_split.group(1).strip(), m_split.group(2).strip()
            offers.append(
                {
                    "email_id": email_id,
                    "source": "LinkedIn",
                    "title": title,
                    "company": comp,
                    "location": loc,
                    "url": f"https://www.linkedin.com/jobs/view/{job_id}/",
                    "snippet": "",
                }
            )
        if not seen_job_ids:
            offers.append(
                {
                    "email_id": email_id,
                    "source": "LinkedIn",
                    "title": subject,
                    "company": "",
                    "location": "",
                    "url": "",
                    "snippet": truncate_str(clean_html_to_text(body), 200),
                }
            )
        return offers

    # Indeed match parser
    if "match.indeed" in sender_low or re.search(r"(?i)your profile (?:looks like a )?match", body or ""):
        plain = html_to_lines(body)
        m_jk = INDEED_VIEW_RE.search(body or "")
        url = f"https://www.indeed.com/viewjob?jk={m_jk.group(1)}" if m_jk else ""
        before_footer = re.split(
            r"(?i)(?:view job:|want to receive|unsubscribe)",
            plain,
            maxsplit=1,
        )[0]
        lines = [
            re.sub(r"\s+", " ", ln).strip()
            for ln in before_footer.splitlines()
            if ln.strip()
            and not re.match(r"(?i)^(?:hi|hello|your profile|take a look)", ln.strip())
        ]
        offers.append(
            {
                "email_id": email_id,
                "source": "Indeed-Match",
                "title": lines[0] if len(lines) >= 1 else subject,
                "company": lines[1] if len(lines) >= 2 else "",
                "location": lines[2] if len(lines) >= 3 else "",
                "url": url,
                "snippet": " | ".join(lines[3:]) if len(lines) >= 4 else "",
            }
        )
        return offers

    # Indeed job alert digest parser
    if "indeed" in sender_low:
        plain = html_to_lines(body)
        clean_body = re.split(
            r"(?i)(?:do not share this email|manage (?:your )?(?:notifications|alerts)|"
            r"edit this alert|unsubscribe|see all results|you are receiving this email)",
            plain,
            maxsplit=1,
        )[0]
        url_tokens: list[str] = []

        def _capture_url(match: re.Match[str]) -> str:
            url_tokens.append(canonicalize_url(match.group(0)))
            return f"<<<URL_{len(url_tokens) - 1}>>>"

        tokenized = re.sub(r"https?://\S+", _capture_url, clean_body)
        parts = re.split(r"<<<URL_(\d+)>>>", tokenized)
        parsed_any = False
        for i in range(0, len(parts), 2):
            blk = parts[i]
            associated_url = ""
            if i + 1 < len(parts):
                idx = int(parts[i + 1])
                associated_url = url_tokens[idx] if idx < len(url_tokens) else ""
            b_lines = [
                re.sub(r"\s+", " ", ln).strip()
                for ln in blk.splitlines()
                if ln.strip()
                and not re.match(
                    r"(?i)^(?:easily apply|responsive employer|new|"
                    r"view (?:matching )?results.*|indeed job alert.*|\d+-\d+\s+of\s+\d+)$",
                    ln.strip(),
                )
            ]
            flat = " ".join(b_lines)
            if not b_lines or len(flat) < 15:
                continue
            parsed_any = True
            title = b_lines[0]
            comp_loc = b_lines[1] if len(b_lines) >= 2 else ""
            comp, loc = comp_loc, ""
            m_cl = re.match(r"^(.+?)\s+-\s+(.+)$", comp_loc)
            if m_cl:
                comp, loc = m_cl.group(1).strip(), m_cl.group(2).strip()
            snip = " | ".join(b_lines[2:]) if len(b_lines) >= 3 else ""
            offers.append(
                {
                    "email_id": email_id,
                    "source": "Indeed-Alert",
                    "title": title,
                    "company": comp,
                    "location": loc,
                    "url": associated_url,
                    "snippet": snip,
                }
            )
        if not parsed_any:
            offers.append(
                {
                    "email_id": email_id,
                    "source": "Indeed-Alert",
                    "title": subject,
                    "company": "",
                    "location": "",
                    "url": "",
                    "snippet": truncate_str(clean_html_to_text(body), 220),
                }
            )
        return offers

    # Fallback for other alert senders
    offers.append(
        {
            "email_id": email_id,
            "source": "Email",
            "title": subject,
            "company": sender,
            "location": "",
            "url": "",
            "snippet": truncate_str(clean_html_to_text(body), 260),
        }
    )
    return offers


def collect_digest(
    workspace_root: Path,
    days_override: int | None = None,
    fixtures_dir: Path | None = None,
    now_override: dt.datetime | None = None,
    retry_delay_sec: float = 2.0,
    input_payload: dict[str, Any] | None = None,
    use_imap: bool = False,
    imap_factory: Callable[[str, int, ssl.SSLContext], Any] | None = None,
) -> dict[str, Any]:
    cfg = load_config(workspace_root)
    days = days_override if days_override is not None else parse_lookback_days(cfg.get("default_lookback", "3d"))
    state_file = workspace_root / ".agents" / "state" / "processed-emails.json"
    state = load_state(state_file)
    seen_ids: set[str] = {
        str(e["id"]) for e in state.get("seen", []) if isinstance(e, dict) and e.get("id")
    }
    now_local = now_override or dt.datetime.now()

    vault_rows = read_local_vault_applications(workspace_root)
    sheets_override = (
        input_payload.get("sheets")
        if isinstance(input_payload, dict) and isinstance(input_payload.get("sheets"), dict)
        else None
    )
    sheet_rows, sheet_warning, sheet_attempts = read_google_sheets(
        cfg,
        fixtures_dir=fixtures_dir,
        retry_delay_sec=retry_delay_sec,
        sheets_payload_override=sheets_override,
    )
    sheet_fallback_used = False
    if sheet_rows:
        tracked_rows = sheet_rows
    else:
        tracked_rows = list(vault_rows)
        if sheet_warning:
            sheet_fallback_used = True

    dedup_urls: set[str] = set()
    dedup_pairs: set[str] = set()
    active_companies: set[str] = set()

    for row in vault_rows + sheet_rows:
        if row.get("url"):
            dedup_urls.add(row["url"].lower())
        c_key = normalize_key(row.get("company", ""))
        r_key = normalize_key(row.get("role", ""))
        if c_key and r_key:
            dedup_pairs.add(f"{c_key}|{r_key}")
        status_low = (row.get("status") or "").lower()
        if status_low not in ("rejected", "discarded") and row.get("company"):
            term = sanitize_gmail_term(row["company"])
            if term:
                active_companies.add(term)

    for extra_comp in cfg.get("tracked_watch_companies", []):
        term = sanitize_gmail_term(extra_comp)
        if term:
            active_companies.add(term)

    stale_days = int(cfg.get("stale_applied_reminder_days", 7))
    stale_applied: list[str] = []
    for row in tracked_rows:
        status_low = (row.get("status") or "").lower()
        if status_low == "applied" and re.match(r"^\d{4}-\d{2}-\d{2}$", row.get("date", "")):
            try:
                applied_dt = dt.datetime.strptime(row["date"], "%Y-%m-%d")
                age_days = (now_local.date() - applied_dt.date()).days
                if age_days >= stale_days:
                    stale_applied.append(
                        f"{row['company']} ({row['role']}, applied {row['date']}, {age_days}d ago)"
                    )
            except ValueError:
                pass

    reply_errors: list[str] = []
    alert_error = ""
    raw_replies: list[dict[str, Any]] = []
    raw_alerts: list[dict[str, Any]] = []

    if input_payload is not None:
        raw_replies = list(input_payload.get("replies") or [])
        raw_alerts = list(input_payload.get("alerts") or [])
    elif fixtures_dir is not None:
        rep_file = fixtures_dir / "replies.json"
        if rep_file.is_file():
            raw_replies = json.loads(rep_file.read_text(encoding="utf-8"))
        al_file = fixtures_dir / "alerts.json"
        if al_file.is_file():
            raw_alerts = json.loads(al_file.read_text(encoding="utf-8"))
    elif use_imap:
        raw_replies, raw_alerts, imap_errors = fetch_via_imap(
            cfg=cfg,
            days=days,
            active_companies=active_companies,
            now_local=now_local,
            imap_factory=imap_factory,
        )
        reply_errors.extend(imap_errors)
    else:
        gmail_bin = shutil.which("gmail")
        if not gmail_bin:
            reply_errors.append(
                "gmail CLI not found (use --imap, --from-stdin-json, or Gmail MCP; see docs/setup-integrations.md)"
            )
        else:
            label = str(cfg.get("gmail_label") or "JobAlerts").strip()
            spam_rows, _ = run_gmail_search(gmail_bin, f"in:spam newer_than:{days}d")
            spam_ids = {r["id"] for r in spam_rows}

            comp_clause = " OR ".join(sorted(active_companies))
            ats_clause = (
                "workday OR myworkday OR greenhouse OR lever OR smartrecruiters "
                "OR icims OR ashby OR recruitee OR bamboohr"
            )
            ch1_terms = f"{comp_clause} OR {ats_clause}" if comp_clause else ats_clause
            channels = [
                ("ATS_COMPANY", f"in:anywhere ({ch1_terms}) newer_than:{days}d -label:{label}"),
                (
                    "OA_SCHEDULE",
                    (
                        f"in:anywhere (hackerrank OR codesignal OR codility OR hirevue OR karat OR coderpad "
                        f"OR testgorilla OR shl OR pymetrics OR goodtime OR modernloop OR calendly) "
                        f"newer_than:{days}d -label:{label}"
                    ),
                ),
                (
                    "LINKEDIN_INDEED",
                    (
                        f"in:anywhere (from:jobs-noreply@linkedin.com OR from:messages-noreply@linkedin.com "
                        f"OR from:inmail-hit-reply@linkedin.com OR from:hit-reply@linkedin.com "
                        f"OR from:indeedemail.com OR from:do-not-reply@indeed.com OR from:messages@indeed.com) "
                        f"newer_than:{days}d -label:{label}"
                    ),
                ),
            ]
            seen_reply_ids: set[str] = set()
            for ch_name, query in channels:
                rows, err = run_gmail_search(gmail_bin, query)
                if err:
                    reply_errors.append(f"{ch_name}: {err}")
                for r in rows:
                    if r["id"] not in seen_reply_ids:
                        seen_reply_ids.add(r["id"])
                        raw_replies.append(
                            {
                                "id": r["id"],
                                "channel": ch_name,
                                "from": r["from"],
                                "subject": r["subject"],
                                "date": r["date"],
                                "in_spam": r["id"] in spam_ids,
                                "needs_fetch": True,
                            }
                        )

            extra_senders = [f"from:{s}" for s in cfg.get("gmail_extra_senders", []) if s]
            alert_sources = [f"label:{label}"] + extra_senders
            q_alerts = f"({' OR '.join(alert_sources)}) newer_than:{days}d"
            alert_rows, alert_error = run_gmail_search(gmail_bin, q_alerts)
            for ar in alert_rows:
                raw_alerts.append(
                    {
                        "id": ar["id"],
                        "from": ar["from"],
                        "subject": ar["subject"],
                        "date": ar["date"],
                        "needs_fetch": True,
                    }
                )

    gmail_bin_live = (
        None
        if (fixtures_dir is not None or input_payload is not None or use_imap)
        else shutil.which("gmail")
    )
    reply_already_seen = 0
    reply_noise_skipped = 0
    new_replies: list[dict[str, Any]] = []
    new_ids_to_mark: set[str] = set()

    for item in raw_replies:
        msg_id = str(item.get("id") or "").strip()
        if not msg_id:
            continue
        if msg_id in seen_ids:
            reply_already_seen += 1
            continue
        new_ids_to_mark.add(msg_id)

        sender = str(item.get("from") or "")
        subject = str(item.get("subject") or "")
        if NOISE_SUBJECT_RE.search(subject) or NOISE_FROM_RE.search(sender):
            reply_noise_skipped += 1
            continue

        body_raw = str(item.get("body") or "")
        if item.get("needs_fetch") and gmail_bin_live:
            full_from, full_subj, fetched_body = run_gmail_get(gmail_bin_live, msg_id)
            if full_from:
                sender = full_from
            if full_subj:
                subject = full_subj
            body_raw = fetched_body
            if NOISE_SUBJECT_RE.search(subject) or NOISE_FROM_RE.search(sender):
                reply_noise_skipped += 1
                continue

        is_receipt = bool(RECEIPT_SUBJECT_RE.search(subject))
        max_len = MAX_RECEIPT_BODY_CHARS if is_receipt else MAX_REPLY_BODY_CHARS
        clean_body = truncate_str(clean_html_to_text(body_raw), max_len)
        new_replies.append(
            {
                "id": msg_id,
                "channel": str(item.get("channel") or infer_reply_channel(sender, subject)),
                "date": str(item.get("date") or ""),
                "from": redact_secrets(sender),
                "subject": redact_secrets(subject),
                "in_spam": bool(item.get("in_spam", False)),
                "is_receipt": is_receipt,
                "body": clean_body,
            }
        )

    foreign_re = compile_keyword_pattern(cfg.get("pre_filter_foreign_lang_keywords", []))
    protected_re = (
        compile_keyword_pattern(cfg.get("pre_filter_protected_category_keywords", []))
        if cfg.get("reject_protected_category_only", True)
        else None
    )
    aggregator_re = compile_keyword_pattern(cfg.get("pre_filter_aggregator_keywords", []))
    non_it_re = compile_keyword_pattern(cfg.get("pre_filter_non_it_keywords", []))
    sw_safeguard_re = compile_keyword_pattern(cfg.get("software_title_safeguard_keywords", []))

    footer_title_re = re.compile(
        r"(?i)^(?:do not share this email|manage (?:your )?notifications|"
        r"unsubscribe|view all|edit this alert)"
    )

    alerts_already_seen = 0
    new_alert_emails = 0
    candidate_offers: list[dict[str, str]] = []
    pre_rejected: list[str] = []
    seen_offer_keys: set[str] = set()

    for alert in raw_alerts:
        msg_id = str(alert.get("id") or "").strip()
        if not msg_id:
            continue
        if msg_id in seen_ids:
            alerts_already_seen += 1
            continue
        new_alert_emails += 1
        new_ids_to_mark.add(msg_id)

        sender = str(alert.get("from") or "")
        subject = str(alert.get("subject") or "")
        body_raw = str(alert.get("body") or "")
        if alert.get("needs_fetch") and gmail_bin_live:
            full_from, full_subj, fetched_body = run_gmail_get(gmail_bin_live, msg_id)
            if full_from:
                sender = full_from
            if full_subj:
                subject = full_subj
            body_raw = fetched_body

        for raw_offer in extract_offers_from_alert(msg_id, sender, subject, body_raw):
            title = re.sub(r"\s+", " ", raw_offer.get("title", "")).strip()
            company = re.sub(r"\s+", " ", raw_offer.get("company", "")).strip()
            location = re.sub(r"\s+", " ", raw_offer.get("location", "")).strip()
            location = re.sub(
                r"(?i),?\s*(?:apply with resume|\d+\s+(?:school\s+)?alumni|easy apply).*$",
                "",
                location,
            ).strip(" ,-")
            url = canonicalize_url(raw_offer.get("url", ""))
            snippet = truncate_str(
                redact_secrets(re.sub(r"\s+", " ", raw_offer.get("snippet", "")).strip()), 200
            )
            if not title or footer_title_re.match(title):
                continue

            url_key = url.lower()
            pair_key = f"{normalize_key(company)}|{normalize_key(title)}"
            if (url_key and url_key in dedup_urls) or (company and pair_key in dedup_pairs):
                pre_rejected.append(f"{title} | {company} | {location} | [DUPLICATE_TRACKED]")
                continue
            run_key = url_key or pair_key
            if run_key and run_key in seen_offer_keys:
                continue
            if run_key:
                seen_offer_keys.add(run_key)

            combined = f"{title} {company} {location} {snippet}"
            if protected_re and protected_re.search(combined):
                pre_rejected.append(f"{title} | {company} | {location} | [PROTECTED_CATEGORY]")
                continue
            if foreign_re and foreign_re.search(combined):
                pre_rejected.append(f"{title} | {company} | {location} | [FOREIGN_LANG_HARD_REJECT]")
                continue
            if aggregator_re and aggregator_re.search(combined):
                pre_rejected.append(f"{title} | {company} | {location} | [AGGREGATOR_GENERIC]")
                continue
            if (
                non_it_re
                and non_it_re.search(combined)
                and not (sw_safeguard_re and sw_safeguard_re.search(title))
            ):
                pre_rejected.append(f"{title} | {company} | {location} | [NON_IT_HARD_REJECT]")
                continue

            candidate_offers.append(
                {
                    "email_id": msg_id,
                    "source": raw_offer.get("source", "Email"),
                    "title": redact_secrets(title),
                    "company": redact_secrets(company),
                    "location": redact_secrets(location),
                    "url": url if url else "(lookup)",
                    "snippet": snippet,
                }
            )

    is_monday = now_local.weekday() == 0
    fast_exit = (
        len(new_replies) == 0
        and len(candidate_offers) == 0
        and len(reply_errors) == 0
        and not alert_error
    )

    return {
        "date_str": now_local.strftime("%Y-%m-%d %H:%M"),
        "weekday": now_local.strftime("%A"),
        "days": days,
        "is_monday": is_monday,
        "fast_exit": fast_exit,
        "tracked_rows": tracked_rows,
        "vault_notes_count": len(vault_rows),
        "sheet_warning": sheet_warning,
        "sheet_fallback_used": sheet_fallback_used,
        "sheet_attempts": sheet_attempts,
        "stale_days": stale_days,
        "stale_applied": stale_applied,
        "silent_ats_portals": cfg.get("silent_ats_portals", []),
        "watch_phone_prefixes": cfg.get("watch_phone_prefixes", []),
        "reply_errors": reply_errors,
        "alert_error": alert_error,
        "new_replies": new_replies,
        "candidate_offers": candidate_offers,
        "pre_rejected": pre_rejected,
        "already_seen": reply_already_seen + alerts_already_seen,
        "noise_skipped": reply_noise_skipped,
        "new_alert_emails": new_alert_emails,
        "new_ids_to_mark": sorted(new_ids_to_mark),
    }


def format_digest(data: dict[str, Any]) -> str:
    lines: list[str] = []
    lines.append("=== DAILY_PREFLIGHT_DIGEST ===")
    lines.append(
        f"DATE: {data['date_str']} ({data['weekday']}) | WINDOW: {data['days']}d | "
        f"MONDAY_PORTAL_REMINDER: {str(data['is_monday']).lower()}"
    )
    lines.append(
        f"COUNTS: NEW_REPLIES={len(data['new_replies'])} | "
        f"CANDIDATE_OFFERS={len(data['candidate_offers'])} | "
        f"PRE_REJECTED={len(data['pre_rejected'])} | "
        f"ALREADY_SEEN={data['already_seen']} | "
        f"NOISE_SKIPPED={data['noise_skipped']} | "
        f"NEW_ALERT_EMAILS={data['new_alert_emails']} | "
        f"FAST_EXIT={str(data['fast_exit']).lower()}"
    )
    if data["sheet_warning"]:
        fb = "local_vault" if data["sheet_fallback_used"] else "none"
        lines.append(
            f"WARN_SHEET_FALLBACK: attempts={data['sheet_attempts']} fallback={fb} detail={data['sheet_warning']}"
        )
    if data["alert_error"]:
        lines.append(f"ERROR_ALERTS: {data['alert_error']}")
    for re_err in data["reply_errors"]:
        lines.append(f"ERROR_REPLY_SCAN: {re_err}")

    lines.append("")
    lines.append(
        f"[TRACKED_INDEX] (Rows={len(data['tracked_rows'])}, VaultNotes={data['vault_notes_count']})"
    )
    if not data["tracked_rows"]:
        lines.append("(none)")
    else:
        for tr in data["tracked_rows"]:
            lines.append(
                f"{tr['row']} | {tr['date']} | {tr['company']} | {tr['role']} | {tr['status']} | {tr['url']}"
            )
    if data["stale_applied"]:
        lines.append(f"STALE_APPLIED_GT_{data['stale_days']}D: {' ; '.join(data['stale_applied'])}")
    if (data["is_monday"] or data["stale_applied"]) and data["silent_ats_portals"]:
        lines.append(f"SILENT_ATS_PORTALS: {' ; '.join(data['silent_ats_portals'])}")
    if (data["is_monday"] or data["stale_applied"]) and data["watch_phone_prefixes"]:
        lines.append(f"WATCH_PHONE_PREFIXES: {', '.join(data['watch_phone_prefixes'])}")

    lines.append("")
    lines.append(f"[PHASE1_NEW_REPLIES] ({len(data['new_replies'])})")
    if not data["new_replies"]:
        lines.append("(none)")
    else:
        for nr in data["new_replies"]:
            spam_tag = "YES" if nr["in_spam"] else "NO"
            lines.append(
                f"- ID={nr['id']} | CH={nr['channel']} | SPAM={spam_tag} | "
                f"DATE={nr['date']} | FROM={nr['from']} | SUBJ={nr['subject']}"
            )
            lines.append(f"  BODY: {nr['body']}")

    lines.append("")
    lines.append(f"[PHASE2_CANDIDATE_OFFERS] ({len(data['candidate_offers'])})")
    if not data["candidate_offers"]:
        lines.append("(none)")
    else:
        for idx, co in enumerate(data["candidate_offers"], start=1):
            lines.append(
                f"{idx}. [{co['source']}|{co['email_id']}] {co['title']} | "
                f"{co['company']} | {co['location']} | {co['url']}"
            )
            if co["snippet"]:
                lines.append(f"   INFO: {co['snippet']}")

    lines.append("")
    lines.append(f"[PHASE2_PRE_REJECTED] ({len(data['pre_rejected'])})")
    if not data["pre_rejected"]:
        lines.append("(none)")
    else:
        for pr in data["pre_rejected"]:
            lines.append(f"- {pr}")

    lines.append("")
    lines.append(f"NEW_MESSAGE_IDS_TO_MARK: {','.join(data['new_ids_to_mark'])}")
    return "\n".join(lines)


def main(argv: Sequence[str] | None = None) -> int:
    default_root = Path(__file__).resolve().parents[2]
    parser = argparse.ArgumentParser(
        description="Local pre-collector for job-search-agent-skills (Python 3 stdlib only)."
    )
    parser.add_argument("--workspace-root", default=str(default_root), help="Path to workspace root.")
    parser.add_argument("--days", type=int, default=None, help="Lookback window in days.")
    parser.add_argument(
        "--mark-processed",
        default="",
        help="Comma-separated Gmail message IDs to save in .agents/state/processed-emails.json.",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Do not write or modify .agents/state/processed-emails.json.",
    )
    parser.add_argument(
        "--fixtures-dir",
        default="",
        help="Offline JSON fixtures directory (replies.json, alerts.json, sheets.json).",
    )
    parser.add_argument(
        "--input-json",
        default="",
        help="Path to a JSON payload {replies, alerts, sheets}.",
    )
    parser.add_argument(
        "--from-stdin-json",
        action="store_true",
        help="Read JSON payload {replies, alerts, sheets} from stdin.",
    )
    parser.add_argument(
        "--imap",
        action="store_true",
        help="Fetch emails via read-only IMAP using JOB_SEARCH_IMAP_USER and JOB_SEARCH_IMAP_APP_PASSWORD.",
    )
    parser.add_argument(
        "--now",
        default="",
        help="ISO date YYYY-MM-DD override for deterministic weekday/stale tests.",
    )
    parser.add_argument(
        "--retry-delay-sec",
        type=float,
        default=2.0,
        help="Backoff delay in seconds on 429 Sheets rate limit (default: 2.0).",
    )
    args = parser.parse_args(argv)

    workspace_root = Path(args.workspace_root).resolve()
    state_file = workspace_root / ".agents" / "state" / "processed-emails.json"

    if args.mark_processed.strip():
        added, total = mark_processed_ids(state_file, args.mark_processed, dry_run=args.dry_run)
        print(
            f"MARKED_PROCESSED: added={added} total_tracked={total} "
            f"dry_run={str(args.dry_run).lower()}"
        )
        return 0

    now_override: dt.datetime | None = None
    if args.now.strip():
        now_override = dt.datetime.strptime(args.now.strip(), "%Y-%m-%d")

    input_payload: dict[str, Any] | None = None
    if args.from_stdin_json:
        raw_stdin = sys.stdin.read()
        input_payload = json.loads(raw_stdin) if raw_stdin.strip() else {}
    elif args.input_json.strip():
        input_payload = json.loads(Path(args.input_json).read_text(encoding="utf-8"))

    fixtures_dir = Path(args.fixtures_dir).resolve() if args.fixtures_dir.strip() else None
    digest = collect_digest(
        workspace_root=workspace_root,
        days_override=args.days,
        fixtures_dir=fixtures_dir,
        now_override=now_override,
        retry_delay_sec=args.retry_delay_sec,
        input_payload=input_payload,
        use_imap=args.imap,
    )
    print(format_digest(digest))
    return 0


if __name__ == "__main__":
    sys.exit(main())
