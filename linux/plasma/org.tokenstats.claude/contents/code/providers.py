"""Gemeinsame Anbieter- und Log-Logik für die Linux-Fassungen (Plasma und GTK).

Unterstützt Claude Code (mehrere Konten), Codex (mehrere Konten) und Antigravity (agy).
Zugangsdaten werden ausschließlich gelesen, nie erneuert oder zurückgeschrieben.
Jedes Konto hat sein eigenes 300-s-Abfrageintervall und Retry-After im gemeinsamen Cache.
"""
import base64
import glob
import hashlib
import json
import os
import re
import shutil
import subprocess
import time
import urllib.error
import urllib.request
from datetime import datetime, timedelta, timezone

MIN_INTERVAL_S = 300
OK, MISSING_FOLDER = "ok", "missingFolder"

CLAUDE_WINDOWS = {"session": 5 * 3600, "weekly_all": 7 * 86400, "weekly_scoped": 7 * 86400}

CLAUDE_DIRS_ENV = "TOKENSTATS_CLAUDE_DIRS"
CODEX_DIRS_ENV = "TOKENSTATS_CODEX_DIRS"

CODEX_USAGE_URL = "https://chatgpt.com/backend-api/wham/usage"
ANTIGRAVITY_ENDPOINT = "https://daily-cloudcode-pa.googleapis.com/v1internal:{method}"
ANTIGRAVITY_USER_AGENT = "antigravity (TokenStats)"
ANTIGRAVITY_LOGIN_HINT = "Nicht angemeldet: »agy« im Terminal starten und mit Google anmelden."
ANTIGRAVITY_WAITING_HINT = (
    "Stand der letzten »agy«-Sitzung. Aktualisiert sich, sobald »agy« auf diesem Rechner läuft – "
    "Nutzung auf anderen Geräten oder in der Antigravity-App fehlt bis dahin."
)

MISSING_FOLDER_TEXT = (
    "Ordner nicht gefunden: {path}. "
    "Ist das Laufwerk eingehängt, erscheint das Konto von selbst wieder."
)
MISSING_FOLDER_HINT_CLAUDE = (
    "Kommt der Ordner aus TOKENSTATS_CLAUDE_DIRS, dort entfernen, wenn es ihn nicht mehr gibt."
)
MISSING_FOLDER_HINT_CODEX = (
    "Kommt der Ordner aus TOKENSTATS_CODEX_DIRS, dort entfernen, wenn es ihn nicht mehr gibt."
)

PROVIDER_NAMES = {
    "claude": "Claude",
    "codex": "Codex",
    "antigravity": "Antigravity",
}


# ---------- Hilfsfunktionen ----------

def folder_hash(path):
    """Erste 8 Hex-Zeichen von SHA-256(Pfad), identisch zu macOS/Windows."""
    return hashlib.sha256(path.encode()).hexdigest()[:8]


def short_path(path, home):
    return "~" + path[len(home):] if path.startswith(home + "/") else path


def decimal(x, places=2):
    """Zahl mit deutschem Komma und Punkt als Tausendertrenner: 1234.5 -> „1.234,50“."""
    return f"{x:,.{places}f}".translate(str.maketrans(",.", ".,"))


def hhmm(ts):
    return datetime.fromtimestamp(ts).strftime("%H:%M")


def jwt_payload(token):
    """Dekodiert den Payload-Teil eines JWT ohne Signaturprüfung (nur für E-Mail/Plan/Ablaufzeit)."""
    if not isinstance(token, str):
        return None
    parts = token.split(".")
    if len(parts) < 2:
        return None
    part = parts[1]
    part += "=" * (-len(part) % 4)
    try:
        raw = base64.urlsafe_b64decode(part.encode("ascii"))
        data = json.loads(raw.decode("utf-8"))
        return data if isinstance(data, dict) else None
    except (ValueError, UnicodeDecodeError):
        return None


def parse_iso_timestamp(text):
    """Parst ISO-8601-Zeitstempel inkl. Z-Suffix und Nanosekunden (Python 3.10+ sicher)."""
    if not isinstance(text, str) or not text:
        return None
    s = text.strip()
    if s.endswith("Z"):
        s = s[:-1] + "+00:00"
    # Nanosekunden auf Mikrosekunden kürzen (z. B. Go time.Time mit 9 Nachkommastellen)
    s = re.sub(r"(\.\d{6})\d+", r"\1", s)
    try:
        dt = datetime.fromisoformat(s)
    except ValueError:
        return None
    if dt.tzinfo is None:
        dt = dt.replace(tzinfo=timezone.utc)
    return dt


