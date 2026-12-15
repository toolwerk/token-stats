"""Tests für Codex- und Antigravity-Unterstützung der Linux-Fassungen (ohne Netz oder Keyring).

Lauf aus dem Repo: python3 -I -m unittest discover -s linux/tests -v
"""
import base64
import importlib.util
import json
import os
import shutil
import tempfile
import time
import unittest
from datetime import datetime, timezone
from unittest import mock

LINUX = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CODE_DIR = os.path.join(LINUX, "plasma", "org.tokenstats.claude", "contents", "code")
PROVIDERS_PATH = os.path.join(CODE_DIR, "providers.py")
BACKEND_PATH = os.path.join(CODE_DIR, "backend.py")


def _load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def _make_jwt(payload):
    header = base64.urlsafe_b64encode(b'{"alg":"none"}').decode().rstrip("=")
    body = base64.urlsafe_b64encode(json.dumps(payload).encode()).decode().rstrip("=")
    return f"{header}.{body}.sig"


def _no_request(*args, **kwargs):
    raise AssertionError(f"Unerwartete Netzabfrage im Test: {args!r}")


providers = _load("tokenstats_providers_test", PROVIDERS_PATH)
backend = _load("tokenstats_backend_providers_test", BACKEND_PATH)


class CodexDiscoveryTest(unittest.TestCase):
    def setUp(self):
        self.home = tempfile.mkdtemp(prefix="tokenstats-codex-")
        self.addCleanup(shutil.rmtree, self.home, True)

    def _write_auth(self, folder, email="anna@example.test", account_id="acc-1", exp=None):
        os.makedirs(folder, exist_ok=True)
        tokens = {
            "account_id": account_id,
            "access_token": _make_jwt({"exp": exp or (time.time() + 3600)}),
            "id_token": _make_jwt({"email": email, "https://api.openai.com/auth": {"chatgpt_plan_type": "plus"}}),
        }
        with open(os.path.join(folder, "auth.json"), "w") as f:
            json.dump({"tokens": tokens}, f)

    def test_order_and_deduplication(self):
        self._write_auth(os.path.join(self.home, ".codex"), email="default@example.test", account_id="acc-1")
        self._write_auth(os.path.join(self.home, ".codex-arbeit"), email="arbeit@example.test", account_id="acc-2")
        # Doppelte Anmeldung (gleiche account_id) zählt nur einmal
        self._write_auth(os.path.join(self.home, ".codex-duplikat"), email="dup@example.test", account_id="acc-1")
        missing = os.path.join(self.home, "nicht-da")

        with mock.patch.dict(os.environ, {"CODEX_HOME": "", "TOKENSTATS_CODEX_DIRS": missing}, clear=False):
            found = providers.discover_codex_accounts(self.home)

        self.assertEqual([a["label"] for a in found], ["default", "arbeit", "nicht-da"])
        self.assertEqual([a["state"] for a in found], [providers.OK, providers.OK, providers.MISSING_FOLDER])
        self.assertEqual(found[0]["id"], "codex")
        self.assertTrue(found[1]["id"].startswith("codex@"))

    def test_empty_without_auth_json(self):
        os.makedirs(os.path.join(self.home, ".codex"), exist_ok=True)
        with mock.patch.dict(os.environ, {"CODEX_HOME": "", "TOKENSTATS_CODEX_DIRS": ""}, clear=False):
            self.assertEqual(providers.discover_codex_accounts(self.home), [])


