#!/usr/bin/env python3
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, time
import sys
from zoneinfo import ZoneInfo
import yfinance as yf


def _esc(text):
    """Escape literal dollar signs so Conky execpi does not parse them as variables."""
    return str(text).replace("$", "$$") if text is not None else ""


def _market_session_now_et(now_et=None):
    """Determine U.S. equity session bucket for a given ET timestamp (handles Black Friday early close)."""
    now_et = now_et or datetime.now(ZoneInfo("America/New_York"))
    if now_et.weekday() >= 5:
        return "closed"

    t = now_et.time()
    is_black_friday = (
        now_et.month == 11
        and now_et.weekday() == 4
        and 23 <= now_et.day <= 29
    )
    regular_close = time(13, 0) if is_black_friday else time(16, 0)

    if time(4, 0) <= t < time(9, 30):
        return "pre"
    if time(9, 30) <= t < regular_close:
        return "regular"
    if regular_close <= t < time(20, 0):
        return "post"
    return "closed"


def get_latest_quote(symbol, session_mode=None):
    """Return (price, pct_change, session_label) where session_label identifies the quote type."""
    ticker = yf.Ticker(symbol)
    session_mode = session_mode or _market_session_now_et()

    info = {}
    try:
        info = ticker.info or {}
    except Exception:
        info = {}

    fi = {}
    try:
        fi = dict(ticker.fast_info)
    except Exception:
        fi = {}

    prev_close = (
        info.get("regularMarketPreviousClose")
        or info.get("previousClose")
        or fi.get("previousClose")
        or fi.get("regularMarketPreviousClose")
    )

    pre_px = info.get("preMarketPrice")
    post_px = info.get("postMarketPrice")
    reg_px = (
        info.get("regularMarketPrice")
        or info.get("currentPrice")
        or fi.get("lastPrice")
        or fi.get("regularMarketPrice")
    )

    last_price = None
    label = "Prev Close"

    if session_mode == "pre" and pre_px is not None:
        last_price, label = pre_px, "Pre-Market"
    elif session_mode == "regular" and reg_px is not None:
        last_price, label = reg_px, "Regular"
    elif session_mode == "post" and post_px is not None:
        last_price, label = post_px, "After-Hours"
    else:
        if pre_px is not None and session_mode == "pre":
            last_price, label = pre_px, "Pre-Market"
        elif reg_px is not None:
            last_price = reg_px
            label = "Regular" if session_mode == "regular" else "Prev Close"
        elif post_px is not None:
            last_price, label = post_px, "After-Hours"
        elif prev_close is not None:
            last_price, label = prev_close, "Prev Close"

    pct_change = None
    if last_price is not None and prev_close not in (None, 0):
        pct_change = ((float(last_price) - float(prev_close)) / float(prev_close)) * 100.0

    return last_price, pct_change, label


def _fetch_quotes_concurrently(tickers, max_workers=6):
    """Fetch latest quotes across tickers concurrently, preserving input order."""
    session_mode = _market_session_now_et()
    workers = min(max_workers, max(1, len(tickers)))

    with ThreadPoolExecutor(max_workers=workers) as executor:
        futures = {
            symbol: executor.submit(get_latest_quote, symbol, session_mode)
            for symbol in tickers
        }
        return {symbol: futures[symbol].result() for symbol in tickers}


def get_weekly_history(tickers, period="5d"):
    tickers = [t.upper() for t in tickers]

    with ThreadPoolExecutor(max_workers=2) as pool:
        hist_future = pool.submit(
            yf.download,
            tickers,
            period=period,
            interval="1d",
            group_by="ticker",
            auto_adjust=True,
            multi_level_index=True,
            progress=False,
        )
        quotes_future = pool.submit(_fetch_quotes_concurrently, tickers)

        try:
            data = hist_future.result()
        except Exception as e:
            print(f"${{color5}}Batch download error: {_esc(e)}${{color}}")
            data = None

        quotes_by_symbol = quotes_future.result()

    for symbol in tickers:
        sym_safe = _esc(symbol)
        print(f"\n${{color1}}=== {sym_safe} (Past {period}) ===${{color}}")

        try:
            if data is None or data.empty:
                print("${color5}No historical data returned.${color}")
            elif data.columns.nlevels > 1:
                top_level = data.columns.get_level_values(0)
                if symbol in top_level:
                    hist = data.xs(symbol, axis=1, level=0, drop_level=True).dropna(how="all")
                elif symbol in data.columns.get_level_values(1):
                    hist = data.xs(symbol, axis=1, level=1, drop_level=True).dropna(how="all")
                else:
                    print(f"${{color5}}Ticker '{sym_safe}' not found in batch response.${{color}}")
                    hist = None
            else:
                hist = data.copy().dropna(how="all")

            if hist is not None:
                if hist.empty:
                    print("${color5}No data returned.${color}")
                else:
                    print(
                        f"${{color2}}{'DATE':<12} {'OPEN':>10} {'HIGH':>10} {'LOW':>10} "
                        f"{'CLOSE':>10} {'CHG %':>8} {'VOLUME':>12}${{color}}"
                    )
                    print(f"${{color7}}{'-' * 78}${{color}}")

                    prev_close_in_hist = None
                    for date, row in hist.iterrows():
                        date_str = date.strftime("%Y-%m-%d")
                        open_px = float(row.get("Open", float("nan")))
                        high_px = float(row.get("High", float("nan")))
                        low_px = float(row.get("Low", float("nan")))
                        close_px = float(row.get("Close", float("nan")))
                        raw_vol = row.get("Volume", 0)
                        vol = int(raw_vol) if raw_vol == raw_vol else 0

                        if prev_close_in_hist not in (None, 0) and close_px == close_px:
                            chg_pct = ((close_px - prev_close_in_hist) / prev_close_in_hist) * 100.0
                            chg_color = "${color1}" if chg_pct >= 0 else "${color5}"
                            chg_str = f"{chg_color}{chg_pct:+7.2f}%"
                        else:
                            chg_str = f"${{color7}}{'N/A':>8}"

                        if close_px == close_px:
                            prev_close_in_hist = close_px

                        print(
                            f"${{color3}}{date_str:<12} "
                            f"${{color7}}{open_px:>10.2f} "
                            f"{high_px:>10.2f} "
                            f"{low_px:>10.2f} "
                            f"${{color3}}{close_px:>10.2f} "
                            f"{chg_str} "
                            f"${{color7}}{vol:>12,}${{color}}"
                        )

            latest_px, latest_chg, session_label = quotes_by_symbol.get(
                symbol, (None, None, "Prev Close")
            )
            if latest_px is not None:
                if latest_chg is not None:
                    chg_color = "${color1}" if latest_chg >= 0 else "${color5}"
                    chg_display = f" ({chg_color}{latest_chg:+.2f}%${{color3}})"
                else:
                    chg_display = ""
                print(
                    f"${{color1}}Latest Quote [{_esc(session_label)}]:${{color}} "
                    f"${{color3}}{float(latest_px):.2f}{chg_display}${{color}}"
                )
            else:
                print("${color5}Latest Quote: Unavailable${color}")

        except Exception as e:
            print(f"${{color5}}Error parsing {sym_safe}: {_esc(e)}${{color}}")


if __name__ == "__main__":
    symbols = sys.argv[1:] if len(sys.argv) > 1 else ["SPCX", "MSFT", "ANT", "NVDA", "^DJI", "^IXIC"]
    get_weekly_history(symbols)