def normalize_iso(text):
    """Normalisiert Zeitstempel auf Millisekunden-ISO-8601, damit auch JS Date.parse() ihn versteht."""
    dt = parse_iso_timestamp(text)
    if dt is None:
        return None
    return dt.astimezone(timezone.utc).isoformat(timespec="milliseconds").replace("+00:00", "Z")


def worst_pct(info):
    """Höchster Prozentwert eines Stands, None ohne Stand oder ohne Limits."""
    return max((l["pct"] for l in (info or {}).get("limits") or []), default=None)


def tightest_id(accounts):
    """[{id, info|pct}] -> ID des knappsten Kontos (höchstes Limit, bei Gleichstand das frühere);
    hat keins einen Stand, das erste; ohne Konten None."""
    best, best_pct = None, None
    for account in accounts:
        pct = worst_pct(account.get("info")) if "info" in account else account.get("pct")
        if pct is not None and (best_pct is None or pct > best_pct):
            best, best_pct = account["id"], pct
    return best or (accounts[0]["id"] if accounts else None)


# ---------- Codex ----------

def read_codex_auth(path):
    try:
        with open(path) as f:
            root = json.load(f)
    except (OSError, ValueError):
        return None
    if not isinstance(root, dict):
        return None
    tokens = root.get("tokens")
    return tokens if isinstance(tokens, dict) else None


def discover_codex_accounts(home):
    """-> [{id, kind, folder, dir, label, source, state}] für Codex.

    Standard: ~/.codex (wenn auth.json vorhanden). Automatisch: ~/.codex-*/~/.codex_* mit auth.json.
    Von Hand: CODEX_HOME und TOKENSTATS_CODEX_DIRS (fehlende Ordner bleiben als missingFolder sichtbar).
    Doppelte Ordner (Realpath) und doppelte Anmeldungen (account_id) zählen nur einmal.
    """
    try:
        names = sorted(n for n in os.listdir(home) if n.startswith((".codex-", ".codex_")))
    except OSError:
        names = []
    candidates = []
    if os.path.isfile(f"{home}/.codex/auth.json"):
        candidates.append((None, "default"))
    for n in names:
        p = f"{home}/{n}"
        if os.path.isdir(p) and os.path.isfile(f"{p}/auth.json"):
            candidates.append((p, "auto"))
    for extra in [os.environ.get("CODEX_HOME", "")] + os.environ.get(CODEX_DIRS_ENV, "").split(":"):
        if extra:
            candidates.append((os.path.abspath(os.path.expanduser(extra)).rstrip("/"), "manual"))

    accounts, real_seen, id_seen = [], set(), set()
    for folder, source in candidates:
        path = folder or f"{home}/.codex"
        exists = os.path.isdir(path)
        if not exists and source != "manual":
            continue
        real = os.path.realpath(path)
        if real in real_seen:
            continue
        real_seen.add(real)
        tokens = read_codex_auth(f"{path}/auth.json") if exists else None
        acc_id = (tokens or {}).get("account_id") or None
        if acc_id and acc_id in id_seen:
            continue
        if acc_id:
            id_seen.add(acc_id)
        claims = jwt_payload((tokens or {}).get("id_token")) or {}
        email = claims.get("email") or ""
        label = email.split("@")[0] if email else (os.path.basename(folder).lstrip(".") if folder else "Standard")
        accounts.append({
            "id": f"codex@{folder_hash(folder)}" if folder else "codex",
            "kind": "codex",
            "folder": folder,
            "dir": path,
            "label": label,
            "source": source,
            "state": OK if exists else MISSING_FOLDER,
        })
    return accounts


def codex_login_hint(account, home):
    if account.get("folder"):
        folder = short_path(account["folder"], home)
        return f"»CODEX_HOME={folder} codex« einmal starten oder »CODEX_HOME={folder} codex login«."
    return "»codex« einmal starten oder »codex login«."


def describe_codex_window(seconds):
    """18000 s -> ('Session', '5 h'), 604800 s -> ('Woche', '7 d')."""
    if not seconds or seconds <= 0:
        return "Limit", ""
    hours = seconds / 3600.0
    if hours >= 24 * 6:
        return "Woche", f"{int(round(hours / 24))} d"
    if hours >= 24:
        return "Tag", f"{int(round(hours / 24))} d"
    return "Session", f"{int(round(hours))} h"


