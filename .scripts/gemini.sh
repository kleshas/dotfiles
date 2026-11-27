bash
#!/usr/bin/env bash

TICKER="GOOGL"
API_KEY="YOUR_GEMINI_API_KEY"
CACHE="/tmp/conky_gemini_bash.txt"

# 1. Fetch Stock Price via curl
DATA=$(curl -s -A "Mozilla/5.0" "https://yahoo.com{TICKER}?interval=1d&range=2d")
PRICE=$(echo "$DATA" | jq -r '.chart.result[0].meta.regularMarketPrice')
PREV=$(echo "$DATA" | jq -r '.chart.result[0].meta.chartPreviousClose')

# Calculate change using awk
DIFF=$(awk "BEGIN {printf \"%.2f\", $PRICE - $PREV}")
PCT=$(awk "BEGIN {printf \"%.2f\", ($DIFF / $PREV) * 100}")

if (( $(echo "$DIFF >= 0" | bc -l) )); then
    COLOR='${color2}'
    SIGN="+"
else
    COLOR='${color3}'
    SIGN=""
fi

# 2. Refresh Gemini AI every 60 mins (3600s)
if [[ ! -f "$CACHE" ]] || (( $(date +%s) - $(stat -c %Y "$CACHE") > 3600 )); then
    PROMPT="${TICKER} is at \$${PRICE} (${SIGN}${PCT}%). Give a 10-word max market note. Plain text only."

    RESPONSE=$(curl -s -X POST \
      "https://googleapis.com{API_KEY}" \
      -H 'Content-Type: application/json' \
      -d "{\"contents\": [{\"parts\":[{\"text\": \"$PROMPT\"}]}]}")

    echo "$RESPONSE" | jq -r '.candidates[0].content.parts[0].text' | tr -d '\n' > "$CACHE"
fi

AI_TEXT=$(cat "$CACHE")

echo "\${color1}${TICKER}\${color}  \$${PRICE}  ${COLOR}${SIGN}${DIFF} (${SIGN}${PCT}%)\${color}"
echo "\${color4}AI:\${color} ${AI_TEXT}"
