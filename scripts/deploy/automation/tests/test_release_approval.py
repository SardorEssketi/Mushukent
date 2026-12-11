"""Tests for one-command releases through the broker (approval type `release`): schema, gate verbs,
plan/artifact/image binding, staging, the trusted release.sh call, rollback and the read-only dry run.
Linux only, like test_automation.py (it reuses that module's fixtures).
    python3 -m unittest discover -s scripts/deploy/automation/tests -v
"""
from __future__ import annotations

import base64
import hashlib
import json
import os
import sys
import unittest
from datetime import timedelta
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from test_automation import COMMIT, NOW, RELEASE, Base, broker_mod, deploy_gate, schema, stubs  # noqa: E402

# Stands in for the trusted release.sh: records its arguments and environment, writes a record into
# the staged directory and prints the RESULT line chosen by the flag file `release-result`.
RELEASE_STUB = r'''#!/usr/bin/env bash
printf '%s\n' "$*" >> "$STUB_FLAGS/release-args.txt"
env | grep -E '^(RELEASE_FOREGROUND|RELEASE_APPROVAL_ID)=' >> "$STUB_FLAGS/release-env.txt"
verb="$1"; shift
staged=""
while [ $# -gt 0 ]; do case "$1" in --staged) staged="$2"; shift 2;; *) shift;; esac; done
if [ "$verb" = dry-run ]; then echo "FACT alembic=20261202_0038"; echo "RESULT: DRY RUN OK"; exit 0; fi
if [ "$verb" = rollback ]; then echo "RESULT: ROLLED BACK"; exit 0; fi
result="$(cat "$STUB_FLAGS/release-result" 2>/dev/null || echo "RELEASED x")"
[ -n "$staged" ] && printf '{"result": "%s", "secret_check": "JWT_SECRET_KEY=abc"}\n' "$result" > "$staged/RELEASE_RECORD.json"
echo "RESULT: $result"
case "$result" in RELEASED*) exit 0;; *) exit 1;; esac
'''


class ReleaseBase(Base):
    def setUp(self):
        super().setUp()
        self.cfg.release_script = stubs.write_exec(self.tmp / "bin" / "release.sh", RELEASE_STUB)
        self.archive = self.make_archive()
        self.image = b"fake backend image tarball"
        self.plan = self.make_plan()

    def make_plan(self, **over) -> bytes:
        plan = {"format": 1, "release": RELEASE, "commit": COMMIT, "environment": "production",
                "scope": ["backend", "web"], "artifact_sha256": hashlib.sha256(self.archive).hexdigest(),
                "image_sha256": hashlib.sha256(self.image).hexdigest(), "main_dart_js_sha256": "1" * 64,
                "alembic_from": "20261202_0038", "alembic_to": "20261208_0040",
                "migrations": ["20261206_0039", "20261208_0040"], "non_additive": False, "env_required": ["APP_ENV"],
                "bootstrap": True, "base": {}, "created_at": "2026-10-24T09:59:00Z"}
        plan.update(over)
        return schema.canonical_bytes(plan)

    def full_doc(self, plan: bytes | None = None, **over) -> dict:
        plan = plan if plan is not None else self.plan
        p = json.loads(plan)
        doc = {"version": 1, "type": "release", "approval_id": os.urandom(16).hex(), "environment": "production",
               "release": p["release"], "commit": p["commit"], "plan_sha256": hashlib.sha256(plan).hexdigest(),
               "artifact_sha256": p["artifact_sha256"], "image_sha256": p["image_sha256"],
               "non_additive": p["non_additive"], "issued_at": schema.format_time(NOW),
               "expires_at": schema.format_time(NOW + timedelta(minutes=60))}
        doc.update(over)
        return doc

    def approve_and_upload(self, doc: dict | None = None) -> dict:
        doc = doc or self.full_doc()
        self.assertEqual(self.submit(doc), 0)
        self.assertEqual(self.broker(self.plan).cmd_upload_plan(RELEASE), 0)
        self.assertEqual(self.broker(self.archive).cmd_upload(RELEASE), 0)
        self.assertEqual(self.broker(self.image).cmd_upload_image(RELEASE), 0)
        return doc

    def flags_file(self, name: str) -> str:
        p = self.s["flags"] / name
        return p.read_text() if p.exists() else ""