def parse_codex_usage(data, tokens=None):
    """Parst die Antwort von chatgpt.com/backend-api/wham/usage in das Linux-Limit-Format."""
    rate_limit = data.get("rate_limit") if isinstance(data, dict) else None
    if not isinstance(rate_limit, dict):
        raise ValueError("badResponse")

    rows = []

    def add_window(win, title_override=None):
        if not isinstance(win, dict) or win.get("used_percent") is None:
            return
        length = win.get("limit_window_seconds")
        default_title, note = describe_codex_window(length)
        reset_at = win.get("reset_at")
        reset_iso = None
        if isinstance(reset_at, (int, float)):
            reset_iso = datetime.fromtimestamp(reset_at, tz=timezone.utc).isoformat().replace("+00:00", "Z")
        rows.append({
            "title": title_override or default_title,
            "sub": note,
            "pct": float(win["used_percent"]),
            "reset": reset_iso,
            "window": float(length) if length else 0,
        })

    add_window(rate_limit.get("primary_window"))
    add_window(rate_limit.get("secondary_window"))
    review = data.get("code_review_rate_limit")
    if isinstance(review, dict):
        add_window(review.get("primary_window"), "Code-Review")

    for extra in data.get("additional_rate_limits") or []:
        if not isinstance(extra, dict):
            continue
        name = extra.get("limit_name") or extra.get("metered_feature") or "Weiteres Limit"
        rl = extra.get("rate_limit")
        if isinstance(rl, dict):
            add_window(rl.get("primary_window"), name)
            add_window(rl.get("secondary_window"), name)

    extra_txt = None
    credits_info = data.get("credits")
    if isinstance(credits_info, dict):
        if credits_info.get("unlimited") is True:
            extra_txt = "Credits unbegrenzt"
        elif credits_info.get("has_credits") is True and credits_info.get("balance") is not None:
            try:
                extra_txt = f"Credits {decimal(float(credits_info['balance']))}"
            except (TypeError, ValueError):
                pass

    claims = jwt_payload((tokens or {}).get("id_token")) or {}
    auth = claims.get("https://api.openai.com/auth")
    plan = (auth.get("chatgpt_plan_type") if isinstance(auth, dict) else None) or data.get("plan_type") or ""
    if plan:
        plan = plan[:1].upper() + plan[1:]

    return {"plan": plan, "limits": rows, "extra": extra_txt}


def fetch_codex_limits(tokens):
    headers = {"Authorization": f"Bearer {tokens['access_token']}"}
    account_id = tokens.get("account_id")
    if account_id:
        headers["chatgpt-account-id"] = account_id
    req = urllib.request.Request(CODEX_USAGE_URL, headers=headers)
    with urllib.request.urlopen(req, timeout=15) as resp:
        data = json.load(resp)
    return parse_codex_usage(data, tokens)


def scan_codex_log(path):
    """Parst eine Codex-JSONL-Datei -> [(day, model, in, out, cache_read, cw5m, cw1h)]."""
    events = []
    model = None
    last_total = None
    with open(path, errors="replace") as f:
        for line in f:
            if '"token_count"' not in line and '"turn_context"' not in line:
                continue
            try:
                e = json.loads(line)
                payload = e.get("payload")
                if not isinstance(payload, dict):
                    continue
            except (ValueError, TypeError):
                continue

            etype = e.get("type")
            if etype == "turn_context":
                m = payload.get("model")
                if isinstance(m, str) and m:
                    model = m
                continue

            if etype != "event_msg" or payload.get("type") != "token_count":
                continue
            info = payload.get("info")
            if not isinstance(info, dict):
                continue
            total = info.get("total_token_usage")
            if not isinstance(total, dict):
                continue
            dt = parse_iso_timestamp(e.get("timestamp"))
            if dt is None:
                continue

            t_in = int(total.get("input_tokens") or 0)
            t_cached = int(total.get("cached_input_tokens") or 0)
            t_cw = int(total.get("cache_write_input_tokens") or 0)
            t_out = int(total.get("output_tokens") or 0)

            if last_total is not None:
                l_in, l_cached, l_cw, l_out = last_total
                if t_in >= l_in and t_cached >= l_cached and t_cw >= l_cw and t_out >= l_out:
                    d_in = t_in - l_in
                    d_cached = t_cached - l_cached
                    d_cw = t_cw - l_cw
                    d_out = t_out - l_out
                else:
                    last_u = info.get("last_token_usage")
                    src = last_u if isinstance(last_u, dict) else total
                    d_in = int(src.get("input_tokens") or 0)
                    d_cached = int(src.get("cached_input_tokens") or 0)
                    d_cw = int(src.get("cache_write_input_tokens") or 0)
                    d_out = int(src.get("output_tokens") or 0)
            else:
                d_in, d_cached, d_cw, d_out = t_in, t_cached, t_cw, t_out

            last_total = (t_in, t_cached, t_cw, t_out)

            # OpenAI zählt Cache-Reads als Teil von input_tokens; hier getrennt ausweisen.
            net_in = max(d_in - d_cached - d_cw, 0)
            if net_in == 0 and d_out == 0 and d_cached == 0 and d_cw == 0:
                continue
            events.append((dt.astimezone().date(), model or "codex", net_in, d_out, d_cached, d_cw, 0))
    return events


