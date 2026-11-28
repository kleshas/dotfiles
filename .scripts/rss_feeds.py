#!/usr/bin/env python3
import urllib.request
import xml.etree.ElementTree as ET
import textwrap
import html
import re
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone
from email.utils import parsedate_to_datetime

WRAP_WIDTH = 78
DESC_MAX_CHARS = 245

FEEDS = [
    ("BBC NEWS", "https://" + "feeds." + "bbci.co.uk" + "/news/rss.xml", 3),
    ("CBC BC NEWS", "https://" + "www." + "cbc.ca" + "/cmlink/rss-canada-britishcolumbia", 3),
    ("ARS TECHNICA", "https://" + "feeds." + "arstechnica.com" + "/arstechnica/index", 3),
    ("SCIENCEDAILY", "https://" + "www." + "sciencedaily.com" + "/rss/all.xml", 3),
]

def clean_text(raw):
    if not raw:
        return ""
    text = html.unescape(raw)
    text = re.sub(r"<[^>]+>", "", text)
    return " ".join(text.split())

def relative_time(pub_date_str):
    if not pub_date_str:
        return ""
    try:
        dt = parsedate_to_datetime(pub_date_str.strip())
        if dt.tzinfo is None:
            dt = dt.replace(tzinfo=timezone.utc)
        diff = int((datetime.now(timezone.utc) - dt).total_seconds())
        if diff < 60:
            return " [now]"
        elif diff < 3600:
            return f" [{diff // 60}m ago]"
        elif diff < 86400:
            return f" [{diff // 3600}h ago]"
        else:
            return f" [{diff // 86400}d ago]"
    except Exception:
        return ""

def fetch_feed(feed_info):
    section_title, url, limit = feed_info
    lines = [f"${{color1}}{section_title} ${{hr 2}}${{color}}\n"]
    req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
    try:
        with urllib.request.urlopen(req, timeout=10) as resp:
            root = ET.fromstring(resp.read())
        count = 0
        for item in root.findall("./channel/item"):
            title = clean_text(item.findtext("title"))
            if not title or title.lower() == "download now":
                continue
            age = relative_time(item.findtext("pubDate"))
            desc = clean_text(item.findtext("description"))

            if age:
                tag = age.strip()
                token = "\ue000" * len(tag)
                wrapped_title = "\n  ".join(textwrap.wrap(f"{title} {token}", WRAP_WIDTH))
                wrapped_title = wrapped_title.replace(token, f"${{color1}}{tag}${{color3}}")
            else:
                wrapped_title = "\n  ".join(textwrap.wrap(title, WRAP_WIDTH))
            lines.append(f"${{color3}}• {wrapped_title}${{color1}}")

            if desc and not desc.startswith("Article URL:"):
                short_desc = desc[:DESC_MAX_CHARS] + ("..." if len(desc) > DESC_MAX_CHARS else "")
                wrapped_desc = "\n  ".join(textwrap.wrap(short_desc, WRAP_WIDTH))
                lines.append(f"${{color7}}  {wrapped_desc}${{color1}}")

            lines.append("")
            count += 1
            if count >= limit:
                break
    except Exception as e:
        lines.append(f"${{color5}}Feed Error: {e}${{color}}\n")
    return "\n".join(lines)

if __name__ == "__main__":
    with ThreadPoolExecutor(max_workers=len(FEEDS)) as executor:
        results = list(executor.map(fetch_feed, FEEDS))
    print("\n".join(results))