class CodexParseAndLogTest(unittest.TestCase):
    def test_parse_codex_usage(self):
        raw = {
            "plan_type": "plus",
            "rate_limit": {
                "primary_window": {"used_percent": 22.5, "reset_at": 1765458000, "limit_window_seconds": 18000},
                "secondary_window": {"used_percent": 48.0, "reset_at": 1765980000, "limit_window_seconds": 604800},
            },
            "code_review_rate_limit": {
                "primary_window": {"used_percent": 10.0, "reset_at": 1765980000, "limit_window_seconds": 604800},
            },
            "credits": {"has_credits": True, "unlimited": False, "balance": "12.5"},
        }
        info = providers.parse_codex_usage(raw)
        self.assertEqual(info["plan"], "Plus")
        self.assertEqual([(l["title"], l["sub"], l["pct"]) for l in info["limits"]], [
            ("Session", "5 h", 22.5),
            ("Woche", "7 d", 48.0),
            ("Code-Review", "7 d", 10.0),
        ])
        self.assertEqual(info["extra"], "Credits 12,50")

    def test_expired_codex_token_makes_no_request(self):
        home = tempfile.mkdtemp(prefix="tokenstats-codex-exp-")
        self.addCleanup(shutil.rmtree, home, True)
        codex_dir = os.path.join(home, ".codex")
        os.makedirs(codex_dir)
        with open(os.path.join(codex_dir, "auth.json"), "w") as f:
            json.dump({"tokens": {"access_token": _make_jwt({"exp": time.time() - 60})}}, f)

        account = {"id": "codex", "kind": "codex", "folder": None, "dir": codex_dir, "label": "Standard", "state": providers.OK}
        cache = {"accounts": {}}
        info, err = providers.codex_limits_with_cache(
            account, home, lambda: cache, lambda a, e: cache["accounts"].__setitem__(a["id"], e), fetch_fn=_no_request
        )
        self.assertIsNone(info)
        self.assertIn("Anmeldung abgelaufen", err)
        self.assertEqual(cache["accounts"], {})

    def test_codex_log_parser_deltas_and_reset(self):
        tmp = tempfile.mkdtemp(prefix="tokenstats-codex-log-")
        self.addCleanup(shutil.rmtree, tmp, True)
        path = os.path.join(tmp, "rollout-1.jsonl")
        ts = datetime.now(timezone.utc).isoformat().replace("+00:00", "Z")
        lines = [
            {"type": "turn_context", "timestamp": ts, "payload": {"model": "gpt-5.4"}},
            {"type": "event_msg", "timestamp": ts, "payload": {
                "type": "token_count",
                "info": {"total_token_usage": {"input_tokens": 1000, "cached_input_tokens": 600, "output_tokens": 200}},
            }},
            # Wiederholter Stand -> Delta 0, wird übersprungen
            {"type": "event_msg", "timestamp": ts, "payload": {
                "type": "token_count",
                "info": {"total_token_usage": {"input_tokens": 1000, "cached_input_tokens": 600, "output_tokens": 200}},
            }},
            # Zweiter Turn -> Delta: 500 in (davon 200 cached -> 300 netto), 100 out
            {"type": "event_msg", "timestamp": ts, "payload": {
                "type": "token_count",
                "info": {"total_token_usage": {"input_tokens": 1500, "cached_input_tokens": 800, "output_tokens": 300}},
            }},
            # Zähler zurückgesetzt -> last_token_usage zählt
            {"type": "event_msg", "timestamp": ts, "payload": {
                "type": "token_count",
                "info": {
                    "total_token_usage": {"input_tokens": 200, "cached_input_tokens": 50, "output_tokens": 40},
                    "last_token_usage": {"input_tokens": 200, "cached_input_tokens": 50, "output_tokens": 40},
                },
            }},
        ]
        with open(path, "w") as f:
            for item in lines:
                f.write(json.dumps(item) + "\n")

        events = providers.scan_codex_log(path)
        self.assertEqual(len(events), 3)
        self.assertEqual(events[0][1:], ("gpt-5.4", 400, 200, 600, 0, 0))
        self.assertEqual(events[1][1:], ("gpt-5.4", 300, 100, 200, 0, 0))
        self.assertEqual(events[2][1:], ("gpt-5.4", 150, 40, 50, 0, 0))