def codex_log_files(accounts):
    """JSONL-Dateien aus sessions/ und archived_sessions/ aller Codex-Konten (jeder Realpath einmal)."""
    roots, files = set(), {}
    for account in accounts:
        for sub in ("sessions", "archived_sessions"):
            root = os.path.realpath(f"{account['dir']}/{sub}")
            if root in roots or not os.path.isdir(root):
                continue
            roots.add(root)
            for path in glob.glob(f"{root}/**/*.jsonl", recursive=True):
                files.setdefault(os.path.realpath(path), path)
    return list(files.values())


def collect_codex_usage(accounts, price_for_fn, model_name_fn, days=31):
    today = datetime.now().astimezone().date()
    since = today - timedelta(days=days - 1)
    per_day = {}
    for path in codex_log_files(accounts):
        try:
            mtime_day = datetime.fromtimestamp(os.stat(path).st_mtime).date()
        except OSError:
            continue
        if mtime_day < since:
            continue
        for day, model, *counts in scan_codex_log(path):
            if day < since:
                continue
            acc = per_day.setdefault(day, {}).setdefault(model, [0, 0, 0, 0, 0])
            for i, n in enumerate(counts):
                acc[i] += n
    out = []
    for day in (today - timedelta(days=i) for i in range(days - 1, -1, -1)):
        models = []
        for model, (i, o, cr, w5, w1) in per_day.get(day, {}).items():
            p = price_for_fn(model)
            value = None if not p else (
                i * p["input"] + o * p["output"] + cr * p["cacheRead"]
                + w5 * p["cacheWrite5m"] + w1 * p["cacheWrite1h"]
            )
            models.append({"model": model_name_fn(model), "in": i, "out": o, "cache": cr + w5 + w1, "value": value})
        out.append({"date": day.isoformat(), "models": models})
    return out


# ---------- Antigravity ----------

def discover_antigravity_accounts(home):
    """Erkennt die lokale Antigravity-CLI (~/.gemini/antigravity-cli)."""
    cli_dir = f"{home}/.gemini/antigravity-cli"
    if not os.path.isdir(cli_dir):
        return []
    return [{
        "id": "antigravity",
        "kind": "antigravity",
        "folder": None,
        "dir": cli_dir,
        "label": "Antigravity",
        "source": "default",
        "state": OK,
    }]


def read_secret_service(service="gemini", username="antigravity"):
    """Liest ein Secret aus org.freedesktop.secrets (KWallet / GNOME Keyring) ohne externe Pakete."""
    # 1. PyGObject Gio D-Bus (standardmäßig auf Linux-Desktops vorhanden, eine persistente Verbindung)
    try:
        from gi.repository import Gio, GLib
        bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
        res = bus.call_sync(
            "org.freedesktop.secrets", "/org/freedesktop/secrets",
            "org.freedesktop.Secret.Service", "OpenSession",
            GLib.Variant("(sv)", ("plain", GLib.Variant("s", ""))),
            GLib.VariantType("(vo)"), Gio.DBusCallFlags.NONE, 5000, None,
        )
        session_path = res.unpack()[1]
        try:
            res = bus.call_sync(
                "org.freedesktop.secrets", "/org/freedesktop/secrets",
                "org.freedesktop.Secret.Service", "SearchItems",
                GLib.Variant("(a{ss})", ({"service": service, "username": username},)),
                GLib.VariantType("(aoao)"), Gio.DBusCallFlags.NONE, 5000, None,
            )
            unlocked, _locked = res.unpack()
            if not unlocked:
                return None
            res = bus.call_sync(
                "org.freedesktop.secrets", unlocked[0],
                "org.freedesktop.Secret.Item", "GetSecret",
                GLib.Variant("(o)", (session_path,)),
                GLib.VariantType("((oayays))"), Gio.DBusCallFlags.NONE, 5000, None,
            )
            return bytes(res.get_child_value(0).get_child_value(2).unpack())
        finally:
            try:
                bus.call_sync(
                    "org.freedesktop.secrets", session_path,
                    "org.freedesktop.Secret.Session", "Close",
                    None, None, Gio.DBusCallFlags.NONE, 2000, None,
                )
            except Exception:
                pass
    except Exception:
        pass

    # 2. Fallback: python-dbus
    try:
        import dbus
        bus = dbus.SessionBus()
        svc_obj = bus.get_object("org.freedesktop.secrets", "/org/freedesktop/secrets")
        svc = dbus.Interface(svc_obj, "org.freedesktop.Secret.Service")
        _out, session_path = svc.OpenSession("plain", dbus.String(""))
        try:
            unlocked, _locked = svc.SearchItems({"service": service, "username": username})
            if not unlocked:
                return None
            item_obj = bus.get_object("org.freedesktop.secrets", unlocked[0])
            item = dbus.Interface(item_obj, "org.freedesktop.Secret.Item")
            secret = item.GetSecret(session_path)
            return bytes(secret[2])
        finally:
            try:
                sess = dbus.Interface(bus.get_object("org.freedesktop.secrets", session_path),
                                      "org.freedesktop.Secret.Session")
                sess.Close()
            except Exception:
                pass
    except Exception:
        pass

    # 3. Fallback: secret-tool CLI (falls installiert)
    try:
        raw = subprocess.check_output(
            ["secret-tool", "lookup", "service", service, "username", username],
            stderr=subprocess.DEVNULL, timeout=5,
        )
        return raw if raw else None
    except Exception:
        return None


