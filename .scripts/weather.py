#!/usr/bin/env python3
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta, timezone
import html
import json
import re
import textwrap
import urllib.request
import xml.etree.ElementTree as ET
from zoneinfo import ZoneInfo

WRAP_WIDTH = 78

# Greater Victoria alert region code is bc43 on Environment Canada's warning/alert pages
ALERT_FEED_URLS = [
    "https://weather.gc.ca/rss/battleboard/bc43_e.xml",
    "https://dd.weather.gc.ca/alerts/cap/bc43/",
]

# Victoria city page / Atom candidates
CITY_PAGE_URL = "https://weather.gc.ca/en/location/index.html?coords=48.433,-123.362"
ALERTS_PAGE_URL = "https://weather.gc.ca/warnings/report_e.html?bc43"
CITY_ATOM_FALLBACKS = [
    "https://weather.gc.ca/rss/city/bc-85_e.xml",
    "https://weather.gc.ca/rss/battleboard/bc-85_e.xml",
]

# CHS IWLS API for Victoria Harbour (station code 07120)
IWLS_BASE = "https://api-iwls.dfo-mpo.gc.ca/api/v1"
VICTORIA_STATION_CODE = "07120"
PACIFIC_TZ = ZoneInfo("America/Vancouver")

ATOM_NS = {"atom": "http://www.w3.org/2005/Atom"}


def clean_text(raw):
    if not raw:
        return ""
    text = html.unescape(raw)
    text = re.sub(r"<[^>]+>", " ", text)
    return " ".join(text.split())


def escape_conky(text):
    """Escape literal dollar signs in external text so Conky execpi ignores them."""
    return text.replace("$", "$$") if text else ""


def _find_first(parent, *paths, namespaces=None):
    """Return the first matching Element using explicit `is not None` checks."""
    for path in paths:
        el = parent.find(path, namespaces) if namespaces else parent.find(path)
        if el is not None:
            return el
    return None


