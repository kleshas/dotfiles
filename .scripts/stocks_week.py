#!/usr/bin/env python3
import yfinance as yf
import sys

def get_weekly_history(tickers):
    tickers = [t.upper() for t in tickers]

    try:
        # Fetch all tickers in ONE single network request
        data = yf.download(tickers, period="7d", interval="1d", group_by="ticker", progress=False)
    except Exception as e:
        print(f"Batch download error: {e}")
        return

    for symbol in tickers:
        print(f"\n=== {symbol} (Past Week) ===")

        try:
            # Extract the individual ticker's dataframe from the batch result
            hist = data[symbol].dropna(how="all") if len(tickers) > 1 else data

            if hist.empty:
                print("No data returned.")
                continue

            print(f"{'DATE':<12} {'OPEN':>10} {'HIGH':>10} {'LOW':>10} {'CLOSE':>10} {'VOLUME':>12}")
            print("-" * 68)

            for date, row in hist.iterrows():
                date_str = date.strftime('%Y-%m-%d')
                print(f"{date_str:<12} {row['Open']:>10.2f} {row['High']:>10.2f} {row['Low']:>10.2f} {row['Close']:>10.2f} {int(row['Volume']):>12,}")

        except KeyError:
            print(f"Ticker '{symbol}' not found in batch response.")
        except Exception as e:
            print(f"Error parsing {symbol}: {e}")

if __name__ == "__main__":
    symbols = sys.argv[1:] if len(sys.argv) > 1 else ["SPCX", "MSFT", "AAPL", "NVDA"]
    get_weekly_history(symbols)