def parse_antigravity_credentials(raw):
    """Parst go-keyring-base64:<Base64(JSON)> oder reines JSON aus dem Schlüsselbund."""
    if not raw:
        return None
    if isinstance(raw, bytes):
        text = raw.decode("utf-8", errors="replace").strip()
    else:
        text = str(raw).strip()
    if text.startswith("go-keyring-base64:"):
        b64 = text[len("go-keyring-base64:"):]
        b64 += "=" * (-len(b64) % 4)
        try:
            text = base64.b64decode(b64).decode("utf-8")
        except (ValueError, UnicodeDecodeError):
            return None
    try:
        root = json.loads(text)
    except ValueError:
        return None
    if not isinstance(root, dict):
        return None
    token = root.get("token")
    if not isinstance(token, dict):
        return None
    access_token = token.get("access_token")
    if not isinstance(access_token, str) or not access_token:
        return None
    email = root.get("id_token_email") or (jwt_payload(root.get("id_token")) or {}).get("email")
    return {
        "access_token": access_token,
        "expires_at": parse_iso_timestamp(token.get("expiry")),
        "email": email,
    }


def read_antigravity_project_id(cli_dir):
    try:
        with open(f"{cli_dir}/cache/default_project_id.txt") as f:
            pid = f.read().strip()
        return pid or None
    except OSError:
        return None


def _ag_group_name(name):
    if not name:
        return "Kontingent"
    low = name.lower()
    if low == "gemini models":
        return "Gemini"
    if low == "claude and gpt models":
        return "Claude & GPT"
    return name


def _ag_window_info(window):
    low = (window or "").lower()
    if low == "weekly":
        return "Wochenlimit", 7 * 86400
    if low == "daily":
        return "Tageslimit", 86400
    if "5h" in low or "five" in low:
        return "5 h", 5 * 3600
    return (window or ""), 0


def parse_antigravity_summary(data):
    """Parst sowohl `retrieveUserQuotaSummary` (camelCase) als auch `agy usage --json` (snake_case)."""
    if isinstance(data, dict) and isinstance(data.get("command"), dict):
        cmd_data = data["command"].get("data")
        if isinstance(cmd_data, dict):
            data = cmd_data
    groups = data.get("groups") if isinstance(data, dict) else None
    if not isinstance(groups, list):
        raise ValueError("badResponse")
    rows = []
    for group in groups:
        if not isinstance(group, dict):
            continue
        title = _ag_group_name(group.get("displayName") or group.get("name"))
        for bucket in group.get("buckets") or []:
            if not isinstance(bucket, dict):
                continue
            sub, length = _ag_window_info(bucket.get("window"))
            rem = bucket.get("remainingFraction")
            if rem is None:
                rem = bucket.get("remaining_fraction")
            pct = (1.0 - (float(rem) if rem is not None else 0.0)) * 100.0
            reset_raw = bucket.get("resetTime") or bucket.get("reset_time")
            rows.append({
                "title": title,
                "sub": sub,
                "pct": max(0.0, min(100.0, pct)),
                "reset": normalize_iso(reset_raw),
                "window": length,
            })
    if not rows:
        raise ValueError("badResponse")
    return {"plan": "", "limits": rows, "extra": None}