class AntigravityTest(unittest.TestCase):
    def test_parse_credentials_raw_and_base64(self):
        payload = {
            "id_token_email": "dev@example.test",
            "token": {"access_token": "tok-123", "expiry": "2026-12-10T22:46:35.059997866+01:00"},
        }
        raw = json.dumps(payload).encode()
        creds = providers.parse_antigravity_credentials(raw)
        self.assertEqual(creds["access_token"], "tok-123")
        self.assertEqual(creds["email"], "dev@example.test")
        self.assertIsNotNone(creds["expires_at"])

        b64 = ("go-keyring-base64:" + base64.b64encode(raw).decode()).encode()
        creds2 = providers.parse_antigravity_credentials(b64)
        self.assertEqual(creds2["access_token"], "tok-123")

    def test_parse_summary_and_plan(self):
        summary = {
            "groups": [
                {"displayName": "Gemini Models", "buckets": [
                    {"bucketId": "g-5h", "window": "5h", "remainingFraction": 0.75, "resetTime": "2026-12-11T17:00:00.123456789Z"},
                ]},
                {"displayName": "Claude and GPT Models", "buckets": [
                    {"bucketId": "cg-w", "window": "weekly", "resetTime": "2026-12-18T00:00:00Z"},
                ]},
            ]
        }
        info = providers.parse_antigravity_summary(summary)
        self.assertEqual(len(info["limits"]), 2)
        self.assertEqual(info["limits"][0]["title"], "Gemini")
        self.assertEqual(info["limits"][0]["sub"], "5 h")
        self.assertAlmostEqual(info["limits"][0]["pct"], 25.0)
        self.assertEqual(info["limits"][0]["reset"], "2026-12-11T17:00:00.123Z")
        self.assertEqual(info["limits"][1]["title"], "Claude & GPT")
        self.assertEqual(info["limits"][1]["sub"], "Wochenlimit")
        self.assertAlmostEqual(info["limits"][1]["pct"], 100.0)

        self.assertEqual(providers.parse_antigravity_plan({"paidTier": {"name": "Google AI Plus"}}), "Google AI Plus")
        self.assertEqual(providers.parse_antigravity_plan({"currentTier": {"id": "free-tier"}}), "Kostenlos")

    def test_parse_gemini_quota_supplement(self):
        quota = {
            "buckets": [
                {"modelId": "claude-opus-5-5-high", "remainingFraction": 1, "resetTime": "2026-12-12T02:08:18Z"},
                {"modelId": "gemini-3-flash", "remainingFraction": 0.74, "resetTime": "2026-12-11T22:35:39Z"},
                {"modelId": "gemini-4-hydrogen-sonar", "remainingFraction": 0.6, "resetTime": "2026-12-11T22:35:39Z"},
            ]
        }
        row = providers.parse_antigravity_gemini_quota(quota)
        self.assertEqual(row["title"], "Gemini")
        self.assertEqual(row["sub"], "5 h")
        self.assertAlmostEqual(row["pct"], 40.0)
        self.assertEqual(row["reset"], "2026-12-11T22:35:39.000Z")
        self.assertEqual(row["window"], 5 * 3600)

        limits = [{"title": "Claude & GPT", "sub": "5 h", "pct": 0.0, "reset": None, "window": 5 * 3600}]
        providers._fill_missing_3p_reset(limits, quota)
        self.assertEqual(limits[0]["reset"], "2026-12-12T02:08:18.000Z")

    def test_expired_token_returns_waiting_hint_without_request(self):
        home = tempfile.mkdtemp(prefix="tokenstats-ag-")
        self.addCleanup(shutil.rmtree, home, True)
        cli_dir = os.path.join(home, ".gemini", "antigravity-cli")
        os.makedirs(os.path.join(cli_dir, "cache"))
        with open(os.path.join(cli_dir, "cache", "default_project_id.txt"), "w") as f:
            f.write("proj-123\n")

        expired_secret = json.dumps({
            "token": {"access_token": "tok-old", "expiry": "2020-01-01T00:00:00Z"},
        }).encode()
        account = providers.discover_antigravity_accounts(home)[0]
        cache = {"accounts": {}}
        info, err = providers.antigravity_limits_with_cache(
            account, lambda: cache, lambda a, e: cache["accounts"].__setitem__(a["id"], e),
            secret_fn=lambda _s, _u: expired_secret, fetch_fn=_no_request, cli_fn=lambda _h: None,
        )
        self.assertIsNone(info)
        self.assertEqual(err, providers.ANTIGRAVITY_WAITING_HINT)

    def test_parse_agy_usage_json(self):
        raw = {
            "status": "SUCCESS",
            "command": {
                "name": "usage",
                "data": {
                    "groups": [
                        {
                            "name": "Gemini Models",
                            "buckets": [
                                {"id": "gemini-weekly", "window": "weekly", "remaining_fraction": 0.51, "reset_time": "2026-12-18T11:04:06Z"},
                                {"id": "gemini-5h", "window": "5h", "remaining_fraction": 0.99, "reset_time": "2026-12-15T17:54:39Z"},
                            ],
                        },
                        {
                            "name": "Claude and GPT models",
                            "buckets": [
                                {"id": "3p-weekly", "window": "weekly", "remaining_fraction": 0.5, "reset_time": "2026-12-18T11:17:05Z"},
                                {"id": "3p-5h", "window": "5h", "remaining_fraction": 1},
                            ],
                        },
                    ]
                },
            },
        }
        info = providers.parse_antigravity_summary(raw)
        self.assertEqual([(l["title"], l["sub"], round(l["pct"])) for l in info["limits"]], [
            ("Gemini", "Wochenlimit", 49),
            ("Gemini", "5 h", 1),
            ("Claude & GPT", "Wochenlimit", 50),
            ("Claude & GPT", "5 h", 0),
        ])