class ReleaseSchemaTests(ReleaseBase):
    def test_release_document_roundtrip(self):
        doc = self.full_doc()
        self.assertEqual(schema.parse_document(schema.canonical_bytes(doc))["type"], "release")

    def test_backend_less_release_has_empty_image(self):
        schema.parse_document(schema.canonical_bytes(self.full_doc(image_sha256="")))

    def test_invalid_release_fields(self):
        for over, msg in (({"plan_sha256": "x"}, "plan_sha256"), ({"image_sha256": "abc"}, "image_sha256"),
                          ({"non_additive": "no"}, "non_additive"), ({"release": "20261024-aaaaaaa-x"}, "match the commit")):
            with self.subTest(over=over), self.assertRaisesRegex(schema.ApprovalError, msg):
                schema.parse_document(schema.canonical_bytes(self.full_doc(**over)))

    def test_constructors(self):
        d = schema.new_full_release_document(approval_id="a" * 32, environment="production", release=RELEASE,
                                             commit=COMMIT, plan_sha256="b" * 64, artifact_sha256="c" * 64,
                                             image_sha256="", non_additive=True, issued_at=NOW, ttl_minutes=60)
        self.assertTrue(d["non_additive"])
        r = schema.new_release_rollback_document(approval_id="a" * 32, environment="production", release=RELEASE,
                                                 issued_at=NOW, ttl_minutes=30)
        self.assertEqual(r["operations"], ["rollback"])

    def test_gate_verbs(self):
        self.assertEqual(deploy_gate.parse("release-dry-run"), ["release-dry-run"])
        self.assertEqual(deploy_gate.parse(f"upload-image {RELEASE}"), ["upload-image", RELEASE])
        self.assertEqual(deploy_gate.parse(f"upload-plan {RELEASE}"), ["upload-plan", RELEASE])
        self.assertEqual(deploy_gate.parse("release " + "a" * 32), ["release", "a" * 32])
        for cmd in ("release", "release x", "release-dry-run x", "upload-image ../x", "release-rollback ABC"):
            with self.subTest(cmd=cmd), self.assertRaises(deploy_gate.Refused):
                deploy_gate.parse(cmd)


