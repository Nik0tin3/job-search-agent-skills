#!/usr/bin/env python3
"""Unit and end-to-end test suite for the local pre-collector (Python stdlib only)."""

from __future__ import annotations

import importlib.util
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
PRE_COLLECT_PY = REPO_ROOT / ".agents" / "scripts" / "pre-collect.py"
PRE_COLLECT_SH = REPO_ROOT / ".agents" / "scripts" / "pre-collect.sh"
RTF_TO_PDF_SH = REPO_ROOT / ".agents" / "scripts" / "rtf-to-pdf.sh"
RUN_DAILY_SH = REPO_ROOT / "automation" / "run-daily-claude.sh"
NOTIFY_ALERT_SH = REPO_ROOT / "automation" / "notify-alert.sh"

SPEC = importlib.util.spec_from_file_location("pre_collect", PRE_COLLECT_PY)
if SPEC is None or SPEC.loader is None:
    raise RuntimeError(f"Failed to load module spec from {PRE_COLLECT_PY}")
pre_collect = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(pre_collect)

# Synthetic JWT built dynamically so static secret scanners do not false-positive
SYNTHETIC_JWT = (
    "eyJ" + "hbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9."
    "eyJzdWIiOiJjYW5kaWRhdGUtaWQtMTIzNDUifQ."
    "c3ludGhldGljLXNpZ25hdHVyZS10b2tlbg"
)


def make_workspace(base: Path, extra_config: str = "") -> Path:
    ws = base / "ws"
    (ws / "Applications").mkdir(parents=True, exist_ok=True)
    (ws / ".agents" / "state").mkdir(parents=True, exist_ok=True)
    cfg_src = (REPO_ROOT / "config.example.md").read_text(encoding="utf-8")
    if extra_config:
        cfg_src += "\n" + extra_config + "\n"
    (ws / "config.md").write_text(cfg_src, encoding="utf-8")
    (ws / "Master-Profile.md").write_text("# Profile\n- Full Name: Jordan Taylor\n", encoding="utf-8")
    return ws