def find_agy_binary(home=None):
    exe = shutil.which("agy")
    if exe:
        return exe
    if home:
        candidate = os.path.join(home, ".local", "bin", "agy")
        if os.path.isfile(candidate) and os.access(candidate, os.X_OK):
            return candidate
    return None


def fetch_antigravity_via_cli(home=None):
    """Ruft `agy usage --json` auf — liefert Gemini (Woche + 5 h) UND Claude & GPT (Woche + 5 h)."""
    exe = find_agy_binary(home)
    if not exe:
        return None
    clean_env = {
        k: v for k, v in os.environ.items()
        if k != "GEMINI_HOME" and not k.startswith(("ANTIGRAVITY_", "AGY_"))
    }
    if home:
        clean_env["HOME"] = home
    proc = subprocess.run(
        [exe, "usage", "--json"],
        capture_output=True, text=True, timeout=20, env=clean_env,
    )
    out = (proc.stdout or "").strip()
    if proc.returncode != 0 or not out:
        return None
    data = json.loads(out)
    return parse_antigravity_summary(data)


def parse_antigravity_plan(data):
    if not isinstance(data, dict):
        return ""
    paid = data.get("paidTier")
    if isinstance(paid, dict) and paid.get("name"):
        return str(paid["name"])
    current = data.get("currentTier")
    if isinstance(current, dict):
        if current.get("id") == "free-tier":
            return "Kostenlos"
        if current.get("name"):
            return str(current["name"])
    return ""


def _post_json(url, body, headers):
    payload = json.dumps(body).encode("utf-8")
    req = urllib.request.Request(
        url, data=payload,
        headers={**headers, "Content-Type": "application/json"},
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=15) as resp:
        return json.load(resp)


def parse_antigravity_gemini_quota(data):
    """Ergänzt das Gemini-5-h-Limit aus retrieveUserQuota, wenn retrieveUserQuotaSummary Gemini weglässt."""
    buckets = data.get("buckets") if isinstance(data, dict) else None
    if not isinstance(buckets, list):
        return None
    best = None
    for bucket in buckets:
        if not isinstance(bucket, dict):
            continue
        model_id = str(bucket.get("modelId") or "").lower()
        if not model_id.startswith("gemini-"):
            continue
        rem = bucket.get("remainingFraction")
        rem_f = float(rem) if rem is not None else 0.0
        if best is None or rem_f < best[0]:
            best = (rem_f, bucket.get("resetTime"))
    if best is None:
        return None
    pct = max(0.0, min(100.0, (1.0 - best[0]) * 100.0))
    return {
        "title": "Gemini",
        "sub": "5 h",
        "pct": pct,
        "reset": normalize_iso(best[1]),
        "window": 5 * 3600,
    }


def _fill_missing_3p_reset(limits, quota_data):
    """Füllt eine fehlende Reset-Zeit am 5-h-Fenster von Claude & GPT aus retrieveUserQuota auf."""
    buckets = quota_data.get("buckets") if isinstance(quota_data, dict) else None
    if not isinstance(buckets, list):
        return
    reset_3p = None
    for bucket in buckets:
        if not isinstance(bucket, dict):
            continue
        model_id = str(bucket.get("modelId") or "").lower()
        if model_id.startswith(("claude-", "gpt-")) and bucket.get("resetTime"):
            reset_3p = normalize_iso(bucket.get("resetTime"))
            if reset_3p:
                break
    if not reset_3p:
        return
    for row in limits:
        if row.get("title") == "Claude & GPT" and row.get("sub") == "5 h" and not row.get("reset"):
            row["reset"] = reset_3p


def fetch_antigravity_limits(creds, project_id):
    headers = {
        "Authorization": f"Bearer {creds['access_token']}",
        "User-Agent": ANTIGRAVITY_USER_AGENT,
    }
    summary = _post_json(
        ANTIGRAVITY_ENDPOINT.format(method="retrieveUserQuotaSummary"),
        {"project": project_id},
        headers,
    )
    info = parse_antigravity_summary(summary)
    # Bei Google AI Ultra lässt retrieveUserQuotaSummary die Gemini-Gruppe weg;
    # retrieveUserQuota liefert die 5-h-Kontingente der Gemini-Modelle trotzdem.
    if not any(row.get("title") == "Gemini" for row in info["limits"]):
        try:
            quota = _post_json(
                ANTIGRAVITY_ENDPOINT.format(method="retrieveUserQuota"),
                {"project": project_id},
                headers,
            )
            gemini_row = parse_antigravity_gemini_quota(quota)
            if gemini_row is not None:
                info["limits"].insert(0, gemini_row)
            _fill_missing_3p_reset(info["limits"], quota)
        except Exception:
            pass
    try:
        tier = _post_json(
            ANTIGRAVITY_ENDPOINT.format(method="loadCodeAssist"),
            {"metadata": {"ideType": "ANTIGRAVITY"}},
            headers,
        )
        info["plan"] = parse_antigravity_plan(tier)
    except Exception:
        pass
    return info