class ReleaseFlowTests(ReleaseBase):
    def test_full_release(self):
        doc = self.approve_and_upload()
        b = self.broker()
        self.assertEqual(b.cmd_release(doc["approval_id"]), 0)
        args = self.flags_file("release-args.txt")
        self.assertIn(f"run --plan {self.cfg.state_dir}/artifacts/{RELEASE}.plan.json --plan-id {doc['plan_sha256']}", args)
        self.assertIn(f"--staged {self.s['rel_root']}/{RELEASE}", args)
        self.assertIn(f"--image {self.cfg.state_dir}/artifacts/{RELEASE}.image.tar.gz", args)
        self.assertIn("RELEASE_FOREGROUND=1", self.flags_file("release-env.txt"))
        self.assertIn(f"RELEASE_APPROVAL_ID={doc['approval_id']}", self.flags_file("release-env.txt"))
        rel = self.s["rel_root"] / RELEASE
        self.assertEqual((rel / ".release-plan").read_text().strip(), doc["plan_sha256"])
        self.assertEqual(self.record(doc["approval_id"])["status"], "consumed")
        out = self.output.getvalue()
        self.assertIn("RECORD-BEGIN", out)
        self.assertNotIn("JWT_SECRET_KEY=abc", out)   # the broker's redaction applies to the record too
        with self.assertRaisesRegex(broker_mod.Refused, "consumed"):
            self.broker().cmd_release(doc["approval_id"])

    def test_plan_must_match_the_signed_hash(self):
        doc = self.full_doc()
        self.assertEqual(self.submit(doc), 0)
        other = self.make_plan(env_required=["APP_ENV", "EXTRA"])
        with self.assertRaisesRegex(broker_mod.Refused, "does not match the approved plan"):
            self.broker(other).cmd_upload_plan(RELEASE)

    def test_plan_fields_must_agree_with_the_approval(self):
        plan = self.make_plan(non_additive=True)
        doc = self.full_doc(plan=plan, non_additive=False)   # owner signed "additive" for a non-additive plan
        self.assertEqual(self.submit(doc), 0)
        with self.assertRaisesRegex(broker_mod.Refused, "non_additive differs"):
            self.broker(plan).cmd_upload_plan(RELEASE)

    def test_wrong_image_refused(self):
        doc = self.full_doc()
        self.assertEqual(self.submit(doc), 0)
        with self.assertRaisesRegex(broker_mod.Refused, "does not match"):
            self.broker(b"another image").cmd_upload_image(RELEASE)

    def test_release_needs_every_piece_and_changes_nothing_without(self):
        doc = self.full_doc()
        self.assertEqual(self.submit(doc), 0)
        with self.assertRaisesRegex(broker_mod.Refused, "plan has not been uploaded"):
            self.broker().cmd_release(doc["approval_id"])
        self.assertEqual(self.broker(self.plan).cmd_upload_plan(RELEASE), 0)
        self.assertEqual(self.broker(self.archive).cmd_upload(RELEASE), 0)
        with self.assertRaisesRegex(broker_mod.Refused, "backend image missing"):
            self.broker().cmd_release(doc["approval_id"])
        self.assertFalse((self.s["rel_root"] / RELEASE).exists())
        self.assertEqual(self.flags_file("release-args.txt"), "")

    def test_web_approval_cannot_run_a_release(self):
        web = self.release_doc(sha256=hashlib.sha256(self.archive).hexdigest())
        self.assertEqual(self.submit(web), 0)
        with self.assertRaisesRegex(broker_mod.Refused, "needs release"):
            self.broker().cmd_release(web["approval_id"])

    def test_tampered_source_is_refused_and_removed(self):
        self.archive = self.make_archive(mutate=lambda d: (d / "docker-compose.yml").write_text("services: {evil: 1}\n"))
        self.plan = self.make_plan()
        doc = self.approve_and_upload()
        with self.assertRaisesRegex(broker_mod.Refused, "does not match the source"):
            self.broker().cmd_release(doc["approval_id"])
        self.assertFalse((self.s["rel_root"] / RELEASE).exists())
        self.assertEqual(self.record(doc["approval_id"])["status"], "failed")

    def test_preflight_failure_keeps_the_approval(self):
        self.flag("release-result", "FAILED BEFORE SWITCH: preflight found 1 problem(s); nothing changed")
        doc = self.approve_and_upload()
        self.assertEqual(self.broker().cmd_release(doc["approval_id"]), 1)
        self.assertEqual(self.record(doc["approval_id"])["status"], "active")
        self.flag("release-result", "RELEASED x")
        self.assertEqual(self.broker().cmd_release(doc["approval_id"]), 0)   # re-uses the verified staged dir
        self.assertEqual(self.record(doc["approval_id"])["status"], "consumed")

    def test_failed_release_consumes_the_approval(self):
        self.flag("release-result", "ROLLED BACK: 1 check(s) failed after the switch")
        doc = self.approve_and_upload()
        self.assertEqual(self.broker().cmd_release(doc["approval_id"]), 1)
        self.assertEqual(self.record(doc["approval_id"])["status"], "failed")

    def test_release_rollback_only_for_the_current_release(self):
        doc = {"version": 1, "type": "release-rollback", "approval_id": os.urandom(16).hex(), "environment": "production",
               "release": RELEASE, "operations": ["rollback"], "issued_at": schema.format_time(NOW),
               "expires_at": schema.format_time(NOW + timedelta(minutes=30))}
        self.assertEqual(self.submit(doc), 0)
        with self.assertRaisesRegex(broker_mod.Refused, "not the current release"):
            self.broker().cmd_release_rollback(doc["approval_id"])
        (self.s["rel_root"] / RELEASE).mkdir()
        os.symlink(str(self.s["rel_root"] / RELEASE), str(self.s["rel_root"] / "current"))
        self.assertEqual(self.broker().cmd_release_rollback(doc["approval_id"]), 0)
        self.assertIn(f"rollback --release {RELEASE}", self.flags_file("release-args.txt"))
        self.assertEqual(self.record(doc["approval_id"])["status"], "consumed")

    def test_dry_run_is_read_only_and_validated(self):
        req = json.dumps({"plan_b64": base64.b64encode(self.plan).decode(), "template_b64": base64.b64encode(b"x").decode()})
        self.assertEqual(self.broker(req.encode()).dispatch("release-dry-run", []), 0)
        self.assertIn("dry-run --plan-b64", self.flags_file("release-args.txt"))
        self.assertFalse((Path(self.cfg.state_dir) / "lock").exists())   # no lock: it changes nothing
        for bad in (b"{}", b"not json", json.dumps({"plan_b64": "$(id)", "template_b64": "eA=="}).encode()):
            with self.subTest(bad=bad), self.assertRaises(broker_mod.Refused):
                self.broker(bad).dispatch("release-dry-run", [])


if __name__ == "__main__":
    unittest.main()