def fetch_url(url, timeout=10, accept="application/atom+xml,application/xml,text/xml,text/html,*/*"):
    req = urllib.request.Request(
        url,
        headers={
            "User-Agent": "Mozilla/5.0 (X11; Linux x86_64) ConkyWeatherScript/1.0",
            "Accept": accept,
        },
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return resp.read().decode("utf-8", errors="replace")


def discover_atom_links(html_text):
    """Extract Atom/RSS feed URLs linked on Environment Canada pages."""
    found = []
    for match in re.findall(r'href=["\']([^"\']*(?:rss|atom|battleboard)[^"\']*)["\']', html_text, re.I):
        url = html.unescape(match)
        if url.startswith("/"):
            url = "https://weather.gc.ca" + url
        if url not in found:
            found.append(url)
    return found


def parse_atom_entries(xml_text):
    """Parse Atom <entry> items into clean (title, summary, updated) dicts."""
    root = ET.fromstring(xml_text)
    entries = []

    raw_entries = root.findall("atom:entry", ATOM_NS)
    if not raw_entries:
        raw_entries = root.findall("entry")

    for entry in raw_entries:
        title_el = _find_first(entry, "atom:title", namespaces=ATOM_NS)
        if title_el is None:
            title_el = _find_first(entry, "title")
        title = clean_text(title_el.text if title_el is not None else "")

        summary_el = _find_first(entry, "atom:summary", "atom:content", namespaces=ATOM_NS)
        if summary_el is None:
            summary_el = _find_first(entry, "summary", "content")
        summary = clean_text(summary_el.text if summary_el is not None else "")

        updated_el = _find_first(entry, "atom:updated", namespaces=ATOM_NS)
        if updated_el is None:
            updated_el = _find_first(entry, "updated")
        updated = clean_text(updated_el.text if updated_el is not None else "")

        if title or summary:
            entries.append({"title": title, "summary": summary, "updated": updated})

    return entries


def get_alerts_section():
    lines = ["${color1}GREATER VICTORIA ALERTS ${hr 2}${color}\n"]
    discovered_urls = []

    try:
        page_html = fetch_url(ALERTS_PAGE_URL)
        discovered_urls = [u for u in discover_atom_links(page_html) if "battleboard" in u or "alert" in u.lower()]
    except Exception:
        pass

    candidates = discovered_urls + [ALERT_FEED_URLS[0]]
    entries = None
    last_err = None

    for url in candidates:
        try:
            xml_data = fetch_url(url)
            entries = parse_atom_entries(xml_data)
            break
        except Exception as e:
            last_err = e

    if entries is None:
        lines.append(f"${{color5}}Alerts Feed Error: {escape_conky(str(last_err))}${{color}}\n")
        return "\n".join(lines)

    active = [
        e for e in entries
        if "no alerts in effect" not in (e["title"] + " " + e["summary"]).lower()
    ]

    if not active:
        lines.append("${color3}• No active weather alerts in effect${color1}\n")
        return "\n".join(lines)

    for alert in active[:4]:
        header = alert["title"] or "Weather Alert"
        wrapped_title = "\n  ".join(textwrap.wrap(header, WRAP_WIDTH))
        lines.append(f"${{color5}}! {escape_conky(wrapped_title)}${{color1}}")
        if alert["summary"]:
            short_sum = alert["summary"][:260] + ("..." if len(alert["summary"]) > 260 else "")
            wrapped_sum = "\n  ".join(textwrap.wrap(short_sum, WRAP_WIDTH))
            lines.append(f"${{color7}}  {escape_conky(wrapped_sum)}${{color1}}")
        lines.append("")

    return "\n".join(lines)


def get_conditions_section():
    lines = ["${color1}VICTORIA WEATHER ${hr 2}${color}\n"]
    discovered_urls = []

    try:
        page_html = fetch_url(CITY_PAGE_URL)
        discovered_urls = [u for u in discover_atom_links(page_html) if "battleboard" not in u]
    except Exception:
        pass

    candidates = discovered_urls + CITY_ATOM_FALLBACKS
    entries = None
    last_err = None

    for url in candidates:
        try:
            xml_data = fetch_url(url)
            entries = parse_atom_entries(xml_data)
            if entries:
                break
        except Exception as e:
            last_err = e

    if not entries:
        err_msg = escape_conky(str(last_err)) if last_err else "No entries"
        lines.append(f"${{color5}}Weather Feed Error: {err_msg}${{color}}\n")
        return "\n".join(lines)

    shown = 0
    for item in entries:
        t_low = item["title"].lower()
        if any(k in t_low for k in ("current conditions", "forecast", "today", "tonight")):
            wrapped_t = "\n  ".join(textwrap.wrap(item["title"], WRAP_WIDTH))
            lines.append(f"${{color3}}• {escape_conky(wrapped_t)}${{color1}}")
            if item["summary"]:
                wrapped_s = "\n  ".join(textwrap.wrap(item["summary"][:280], WRAP_WIDTH))
                lines.append(f"${{color7}}  {escape_conky(wrapped_s)}${{color1}}")
            lines.append("")
            shown += 1
            if shown >= 3:
                break

    if shown == 0:
        first = entries[0]
        wrapped_t = "\n  ".join(textwrap.wrap(first["title"], WRAP_WIDTH))
        lines.append(f"${{color3}}• {escape_conky(wrapped_t)}${{color1}}")
        if first["summary"]:
            wrapped_s = "\n  ".join(textwrap.wrap(first["summary"][:280], WRAP_WIDTH))
            lines.append(f"${{color7}}  {escape_conky(wrapped_s)}${{color1}}")
        lines.append("")

    return "\n".join(lines)


def _parse_iso_to_pacific(ts_str):
    if not ts_str:
        return None
    dt = datetime.fromisoformat(ts_str.replace("Z", "+00:00"))
    if dt.tzinfo is None:
        dt = dt.replace(tzinfo=timezone.utc)
    return dt.astimezone(PACIFIC_TZ)


def get_tides_section():
    lines = ["${color1}VICTORIA HARBOUR TIDES ${hr 2}${color}\n"]
    try:
        stations_raw = fetch_url(
            f"{IWLS_BASE}/stations?code={VICTORIA_STATION_CODE}",
            accept="application/json",
        )
        stations = json.loads(stations_raw)
        if not stations:
            lines.append("${color5}Tides Error: Station 07120 not found${color}\n")
            return "\n".join(lines)

        station_id = stations[0].get("id")
        if not station_id:
            lines.append("${color5}Tides Error: Missing station ID${color}\n")
            return "\n".join(lines)

        now_utc = datetime.now(timezone.utc)
        start_utc = (now_utc - timedelta(hours=6)).strftime("%Y-%m-%dT%H:%M:%SZ")
        end_utc = (now_utc + timedelta(hours=36)).strftime("%Y-%m-%dT%H:%M:%SZ")

        hilo_raw = fetch_url(
            f"{IWLS_BASE}/stations/{station_id}/data"
            f"?time-series-code=wlp-hilo&from={start_utc}&to={end_utc}",
            accept="application/json",
        )
        rows = json.loads(hilo_raw) or []

        now_pt = now_utc.astimezone(PACIFIC_TZ)
        upcoming = []
        for r in rows:
            dt_pt = _parse_iso_to_pacific(r.get("eventDate"))
            val = r.get("value")
            if dt_pt is None or val is None or dt_pt < now_pt:
                continue
            height_m = float(val)
            height_ft = height_m * 3.28084
            upcoming.append((dt_pt, height_m, height_ft))

        upcoming.sort(key=lambda x: x[0])

        if len(upcoming) < 2:
            lines.append("${color3}• No upcoming high/low tide extremes found${color1}\n")
            return "\n".join(lines)

        next_high = None
        next_low = None
        for idx, (dt_pt, h_m, h_ft) in enumerate(upcoming):
            if idx + 1 < len(upcoming):
                tide_type = "HIGH TIDE" if h_m > upcoming[idx + 1][1] else "LOW TIDE"
            else:
                prev_m = upcoming[idx - 1][1]
                tide_type = "HIGH TIDE" if h_m > prev_m else "LOW TIDE"

            if tide_type == "HIGH TIDE" and next_high is None:
                next_high = (dt_pt, h_m, h_ft)
            elif tide_type == "LOW TIDE" and next_low is None:
                next_low = (dt_pt, h_m, h_ft)

            if next_high and next_low:
                break

        if next_high and next_low:
            if next_high[0] <= next_low[0]:
                ordered = [("Next High", next_high), ("Next Low", next_low)]
            else:
                ordered = [("Next Low", next_low), ("Next High", next_high)]

            for label, (dt_pt, h_m, h_ft) in ordered:
                day_prefix = "Today " if dt_pt.date() == now_pt.date() else (
                    "Tomorrow " if dt_pt.date() == (now_pt + timedelta(days=1)).date()
                    else dt_pt.strftime("%a ")
                )
                time_str = f"{day_prefix}{dt_pt.strftime('%I:%M %p').lstrip('0')}"
                lines.append(
                    f"${{color3}}• {label:<9} ${{color7}}{time_str:<17} "
                    f"${{color1}}{h_m:4.2f} m (${{color7}}{h_ft:4.1f} ft${{color1}})"
                )
        else:
            dt_pt, h_m, h_ft = upcoming[0]
            time_str = dt_pt.strftime("%a %I:%M %p").replace(" 0", " ")
            lines.append(
                f"${{color3}}• Next Tide: ${{color7}}{time_str} — "
                f"${{color1}}{h_m:4.2f} m ({h_ft:4.1f} ft)${{color1}}"
            )

        lines.append("")
    except Exception as e:
        lines.append(f"${{color5}}Tides Error: {escape_conky(str(e))}${{color}}\n")

    return "\n".join(lines)


if __name__ == "__main__":
    with ThreadPoolExecutor(max_workers=3) as pool:
        alerts_out, weather_out, tides_out = pool.map(
            lambda fn: fn(),
            [get_alerts_section, get_conditions_section, get_tides_section],
        )
    print(alerts_out)
    print(weather_out)
    print(tides_out)
