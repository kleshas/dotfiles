#!/usr/bin/env python3
import yfinance as yf
import sys

def get_prices(tickers):
    print(f"{'TICKER':<10} {'PRICE':>10} {'CURRENCY':<10}")
    print("-" * 32)

    for symbol in tickers:
        try:
            ticker = yf.Ticker(symbol)
            price = ticker.fast_info['last_price']
            currency = ticker.fast_info['currency']
            print(f"{symbol.upper():<10} {price:>10.2f} {currency:<10}")
        except Exception:
            print(f"{symbol.upper():<10} {'Error':>10}")

if __name__ == "__main__":
    # Default tickers if none are passed via command line
    symbols = sys.argv[1:] if len(sys.argv) > 1 else ["AAPL", "MSFT", "SHOP.TO"]
    get_prices(symbols)