# ---------- Cache & Abruf für Codex + Antigravity ----------

def codex_limits_with_cache(account, home, read_cache_fn, save_entry_fn, fetch_fn=fetch_codex_limits):
    """-> (Stand, Fehlertext) eines Codex-Kontos mit eigenem 300-s-Intervall."""
    if account.get("state") == MISSING_FOLDER:
        return None, None
    now = time.time()
    entry = read_cache_fn()["accounts"].get(account["id"]) or {}
    info = entry.get("info")
    retry_at = entry.get("retryAt", 0)
    if now < retry_at:
        return info, f"Abfrage pausiert (Rate-Limit) · wieder ab {hhmm(retry_at)}"
    if now - entry.get("attemptedAt", 0) < MIN_INTERVAL_S:
        return info, entry.get("error")

    hint = codex_login_hint(account, home)
    tokens = read_codex_auth(f"{account['dir']}/auth.json")
    access_token = (tokens or {}).get("access_token")
    if not access_token:
        return info, f"Nicht angemeldet: {hint}"
    exp = (jwt_payload(access_token) or {}).get("exp")
    if isinstance(exp, (int, float)) and exp < now:
        return info, f"Anmeldung abgelaufen: {hint}"

    entry.update({"attemptedAt": now, "retryAt": 0, "error": None})
    save_entry_fn(account, entry)
    try:
        entry["info"] = fetch_fn(tokens)
    except urllib.error.HTTPError as e:
        if e.code == 429:
            try:
                wait = int(e.headers.get("Retry-After", ""))
            except (ValueError, TypeError, AttributeError):
                wait = 0
            entry["retryAt"] = now + min(max(wait, MIN_INTERVAL_S), 86400)
            entry["error"] = f"Abfrage pausiert (Rate-Limit) · wieder ab {hhmm(entry['retryAt'])}"
        elif e.code == 401:
            entry["error"] = f"Anmeldung abgelaufen: {hint}"
        else:
            entry["error"] = f"Server antwortet mit HTTP {e.code}."
    except Exception as e:
        entry["error"] = f"Offline ({type(e).__name__})"
    save_entry_fn(account, entry)
    return entry.get("info"), entry["error"]


def antigravity_limits_with_cache(
    account, read_cache_fn, save_entry_fn,
    secret_fn=read_secret_service, fetch_fn=fetch_antigravity_limits,
    cli_fn=fetch_antigravity_via_cli,
):
    """-> (Stand, Fehlertext) für Antigravity mit 300-s-Intervall.

    Primär über `agy usage --json` (liefert Gemini Wochen- + 5-h-Limit und Claude & GPT vollständig),
    sonst Fallback auf OAuth-Token aus dem Schlüsselbund + `retrieveUserQuotaSummary` / `retrieveUserQuota`.
    """
    now = time.time()
    entry = read_cache_fn()["accounts"].get(account["id"]) or {}
    info = entry.get("info")
    retry_at = entry.get("retryAt", 0)
    if now < retry_at:
        return info, f"Abfrage pausiert (Rate-Limit) · wieder ab {hhmm(retry_at)}"
    if now - entry.get("attemptedAt", 0) < MIN_INTERVAL_S:
        return info, entry.get("error")

    home = os.path.dirname(os.path.dirname(account["dir"]))
    cli_info = None
    if cli_fn is not None:
        try:
            cli_info = cli_fn(home)
        except Exception:
            cli_info = None

    if cli_info is not None:
        # Plan aus vorhandenem Cache behalten oder optional über loadCodeAssist nachladen
        plan = (info or {}).get("plan") or ""
        creds = parse_antigravity_credentials(secret_fn("gemini", "antigravity"))
        if creds and (creds["expires_at"] is None or creds["expires_at"].timestamp() >= now):
            try:
                tier = _post_json(
                    ANTIGRAVITY_ENDPOINT.format(method="loadCodeAssist"),
                    {"metadata": {"ideType": "ANTIGRAVITY"}},
                    {"Authorization": f"Bearer {creds['access_token']}", "User-Agent": ANTIGRAVITY_USER_AGENT},
                )
                plan = parse_antigravity_plan(tier) or plan
            except Exception:
                pass
        cli_info["plan"] = plan
        entry.update({"attemptedAt": now, "retryAt": 0, "error": None, "info": cli_info})
        save_entry_fn(account, entry)
        return entry.get("info"), None

    creds = parse_antigravity_credentials(secret_fn("gemini", "antigravity"))
    project_id = read_antigravity_project_id(account["dir"])
    if not creds or not project_id:
        return info, ANTIGRAVITY_LOGIN_HINT
    if creds["expires_at"] is not None and creds["expires_at"].timestamp() < now:
        return info, ANTIGRAVITY_WAITING_HINT

    entry.update({"attemptedAt": now, "retryAt": 0, "error": None})
    save_entry_fn(account, entry)
    try:
        entry["info"] = fetch_fn(creds, project_id)
    except urllib.error.HTTPError as e:
        if e.code == 429:
            try:
                wait = int(e.headers.get("Retry-After", ""))
            except (ValueError, TypeError, AttributeError):
                wait = 0
            entry["retryAt"] = now + min(max(wait, MIN_INTERVAL_S), 86400)
            entry["error"] = f"Abfrage pausiert (Rate-Limit) · wieder ab {hhmm(entry['retryAt'])}"
        elif e.code == 401:
            entry["error"] = ANTIGRAVITY_LOGIN_HINT
        else:
            entry["error"] = f"Server antwortet mit HTTP {e.code}."
    except Exception as e:
        entry["error"] = f"Offline ({type(e).__name__})"
    save_entry_fn(account, entry)
    return entry.get("info"), entry["error"]