class MultiProviderBackendTest(unittest.TestCase):
    def test_collect_all_combines_claude_codex_antigravity(self):
        home = tempfile.mkdtemp(prefix="tokenstats-all-")
        cache_dir = tempfile.mkdtemp(prefix="tokenstats-cache-")
        self.addCleanup(shutil.rmtree, home, True)
        self.addCleanup(shutil.rmtree, cache_dir, True)

        os.makedirs(os.path.join(home, ".claude"))
        os.makedirs(os.path.join(home, ".codex"))
        with open(os.path.join(home, ".codex", "auth.json"), "w") as f:
            json.dump({"tokens": {"access_token": _make_jwt({"exp": time.time() + 3600})}}, f)
        os.makedirs(os.path.join(home, ".gemini", "antigravity-cli", "cache"))
        with open(os.path.join(home, ".gemini", "antigravity-cli", "cache", "default_project_id.txt"), "w") as f:
            f.write("proj-1\n")

        now = time.time()
        cache_file = os.path.join(cache_dir, "limits.json")
        with open(cache_file, "w") as f:
            json.dump({"accounts": {
                "claude": {"info": {"plan": "Max", "limits": [{"title": "Woche", "sub": "7 d", "pct": 30, "reset": None, "window": 604800}], "extra": None}, "attemptedAt": now, "retryAt": 0, "error": None},
                "codex": {"info": {"plan": "Plus", "limits": [{"title": "Woche", "sub": "7 d", "pct": 75, "reset": None, "window": 604800}], "extra": None}, "attemptedAt": now, "retryAt": 0, "error": None},
                "antigravity": {"info": {"plan": "Google AI Plus", "limits": [{"title": "Gemini", "sub": "5 h", "pct": 50, "reset": None, "window": 18000}], "extra": None}, "attemptedAt": now, "retryAt": 0, "error": None},
            }}, f)

        with mock.patch.object(backend, "HOME", home), \
             mock.patch.object(backend, "CACHE_DIR", cache_dir), \
             mock.patch.object(backend, "LIMITS_CACHE", cache_file), \
             mock.patch("urllib.request.urlopen", _no_request), \
             mock.patch.dict(os.environ, {"HOME": home, "CLAUDE_CONFIG_DIR": "", "TOKENSTATS_CLAUDE_DIRS": "", "CODEX_HOME": "", "TOKENSTATS_CODEX_DIRS": ""}):
            result = backend.collect_all()

        self.assertEqual([p["kind"] for p in result["providers"]], ["claude", "codex", "antigravity"])
        self.assertEqual(result["tightestProvider"], "codex")
        self.assertTrue(result["providers"][0]["hasUsage"])
        self.assertTrue(result["providers"][1]["hasUsage"])
        self.assertFalse(result["providers"][2]["hasUsage"])

    def test_tray_filter_default_rule_and_toggle(self):
        home = tempfile.mkdtemp(prefix="tokenstats-tray-")
        cache_dir = tempfile.mkdtemp(prefix="tokenstats-tray-cache-")
        self.addCleanup(shutil.rmtree, home, True)
        self.addCleanup(shutil.rmtree, cache_dir, True)

        os.makedirs(os.path.join(home, ".claude"))
        os.makedirs(os.path.join(home, ".gemini", "antigravity-cli", "cache"))
        with open(os.path.join(home, ".gemini", "antigravity-cli", "cache", "default_project_id.txt"), "w") as f:
            f.write("proj-1\n")

        now = time.time()
        cache_file = os.path.join(cache_dir, "limits.json")
        with open(cache_file, "w") as f:
            json.dump({"accounts": {
                "claude": {"info": {"plan": "Max", "limits": [{"title": "Woche", "sub": "7 d", "pct": 10, "reset": None, "window": 604800}], "extra": None}, "attemptedAt": now, "retryAt": 0, "error": None},
                "antigravity": {"info": {"plan": "Google AI Ultra", "limits": [
                    {"title": "Gemini", "sub": "5 h", "pct": 29, "reset": None, "window": 18000},
                    {"title": "Claude & GPT", "sub": "Wochenlimit", "pct": 50, "reset": None, "window": 604800},
                ], "extra": None}, "attemptedAt": now, "retryAt": 0, "error": None},
            }}, f)

        with mock.patch.object(backend, "HOME", home), \
             mock.patch.object(backend, "CACHE_DIR", cache_dir), \
             mock.patch.object(backend, "LIMITS_CACHE", cache_file), \
             mock.patch("urllib.request.urlopen", _no_request), \
             mock.patch.dict(os.environ, {"HOME": home, "CLAUDE_CONFIG_DIR": "", "TOKENSTATS_CLAUDE_DIRS": "", "CODEX_HOME": "", "TOKENSTATS_CODEX_DIRS": ""}):
            res1 = backend.collect_all()
            ag1 = next(p for p in res1["providers"] if p["kind"] == "antigravity")
            limits1 = {l["title"]: l for l in ag1["accounts"][0]["limits"]}
            # Regel 3: Claude & GPT bei Antigravity ist standardmäßig stumm, wenn eigenes Claude-Konto da ist
            self.assertTrue(limits1["Gemini"]["inTray"])
            self.assertFalse(limits1["Claude & GPT"]["inTray"])
            self.assertEqual(ag1["pct"], 29)

            # Umschalten aktiviert Claude & GPT wieder explizit
            key = limits1["Claude & GPT"]["key"]
            providers.toggle_tray_override(home, key, False)
            res2 = backend.collect_all()
            ag2 = next(p for p in res2["providers"] if p["kind"] == "antigravity")
            limits2 = {l["title"]: l for l in ag2["accounts"][0]["limits"]}
            self.assertTrue(limits2["Claude & GPT"]["inTray"])
            self.assertEqual(ag2["pct"], 50)


if __name__ == "__main__":
    unittest.main()