class TestPreCollector(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = Path(tempfile.mkdtemp(prefix="job-search-precollect-test-"))

    def tearDown(self) -> None:
        shutil.rmtree(self.tmp, ignore_errors=True)

    def test_url_canonicalization_and_jwt_redaction(self) -> None:
        li_long = (
            "https://www.linkedin.com/comm/jobs/view/4298765432/"
            "?trackingId=abc123&lipi=urn%3Ali%3Apage&trk=eml-job-alert&midToken=xyz"
        )
        self.assertEqual(
            pre_collect.canonicalize_url(li_long),
            "https://www.linkedin.com/jobs/view/4298765432/",
        )

        indeed_jk = "https://uk.indeed.com/rc/clk?jk=abc123DEF456&fccid=9999&vjs=3&utm_source=email"
        self.assertEqual(
            pre_collect.canonicalize_url(indeed_jk),
            "https://www.indeed.com/viewjob?jk=abc123DEF456",
        )

        indeed_b64 = "https://www.indeed.com/rc/clk?bb=" + ("A" * 180)
        self.assertEqual(pre_collect.canonicalize_url(indeed_b64), "")

        ats_with_jwt = f"https://careers.example.com/portal?state=ok&token={SYNTHETIC_JWT}&utm_medium=email"
        cleaned_ats = pre_collect.canonicalize_url(ats_with_jwt)
        self.assertNotIn(SYNTHETIC_JWT, cleaned_ats)
        self.assertNotIn("utm_medium", cleaned_ats)
        self.assertIn("REDACTED_TOKEN", cleaned_ats)

        html_body = (
            f"<html><style>body{{color:red}}</style><body>"
            f"<p>Open your assessment link: https://ats.example.com/test?jwt={SYNTHETIC_JWT}</p>"
            f"<p>This email was intended for Jordan Taylor. Unsubscribe anytime.</p>"
            f"</body></html>"
        )
        plain = pre_collect.clean_html_to_text(html_body)
        self.assertNotIn("color:red", plain)
        self.assertNotIn(SYNTHETIC_JWT, plain)
        self.assertNotIn("Unsubscribe", plain)
        self.assertIn("[REDACTED_TOKEN]", plain)

    def test_sanitize_gmail_term(self) -> None:
        self.assertEqual(pre_collect.sanitize_gmail_term("Clearline Systems"), "Clearline")
        self.assertEqual(pre_collect.sanitize_gmail_term('Evil") OR from:me'), "Evil")
        self.assertEqual(pre_collect.sanitize_gmail_term("--Negated (Corp)\\x"), "Negated")
        self.assertEqual(pre_collect.sanitize_gmail_term("AB Clearline"), "Clearline")
        self.assertEqual(pre_collect.sanitize_gmail_term("AI"), "")
        self.assertEqual(pre_collect.sanitize_gmail_term('"":()\\'), "")

    def test_replies_noise_spam_and_truncation(self) -> None:
        ws = make_workspace(self.tmp)
        fixtures = self.tmp / "fixtures"
        fixtures.mkdir()
        long_interview_body = (
            "<p>We would like to invite you to an online coding assessment. "
            + ("Details " * 350)
            + "</p>"
        )
        long_receipt_body = (
            "<p>We received your application for Backend Developer. "
            + ("Receipt info " * 80)
            + "</p>"
        )

        replies = [
            {
                "id": "msg_otp_0001",
                "channel": "ATS_COMPANY",
                "from": "no-reply@workday.com",
                "subject": "Your OTP code for candidate sign-in",
                "date": "Mon, 07 Dec 2026 10:00:00 +0000",
                "in_spam": False,
                "body": "Code: 123456",
            },
            {
                "id": "msg_social_0002",
                "channel": "LINKEDIN_INDEED",
                "from": "messages-noreply@linkedin.com",
                "subject": "Someone at Clearline Systems you might know",
                "date": "Mon, 07 Dec 2026 11:00:00 +0000",
                "in_spam": False,
                "body": "Connect today.",
            },
            {
                "id": "msg_promo_0003",
                "channel": "ATS_COMPANY",
                "from": "marketing@shop.example.com",
                "subject": "Weekly store newsletter",
                "date": "Mon, 07 Dec 2026 11:30:00 +0000",
                "in_spam": False,
                "body": "Seasonal sale details.",
            },
            {
                "id": "msg_oa_spam_0004",
                "channel": "OA_SCHEDULE",
                "from": "assessments@hackerrank.com",
                "subject": "Coding Assessment Invitation - Deadline Dec 12",
                "date": "Mon, 07 Dec 2026 12:00:00 +0000",
                "in_spam": True,
                "body": f"{long_interview_body} Auth: {SYNTHETIC_JWT}",
            },
            {
                "id": "msg_receipt_0005",
                "channel": "ATS_COMPANY",
                "from": "careers@clearline.example.com",
                "subject": "Thank you for applying to Clearline Systems",
                "date": "Mon, 07 Dec 2026 13:00:00 +0000",
                "in_spam": False,
                "body": long_receipt_body,
            },
        ]
        (fixtures / "replies.json").write_text(json.dumps(replies), encoding="utf-8")
        (fixtures / "alerts.json").write_text("[]", encoding="utf-8")

        digest = pre_collect.collect_digest(ws, fixtures_dir=fixtures, retry_delay_sec=0)
        self.assertEqual(digest["noise_skipped"], 3)
        self.assertEqual(len(digest["new_replies"]), 2)
        self.assertFalse(digest["fast_exit"])

        by_id = {r["id"]: r for r in digest["new_replies"]}
        self.assertTrue(by_id["msg_oa_spam_0004"]["in_spam"])
        self.assertLessEqual(len(by_id["msg_oa_spam_0004"]["body"]), 1800)
        self.assertNotIn(SYNTHETIC_JWT, by_id["msg_oa_spam_0004"]["body"])

        self.assertFalse(by_id["msg_receipt_0005"]["in_spam"])
        self.assertLessEqual(len(by_id["msg_receipt_0005"]["body"]), 380)

        formatted = pre_collect.format_digest(digest)
        self.assertIn("SPAM=YES", formatted)
        self.assertNotIn(SYNTHETIC_JWT, formatted)

    def test_linkedin_indeed_parsing_dedup_and_software_safeguard(self) -> None:
        ws = make_workspace(self.tmp)
        (ws / "Applications" / "2026-11-25 - Harborline Logistics - Backend Engineer.md").write_text(
            "---\n"
            "date_detected: 2026-11-25\n"
            'company: "Harborline Logistics"\n'
            'role: "Backend Engineer"\n'
            "status: Applied\n"
            'posting_url: "https://www.linkedin.com/jobs/view/1111111111/"\n'
            "---\n",
            encoding="utf-8",
        )

        fixtures = self.tmp / "fixtures"
        fixtures.mkdir()
        (fixtures / "replies.json").write_text("[]", encoding="utf-8")

        li_html = """
        <div>
          <p>Backend Engineer</p>
          <p>Harborline Logistics</p>
          <p>Remote US</p>
          <a href="https://www.linkedin.com/comm/jobs/view/1111111111/?trackingId=dup123">https://www.linkedin.com/comm/jobs/view/1111111111/?trackingId=dup123</a>
        </div>
        <div>
          <p>Warehouse Worker</p>
          <p>Redwood Freight</p>
          <p>Portland, OR</p>
          <a href="https://www.linkedin.com/jobs/view/3333333333/?trk=abc">https://www.linkedin.com/jobs/view/3333333333/?trk=abc</a>
        </div>
        <div>
          <p>Software Engineer - Accounting &amp; Sales Platform</p>
          <p>Cascadia Payments</p>
          <p>Remote US</p>
          <a href="https://www.linkedin.com/comm/jobs/view/4444444444/?lipi=huge-track-param">https://www.linkedin.com/comm/jobs/view/4444444444/?lipi=huge-track-param</a>
        </div>
        """

        indeed_body = (
            "Indeed Job Alert\n"
            "Junior Backend Developer\n"
            "Kestrel Data - Remote US\n"
            "Python, PostgreSQL, and REST APIs\n"
            "https://www.indeed.com/rc/clk?jk=in777888999&utm_source=alert\n"
            "Manage your notifications\n"
            "Unsubscribe\n"
        )

        alerts = [
            {
                "id": "alert_li_0001",
                "from": "jobalerts-noreply@linkedin.com",
                "subject": "3 new jobs match your alert",
                "date": "Mon, 07 Dec 2026 08:00:00 +0000",
                "body": li_html,
            },
            {
                "id": "alert_in_0002",
                "from": "donotreply@jobalert.indeed.com",
                "subject": "1 new job for Backend Developer",
                "date": "Mon, 07 Dec 2026 09:00:00 +0000",
                "body": indeed_body,
            },
        ]
        (fixtures / "alerts.json").write_text(json.dumps(alerts), encoding="utf-8")

        # 2026-12-07 is a Monday (triggers MONDAY_PORTAL_REMINDER and stale >7d check vs 2026-11-25)
        proc = subprocess.run(
            [
                sys.executable,
                str(PRE_COLLECT_PY),
                "--workspace-root",
                str(ws),
                "--fixtures-dir",
                str(fixtures),
                "--now",
                "2026-12-07",
                "--retry-delay-sec",
                "0",
            ],
            capture_output=True,
            text=True,
            encoding="utf-8",
            check=True,
        )
        out = proc.stdout
        self.assertIn("MONDAY_PORTAL_REMINDER: true", out)
        self.assertIn("STALE_APPLIED_GT_7D: Harborline Logistics", out)
        self.assertIn("CANDIDATE_OFFERS=2", out)
        # Software title safeguard keeps engineering roles mentioning business domains
        self.assertIn("Software Engineer - Accounting & Sales Platform", out)
        self.assertIn("https://www.linkedin.com/jobs/view/4444444444/", out)
        self.assertIn("Junior Backend Developer", out)
        self.assertIn("https://www.indeed.com/viewjob?jk=in777888999", out)
        self.assertIn("[DUPLICATE_TRACKED]", out)
        self.assertIn("[NON_IT_HARD_REJECT]", out)
        self.assertIn("NEW_MESSAGE_IDS_TO_MARK: alert_in_0002,alert_li_0001", out)

    def test_custom_config_filter_override(self) -> None:
        alerts = [
            {
                "id": "alert_cfg_0001",
                "from": "jobalerts-noreply@linkedin.com",
                "subject": "3 new jobs",
                "date": "Tue, 08 Dec 2026 09:00:00 +0000",
                "body": (
                    "<p>Backend Engineer (French required)</p><p>Pinecrest Labs</p><p>Remote</p>"
                    "<a href='https://www.linkedin.com/jobs/view/6666666661/'>https://www.linkedin.com/jobs/view/6666666661/</a>"
                    "<p>Junior Developer - Reserved Quota Program</p><p>Summit Bank</p><p>Remote</p>"
                    "<a href='https://www.linkedin.com/jobs/view/6666666662/'>https://www.linkedin.com/jobs/view/6666666662/</a>"
                    "<p>Python Developer</p><p>Staffing Aggregator Co</p><p>Remote</p>"
                    "<a href='https://www.linkedin.com/jobs/view/6666666663/'>https://www.linkedin.com/jobs/view/6666666663/</a>"
                ),
            }
        ]

        # With default empty lists, all three pass to LLM evaluation
        ws_default = make_workspace(self.tmp / "default_case")
        fixtures = self.tmp / "fixtures_cfg"
        fixtures.mkdir()
        (fixtures / "replies.json").write_text("[]", encoding="utf-8")
        (fixtures / "alerts.json").write_text(json.dumps(alerts), encoding="utf-8")
        d_default = pre_collect.collect_digest(ws_default, fixtures_dir=fixtures, retry_delay_sec=0)
        self.assertEqual(len(d_default["candidate_offers"]), 3)

        # With custom config lists populated, all three are pre-rejected by tag
        ws_custom = make_workspace(
            self.tmp / "custom_case",
            extra_config=(
                "- `reject_protected_category_only`: `true`\n"
                "- `pre_filter_foreign_lang_keywords`: `French required`\n"
                "- `pre_filter_protected_category_keywords`: `Reserved Quota Program`\n"
                "- `pre_filter_aggregator_keywords`: `Staffing Aggregator Co`"
            ),
        )
        d_custom = pre_collect.collect_digest(ws_custom, fixtures_dir=fixtures, retry_delay_sec=0)
        self.assertEqual(len(d_custom["candidate_offers"]), 0)
        joined = "\n".join(d_custom["pre_rejected"])
        self.assertIn("[FOREIGN_LANG_HARD_REJECT]", joined)
        self.assertIn("[PROTECTED_CATEGORY]", joined)
        self.assertIn("[AGGREGATOR_GENERIC]", joined)

    def test_cache_dry_run_mark_processed_cap_and_fast_exit(self) -> None:
        ws = make_workspace(self.tmp)
        state_file = ws / ".agents" / "state" / "processed-emails.json"
        fixtures = self.tmp / "fixtures"
        fixtures.mkdir()
        (fixtures / "replies.json").write_text("[]", encoding="utf-8")
        (fixtures / "alerts.json").write_text(
            json.dumps(
                [
                    {
                        "id": "alert_seen_0001",
                        "from": "jobalerts-noreply@linkedin.com",
                        "subject": "Backend Engineer",
                        "date": "Tue, 08 Dec 2026 10:00:00 +0000",
                        "body": (
                            "<p>Backend Engineer</p><p>Clearline Systems</p><p>Remote</p>"
                            "<a href='https://www.linkedin.com/jobs/view/7777777777/'>https://www.linkedin.com/jobs/view/7777777777/</a>"
                        ),
                    }
                ]
            ),
            encoding="utf-8",
        )

        # --dry-run must not create state file
        proc_dry = subprocess.run(
            [
                sys.executable,
                str(PRE_COLLECT_PY),
                "--workspace-root",
                str(ws),
                "--mark-processed",
                "alert_seen_0001",
                "--dry-run",
            ],
            capture_output=True,
            text=True,
            encoding="utf-8",
            check=True,
        )
        self.assertIn("dry_run=true", proc_dry.stdout)
        self.assertFalse(state_file.exists())

        # Real --mark-processed writes cache
        proc_mark = subprocess.run(
            [
                sys.executable,
                str(PRE_COLLECT_PY),
                "--workspace-root",
                str(ws),
                "--mark-processed",
                "alert_seen_0001",
            ],
            capture_output=True,
            text=True,
            encoding="utf-8",
            check=True,
        )
        self.assertIn("added=1 total_tracked=1 dry_run=false", proc_mark.stdout)
        self.assertTrue(state_file.is_file())

        # Re-run skips alert_seen_0001 and sets FAST_EXIT=true
        digest = pre_collect.collect_digest(ws, fixtures_dir=fixtures, retry_delay_sec=0)
        self.assertEqual(digest["already_seen"], 1)
        self.assertEqual(len(digest["candidate_offers"]), 0)
        self.assertTrue(digest["fast_exit"])
        self.assertIn("FAST_EXIT=true", pre_collect.format_digest(digest))

        # Verify 500-ID cap
        many_ids = ",".join(f"id_{i:06d}" for i in range(525))
        added, total = pre_collect.mark_processed_ids(state_file, many_ids, dry_run=False)
        self.assertEqual(added, 525)
        self.assertEqual(total, 500)

    def test_sheets_429_retry_and_local_vault_fallback(self) -> None:
        ws = make_workspace(
            self.tmp,
            extra_config="- `sheets_enabled`: `true`\n- `spreadsheet_id`: `sheet-test-123456`",
        )
        (ws / "Applications" / "2026-12-01 - Kestrel Data - Systems Developer.md").write_text(
            "---\n"
            "date_detected: 2026-12-01\n"
            'company: "Kestrel Data"\n'
            'role: "Systems Developer"\n'
            "status: To review\n"
            'posting_url: "https://www.linkedin.com/jobs/view/8888888888/"\n'
            "---\n",
            encoding="utf-8",
        )
        fixtures = self.tmp / "fixtures"
        fixtures.mkdir()
        (fixtures / "replies.json").write_text("[]", encoding="utf-8")
        (fixtures / "alerts.json").write_text(
            json.dumps(
                [
                    {
                        "id": "alert_fb_0001",
                        "from": "jobalerts-noreply@linkedin.com",
                        "subject": "Systems Developer",
                        "date": "Tue, 08 Dec 2026 10:00:00 +0000",
                        "body": (
                            "<p>Systems Developer</p><p>Kestrel Data</p><p>Remote</p>"
                            "<a href='https://www.linkedin.com/jobs/view/8888888888/'>https://www.linkedin.com/jobs/view/8888888888/</a>"
                        ),
                    }
                ]
            ),
            encoding="utf-8",
        )

        # Case A: 429 on attempt 1, 200 on attempt 2 recovers cleanly
        (fixtures / "sheets.json").write_text(
            json.dumps(
                {
                    "attempt_statuses": [429, 200],
                    "error": "429 Quota exceeded",
                    "rows": [
                        {
                            "date": "2026-12-01",
                            "company": "Clearline Systems",
                            "role": "Backend Engineer",
                            "status": "Applied",
                            "url": "https://www.linkedin.com/jobs/view/9999999999/",
                        }
                    ],
                }
            ),
            encoding="utf-8",
        )
        d_recover = pre_collect.collect_digest(ws, fixtures_dir=fixtures, retry_delay_sec=0)
        self.assertEqual(d_recover["sheet_attempts"], 2)
        self.assertEqual(d_recover["sheet_warning"], "")
        self.assertFalse(d_recover["sheet_fallback_used"])
        self.assertEqual(d_recover["tracked_rows"][0]["company"], "Clearline Systems")

        # Case B: persistent 429 falls back to local Applications/*.md
        (fixtures / "sheets.json").write_text(
            json.dumps({"attempt_statuses": [429, 429], "error": "429 Quota exceeded"}),
            encoding="utf-8",
        )
        d_fb = pre_collect.collect_digest(ws, fixtures_dir=fixtures, retry_delay_sec=0)
        self.assertEqual(d_fb["sheet_attempts"], 2)
        self.assertTrue(d_fb["sheet_fallback_used"])
        self.assertEqual(len(d_fb["tracked_rows"]), 1)
        self.assertEqual(d_fb["tracked_rows"][0]["company"], "Kestrel Data")
        self.assertEqual(len(d_fb["candidate_offers"]), 0)
        self.assertTrue(any("[DUPLICATE_TRACKED]" in p for p in d_fb["pre_rejected"]))
        formatted = pre_collect.format_digest(d_fb)
        self.assertIn("WARN_SHEET_FALLBACK: attempts=2 fallback=local_vault", formatted)

    def test_input_json_and_stdin_mcp_bridge(self) -> None:
        ws = make_workspace(self.tmp)
        payload = {
            "replies": [
                {
                    "id": "mcp_oa_0001",
                    "from": "invites@codesignal.com",
                    "subject": "General Coding Assessment - Due in 5 days",
                    "date": "Mon, 07 Dec 2026 10:00:00 +0000",
                    "in_spam": True,
                    "body": f"<p>Complete test via https://app.codesignal.com/t?jwt={SYNTHETIC_JWT}</p>",
                },
                {
                    "id": "mcp_li_0002",
                    "from": "messages-noreply@linkedin.com",
                    "subject": "New message from Recruiter about Backend Engineer",
                    "date": "Mon, 07 Dec 2026 11:00:00 +0000",
                    "in_spam": False,
                    "body": "<p>Are you available for a 15-minute intro call this week?</p>",
                },
            ],
            "alerts": [
                {
                    "id": "mcp_alert_0003",
                    "from": "jobalerts-noreply@linkedin.com",
                    "subject": "1 new job",
                    "date": "Mon, 07 Dec 2026 12:00:00 +0000",
                    "body": (
                        "<p>Junior Go Developer</p><p>Pinecrest Labs</p><p>Remote US</p>"
                        "<a href='https://www.linkedin.com/comm/jobs/view/1234509876/?trk=abc'>"
                        "https://www.linkedin.com/comm/jobs/view/1234509876/?trk=abc</a>"
                    ),
                }
            ],
        }

        proc_stdin = subprocess.run(
            [
                sys.executable,
                str(PRE_COLLECT_PY),
                "--workspace-root",
                str(ws),
                "--from-stdin-json",
                "--now",
                "2026-12-07",
                "--retry-delay-sec",
                "0",
            ],
            input=json.dumps(payload),
            capture_output=True,
            text=True,
            encoding="utf-8",
            check=True,
        )
        out = proc_stdin.stdout
        self.assertIn("NEW_REPLIES=2", out)
        self.assertIn("CANDIDATE_OFFERS=1", out)
        self.assertIn("CH=OA_SCHEDULE | SPAM=YES", out)
        self.assertIn("CH=LINKEDIN_INDEED | SPAM=NO", out)
        self.assertIn("https://www.linkedin.com/jobs/view/1234509876/", out)
        self.assertNotIn(SYNTHETIC_JWT, out)
        self.assertIn("[REDACTED_TOKEN]", out)

        json_file = self.tmp / "mcp_payload.json"
        json_file.write_text(json.dumps(payload), encoding="utf-8")
        proc_file = subprocess.run(
            [
                sys.executable,
                str(PRE_COLLECT_PY),
                "--workspace-root",
                str(ws),
                "--input-json",
                str(json_file),
                "--now",
                "2026-12-07",
                "--retry-delay-sec",
                "0",
            ],
            capture_output=True,
            text=True,
            encoding="utf-8",
            check=True,
        )
        self.assertEqual(proc_stdin.stdout, proc_file.stdout)

    def test_readonly_imap_rfc6154_discovery_and_env_overrides(self) -> None:
        ws = make_workspace(self.tmp)
        secret_pass = "synthetic-app-pass-never-logged"

        raw_spam_oa = (
            "From: assessments@codesignal.com\r\n"
            "Subject: Coding Assessment Invitation\r\n"
            "Date: Mon, 07 Dec 2026 09:00:00 +0000\r\n"
            "Message-ID: <oa-spam-1@codesignal.com>\r\n"
            "Content-Type: text/plain; charset=utf-8\r\n"
            "\r\n"
            f"Complete your test within 5 days. Link: https://codesignal.com/s?token={SYNTHETIC_JWT}\r\n"
        ).encode()

        raw_alert_li = (
            b"From: jobalerts-noreply@linkedin.com\r\n"
            b"Subject: New Backend Engineer Job\r\n"
            b"Date: Mon, 07 Dec 2026 08:00:00 +0000\r\n"
            b"Message-ID: <li-alert-1@linkedin.com>\r\n"
            b"Content-Type: text/html; charset=utf-8\r\n"
            b"\r\n"
            b"<html><body><p>Junior Backend Developer</p><p>Pinecrest Labs</p><p>Remote</p>"
            b"<a href='https://www.linkedin.com/comm/jobs/view/3141592653/?trackingId=xyz'>"
            b"https://www.linkedin.com/comm/jobs/view/3141592653/?trackingId=xyz</a></body></html>\r\n"
        )

        select_calls: list[tuple[str, bool]] = []
        logged_out = {"called": False}

        class FakeLocalizedIMAP:
            def __init__(self, host: str, port: int, ssl_context: object) -> None:
                self.host = host
                self.port = port
                self.ssl_context = ssl_context
                self.box = ""
                self.mailboxes = {
                    "JobAlerts": [(b"1", raw_alert_li)],
                    "[Mail]/Courrier indesirable": [(b"1", raw_spam_oa)],
                    "[Mail]/Tous les messages": [(b"1", raw_spam_oa)],
                    "CustomSpam": [(b"1", raw_spam_oa)],
                    "CustomArchive": [(b"1", raw_spam_oa)],
                }

            def login(self, user: str, password: str) -> tuple[str, list[bytes]]:
                if user != "jordan.taylor@example.com" or password != secret_pass:
                    raise AssertionError("Unexpected IMAP credentials")
                return ("OK", [b"Logged in"])

            def list(self) -> tuple[str, list[bytes]]:
                return (
                    "OK",
                    [
                        b'(\\HasNoChildren) "/" "INBOX"',
                        b'(\\HasNoChildren \\Junk) "/" "[Mail]/Courrier indesirable"',
                        b'(\\HasNoChildren \\All) "/" "[Mail]/Tous les messages"',
                    ],
                )

            def select(self, mailbox: str, readonly: bool = False) -> tuple[str, list[bytes]]:
                unquoted = mailbox.strip('"')
                select_calls.append((unquoted, readonly))
                self.box = unquoted
                if unquoted in self.mailboxes:
                    return ("OK", [b"1"])
                return ("NO", [b"Not found"])

            def search(self, charset: object, *criteria: str) -> tuple[str, list[bytes]]:
                seqs = [m[0] for m in self.mailboxes.get(self.box, [])]
                return ("OK", [b" ".join(seqs)])

            def fetch(self, seq: bytes, parts: str) -> tuple[str, list[tuple[bytes, bytes]]]:
                for m_seq, payload in self.mailboxes.get(self.box, []):
                    if m_seq == seq:
                        return ("OK", [(b"1 (RFC822)", payload)])
                return ("NO", [])

            def logout(self) -> tuple[str, list[bytes]]:
                logged_out["called"] = True
                return ("BYE", [b"Logged out"])

        env_keys = (
            "JOB_SEARCH_IMAP_USER",
            "JOB_SEARCH_IMAP_APP_PASSWORD",
            "JOB_SEARCH_IMAP_SPAM_MAILBOX",
            "JOB_SEARCH_IMAP_ALL_MAILBOX",
        )
        saved_env = {k: os.environ.get(k) for k in env_keys}
        try:
            for k in env_keys:
                os.environ.pop(k, None)

            # Missing credentials fail cleanly
            d_missing = pre_collect.collect_digest(
                ws, use_imap=True, imap_factory=FakeLocalizedIMAP, retry_delay_sec=0
            )
            self.assertTrue(any("IMAP credentials missing" in e for e in d_missing["reply_errors"]))

            # Localized RFC 6154 SPECIAL-USE mailbox discovery
            os.environ["JOB_SEARCH_IMAP_USER"] = "jordan.taylor@example.com"
            os.environ["JOB_SEARCH_IMAP_APP_PASSWORD"] = secret_pass
            digest = pre_collect.collect_digest(
                ws, use_imap=True, imap_factory=FakeLocalizedIMAP, retry_delay_sec=0
            )
            selected_names = [name for name, _ in select_calls]
            self.assertIn("[Mail]/Courrier indesirable", selected_names)
            self.assertIn("[Mail]/Tous les messages", selected_names)
            self.assertTrue(all(ro is True for _, ro in select_calls))
            self.assertTrue(logged_out["called"])
            self.assertEqual(len(digest["new_replies"]), 1)
            self.assertTrue(digest["new_replies"][0]["in_spam"])
            self.assertEqual(digest["new_replies"][0]["channel"], "OA_SCHEDULE")
            self.assertEqual(len(digest["candidate_offers"]), 1)
            self.assertEqual(
                digest["candidate_offers"][0]["url"],
                "https://www.linkedin.com/jobs/view/3141592653/",
            )
            formatted = pre_collect.format_digest(digest)
            self.assertIn("SPAM=YES", formatted)
            self.assertNotIn(SYNTHETIC_JWT, formatted)
            self.assertNotIn(secret_pass, formatted)

            # Explicit mailbox env overrides take precedence over RFC 6154 discovery
            select_calls.clear()
            os.environ["JOB_SEARCH_IMAP_SPAM_MAILBOX"] = "CustomSpam"
            os.environ["JOB_SEARCH_IMAP_ALL_MAILBOX"] = "CustomArchive"
            digest_override = pre_collect.collect_digest(
                ws, use_imap=True, imap_factory=FakeLocalizedIMAP, retry_delay_sec=0
            )
            override_names = [name for name, _ in select_calls]
            self.assertIn("CustomSpam", override_names)
            self.assertIn("CustomArchive", override_names)
            self.assertNotIn("[Mail]/Courrier indesirable", override_names)
            self.assertTrue(all(ro is True for _, ro in select_calls))
            self.assertTrue(digest_override["new_replies"][0]["in_spam"])
        finally:
            for k, old_val in saved_env.items():
                if old_val is None:
                    os.environ.pop(k, None)
                else:
                    os.environ[k] = old_val

    def test_shell_wrappers_and_run_daily_exit_code(self) -> None:
        if os.name == "nt":
            self.assertTrue(PRE_COLLECT_SH.is_file())
            self.assertTrue(RTF_TO_PDF_SH.is_file())
            self.assertTrue(RUN_DAILY_SH.is_file())
            return

        # rtf-to-pdf.sh rejects bad extensions and quote injection
        bad_in = self.tmp / "bad.txt"
        bad_in.write_text("not rtf", encoding="utf-8")
        p1 = subprocess.run(
            ["sh", str(RTF_TO_PDF_SH), "--input", str(bad_in), "--output", str(self.tmp / "out.pdf")],
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertNotEqual(p1.returncode, 0)
        self.assertIn(".rtf", p1.stderr)

        good_rtf = self.tmp / "transcript.rtf"
        good_rtf.write_text(r"{\rtf1\ansi Test}", encoding="utf-8")
        p2 = subprocess.run(
            ["sh", str(RTF_TO_PDF_SH), "--input", str(good_rtf), "--output", str(self.tmp / 'evil"flag.pdf')],
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertNotEqual(p2.returncode, 0)
        self.assertIn("SECURITY CHECK FAILED", p2.stderr)

        # run-daily-claude.sh --dry-run enforces least privilege with no Bash(*) wildcard
        ws = make_workspace(self.tmp)
        (ws / "automation").mkdir()
        shutil.copy2(RUN_DAILY_SH, ws / "automation" / "run-daily-claude.sh")
        shutil.copy2(REPO_ROOT / "automation" / "daily-prompt.md", ws / "automation" / "daily-prompt.md")
        p3 = subprocess.run(
            ["sh", str(ws / "automation" / "run-daily-claude.sh"), "--dry-run"],
            capture_output=True,
            text=True,
            check=True,
        )
        self.assertIn("DRY_RUN=true", p3.stdout)
        self.assertNotIn("Bash(*)", p3.stdout)
        self.assertIn("pre-collect.sh", p3.stdout)

        # run-daily-claude.sh preserves non-zero Claude exit code, logs it, and still triggers notify-alert.sh
        fake_claude = self.tmp / "fake-claude.sh"
        fake_claude.write_text(
            "#!/usr/bin/env sh\n"
            "echo 'POSITIVE - READ IMMEDIATELY: Coding invite (FOUND IN SPAM)'\n"
            "exit 7\n",
            encoding="utf-8",
        )
        fake_claude.chmod(0o755)

        notify_marker = self.tmp / "notify-called.txt"
        fake_notify = ws / "automation" / "notify-alert.sh"
        fake_notify.write_text(
            f"#!/usr/bin/env sh\nprintf '%s\\n' \"$*\" > \"{notify_marker}\"\n",
            encoding="utf-8",
        )
        fake_notify.chmod(0o755)

        env_run = dict(
            os.environ,
            CLAUDE_BIN=str(fake_claude),
            NOTIFY_BACKEND="desktop",
            TMPDIR=str(self.tmp),
        )
        p4 = subprocess.run(
            ["sh", str(ws / "automation" / "run-daily-claude.sh")],
            env=env_run,
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(p4.returncode, 7)
        log_text = (ws / ".agents" / "state" / "daily-run.log").read_text(encoding="utf-8")
        self.assertIn("exit_code=7", log_text)
        self.assertTrue(notify_marker.is_file())
        self.assertIn("FOUND IN SPAM".lower(), notify_marker.read_text(encoding="utf-8").lower())

    def test_notify_alert_security_ssrf_ipv6_and_telegram_token(self) -> None:
        if os.name == "nt":
            self.assertTrue(NOTIFY_ALERT_SH.is_file())
            return

        # Disabled when NOTIFY_BACKEND is unset
        env_clean = {k: v for k, v in os.environ.items() if k != "NOTIFY_BACKEND"}
        p_off = subprocess.run(
            ["sh", str(NOTIFY_ALERT_SH), "--title", "T", "--message", "M"],
            env=env_clean,
            capture_output=True,
            text=True,
            check=True,
        )
        self.assertEqual(p_off.stdout.strip(), "")

        # Desktop dry-run redacts JWT and strips ASCII control characters
        p_desk = subprocess.run(
            [
                "sh",
                str(NOTIFY_ALERT_SH),
                "--backend",
                "desktop",
                "--title",
                "Alert\x07Title",
                "--message",
                f"Interview\x1b[31m link\ntoken={SYNTHETIC_JWT}",
                "--dry-run",
            ],
            capture_output=True,
            text=True,
            check=True,
        )
        self.assertIn("NOTIFY_DRY_RUN backend=desktop", p_desk.stdout)
        self.assertNotIn(SYNTHETIC_JWT, p_desk.stdout)
        self.assertNotIn("\x07", p_desk.stdout)
        self.assertNotIn("\x1b", p_desk.stdout)
        self.assertIn("[REDACTED_TOKEN]", p_desk.stdout)

        # Public HTTPS domain starting with 'fc' is not false-blocked as IPv6 ULA
        env_fc_ok = dict(os.environ, NTFY_URL="https://fcloud.example.com/alerts")
        p_fc_ok = subprocess.run(
            ["sh", str(NOTIFY_ALERT_SH), "--backend", "ntfy", "--message", "Ready", "--dry-run"],
            env=env_fc_ok,
            capture_output=True,
            text=True,
            check=True,
        )
        self.assertIn("NOTIFY_DRY_RUN backend=ntfy", p_fc_ok.stdout)

        # ntfy blocks HTTP, @ userinfo SSRF bypasses, loopback, RFC1918, and IPv6 private/loopback hosts
        for bad_url in (
            "http://ntfy.sh/test",
            "https://example.com@127.0.0.1/test",
            "https://user:pass@ntfy.sh/test",
            "https://127.0.0.1/test",
            "https://localhost/test",
            "https://192.168.1.5/test",
            "https://[::1]/test",
            "https://[::1]:8443/test",
            "https://[fc00::1]/test",
            "https://[fd12::1]/test",
            "https://[fe80::1]/test",
            "https://[::ffff:127.0.0.1]/test",
        ):
            env_bad = dict(os.environ, NTFY_URL=bad_url)
            p_bad = subprocess.run(
                ["sh", str(NOTIFY_ALERT_SH), "--backend", "ntfy", "--message", "Hi", "--dry-run"],
                env=env_bad,
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertNotEqual(p_bad.returncode, 0, msg=f"URL should have been blocked: {bad_url}")
            self.assertIn("SECURITY CHECK FAILED", p_bad.stderr)

        # discord blocks non-Discord domains
        env_disc_bad = dict(os.environ, DISCORD_WEBHOOK_URL="https://evil.example.com/hook")
        p_disc = subprocess.run(
            ["sh", str(NOTIFY_ALERT_SH), "--backend", "discord", "--message", "Hi", "--dry-run"],
            env=env_disc_bad,
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertNotEqual(p_disc.returncode, 0)
        self.assertIn("SECURITY CHECK FAILED", p_disc.stderr)

        # telegram rejects malformed bot tokens
        for bad_tok in (
            "not-a-valid-token",
            '12345:abc"quote',
            "12345:abc\ndef",
            "abc:123456789",
        ):
            env_tg_bad = dict(os.environ, TELEGRAM_BOT_TOKEN=bad_tok, TELEGRAM_CHAT_ID="99999")
            p_tg_bad = subprocess.run(
                ["sh", str(NOTIFY_ALERT_SH), "--backend", "telegram", "--message", "Hi", "--dry-run"],
                env=env_tg_bad,
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertNotEqual(p_tg_bad.returncode, 0, msg=f"Token should have been rejected: {bad_tok!r}")
            self.assertIn("SECURITY CHECK FAILED", p_tg_bad.stderr)

        # telegram dry-run accepts valid token and never echoes it
        fake_tg_tok = "123456:synthetic-telegram-token-hidden"
        env_tg = dict(os.environ, TELEGRAM_BOT_TOKEN=fake_tg_tok, TELEGRAM_CHAT_ID="99999")
        p_tg = subprocess.run(
            ["sh", str(NOTIFY_ALERT_SH), "--backend", "telegram", "--message", "Positive reply", "--dry-run"],
            env=env_tg,
            capture_output=True,
            text=True,
            check=True,
        )
        self.assertIn("NOTIFY_DRY_RUN backend=telegram", p_tg.stdout)
        self.assertNotIn(fake_tg_tok, p_tg.stdout)


if __name__ == "__main__":
    unittest.main()