def tightest_provider_kind(providers):
    """Liefert den `kind` des Anbieters mit dem höchsten Limit (sonst den ersten)."""
    best_kind, best_pct = None, None
    for p in providers:
        pct = p.get("pct")
        if pct is not None and (best_pct is None or pct > best_pct):
            best_kind, best_pct = p["kind"], pct
    return best_kind or (providers[0]["kind"] if providers else None)


# ---------- Taskbar-Filter (Regel 3 + Einzel-Umschaltung je Limit) ----------

def prefs_path(home):
    return os.path.join(home, ".config", "tokenstats", "prefs.json")


def read_prefs(home):
    try:
        with open(prefs_path(home)) as f:
            data = json.load(f)
    except (OSError, ValueError):
        return {"trayOverrides": {}}
    if not isinstance(data, dict):
        return {"trayOverrides": {}}
    overrides = data.get("trayOverrides")
    return {"trayOverrides": dict(overrides) if isinstance(overrides, dict) else {}}


def write_prefs(home, prefs):
    path = prefs_path(home)
    try:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        tmp = f"{path}.{os.getpid()}.tmp"
        with open(tmp, "w") as f:
            json.dump(prefs, f, indent=2)
        os.replace(tmp, path)
    except OSError:
        pass


def limit_key(account_id, row):
    return f"{account_id}:{row.get('title') or ''}:{row.get('sub') or ''}"


def default_in_tray(kind, row, has_own_3p_provider):
    """Regel 3: Antigravity-Drittanbieter-Limits (Claude & GPT) zählen standardmäßig nicht für die Taskbar,
    sobald ein eigenes Claude- oder Codex-Konto vorhanden ist."""
    if kind == "antigravity" and row.get("title") == "Claude & GPT" and has_own_3p_provider:
        return False
    return True


def annotate_tray_limits(kind, account_id, limits, has_own_3p_provider, overrides):
    """Ergänzt jede Limit-Zeile um `key` und `inTray` (Kopie, mutiert Cache nicht)."""
    out = []
    for row in limits or []:
        key = limit_key(account_id, row)
        if key in overrides:
            in_tray = bool(overrides[key])
        else:
            in_tray = default_in_tray(kind, row, has_own_3p_provider)
        out.append({**row, "key": key, "inTray": in_tray})
    return out


def tray_worst_pct(limits):
    """Höchstes Limit unter allen für die Taskbar aktiven Zeilen, sonst None."""
    return max((l["pct"] for l in (limits or []) if l.get("inTray", True)), default=None)


def toggle_tray_override(home, key, current_in_tray):
    """Kehrt den Taskbar-Zustand eines Limits in prefs.json um und liefert den neuen Zustand."""
    prefs = read_prefs(home)
    new_val = not bool(current_in_tray)
    prefs["trayOverrides"][key] = new_val
    write_prefs(home, prefs)
    return new_val
