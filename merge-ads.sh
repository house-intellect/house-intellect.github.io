#!/bin/bash

set -e  # Exit on error

# Configuration
STATIC_DIR="static"
OUTPUT_FILE="$STATIC_DIR/app-ads.txt"
TEMP_DIR="temp_ads"

# Local Sources (Already in your repo)
APPODEAL_LOCAL="$STATIC_DIR/app_ads_txt.txt"
YANDEX_LOCAL="$STATIC_DIR/app-ads ya ru.txt"

# Personal Yandex diff (Jugaad, Jan 2027): the real Yandex app-ads.txt sits
# behind the Yandex Ads personal account (auth-banned, no token for GitHub
# runners), so we cannot fetch it nightly. The troubleshooting page at
# partner.yandex.ru hands us the missing lines instead; they are stored in
# this file and appended below, creating our own complete Yandex section.
YANDEX_PATCH_LOCAL="$STATIC_DIR/app-ads-yandex-patch.txt"

# Personal CAS file (per CAS techsupport, Dec 2026): contains the full CAS list
# plus the app-specific line missing from the generic cas.ai/app-ads.txt
CAS_URL="https://vc88dd262.cas-apps.com/app-ads.txt"

# Create temp directory
mkdir -p "$TEMP_DIR"

echo "Fetching Clever Ads Solutions (CAS)..."
if curl -s -L --max-time 30 --retry 3 "$CAS_URL" > "$TEMP_DIR/cas.txt"; then
    echo "✓ CAS fetched successfully"
else
    echo "⚠ Failed to fetch CAS, using empty fallback"
    echo "" > "$TEMP_DIR/cas.txt"
fi

# Validation: Ensure the CAS file is actual content and not HTML error page
if [ -s "$TEMP_DIR/cas.txt" ] && (grep -qi "<!doctype\|<html\|<body" "$TEMP_DIR/cas.txt" || [ "$(wc -c < "$TEMP_DIR/cas.txt")" -lt 10 ]); then
    echo "⚠ CAS returned HTML or invalid content. Using empty fallback."
    echo "" > "$TEMP_DIR/cas.txt"
fi

# CAS checker (Dec 2026) requires this line; the personal CAS file normally
# includes it. Safeguard: append it if the remote file ever drops it again.
CAS_REQUIRED_LINE="cas.ai, c88dd262-202d-4be0-8b35-2af53a9eb6bf, DIRECT"
if ! grep -qF "$CAS_REQUIRED_LINE" "$TEMP_DIR/cas.txt"; then
    echo "⚠ Required CAS line missing from remote file; appending manually"
    echo "$CAS_REQUIRED_LINE" >> "$TEMP_DIR/cas.txt"
fi

# Function to ensure file ends with newline
ensure_newline() {
    local file="$1"
    if [ -s "$file" ] && [ "$(tail -c 1 "$file" | wc -l)" -eq 0 ]; then
        echo "" >> "$file"
    fi
}

# Ensure all source files end with newline before combining
ensure_newline "$TEMP_DIR/cas.txt"
if [ -f "$APPODEAL_LOCAL" ] && [ -s "$APPODEAL_LOCAL" ]; then
    ensure_newline "$APPODEAL_LOCAL"
fi
if [ -f "$YANDEX_LOCAL" ] && [ -s "$YANDEX_LOCAL" ]; then
    ensure_newline "$YANDEX_LOCAL"
fi

# Build the effective Yandex section: base file + any patch lines it lacks.
# Idempotent: a line already present (exact match) is not appended again, so
# re-running the script or re-pasting a diff never duplicates entries.
YANDEX_EFFECTIVE="$TEMP_DIR/yandex.txt"
: > "$YANDEX_EFFECTIVE"
if [ -f "$YANDEX_LOCAL" ] && [ -s "$YANDEX_LOCAL" ]; then
    cat "$YANDEX_LOCAL" >> "$YANDEX_EFFECTIVE"
fi
if [ -f "$YANDEX_PATCH_LOCAL" ] && [ -s "$YANDEX_PATCH_LOCAL" ]; then
    echo "Applying Yandex patch lines..."
    PATCH_ADDED=0
    while IFS= read -r line || [ -n "$line" ]; do
        # Skip comments and blank lines
        case "$line" in ''|\#*) continue ;; esac
        if ! grep -qFx -- "$line" "$YANDEX_EFFECTIVE"; then
            echo "  + adding missing Yandex line: $line"
            echo "$line" >> "$YANDEX_EFFECTIVE"
            PATCH_ADDED=$((PATCH_ADDED + 1))
        fi
    done < "$YANDEX_PATCH_LOCAL"
    echo "  Yandex patch lines added: $PATCH_ADDED"
fi
ensure_newline "$YANDEX_EFFECTIVE"

# Combine all sources WITHOUT any normalization - preserve exactly as they are
echo "Merging sources..."
{
    echo "# Consolidated app-ads.txt"
    echo "# Last Updated: $(date -u +'%Y-%m-%d %H:%M:%S UTC')"
    echo "# Generated from: CAS, Appodeal, Yandex"
    echo "# NOTE: Content from each provider is preserved exactly as-is without any modifications"
    echo ""
    
    if [ -s "$TEMP_DIR/cas.txt" ]; then
        echo "# ========== CAS (Clever Ads Solutions) =========="
        cat "$TEMP_DIR/cas.txt"
    fi
    
    if [ -f "$APPODEAL_LOCAL" ] && [ -s "$APPODEAL_LOCAL" ]; then
        echo "# ========== Appodeal =========="
        cat "$APPODEAL_LOCAL"
    fi
    
    if [ -s "$YANDEX_EFFECTIVE" ]; then
        echo "# ========== Yandex =========="
        cat "$YANDEX_EFFECTIVE"
    fi
} > "$TEMP_DIR/combined.txt"

# Statistics must count the combined content (previous version grepped a
# combined.txt that was never created, so the count was always 0)
ENTRY_COUNT=$(grep -vc "^#\|^[[:space:]]*$" "$TEMP_DIR/combined.txt" 2>/dev/null || echo 0)

{
    cat "$TEMP_DIR/combined.txt"
    echo ""
    echo "# ========== Statistics =========="
    echo "# Total entries: $ENTRY_COUNT"
    echo "# Generated: $(date -u +'%Y-%m-%d %H:%M:%S UTC')"
} > "$OUTPUT_FILE"

# Ensure file ends with newline
ensure_newline "$OUTPUT_FILE"

# Cleanup temp files
rm -rf "$TEMP_DIR"

echo ""
echo "✓ Done! Merged file created with all provider content preserved as-is"
echo "  File size: $(du -h "$OUTPUT_FILE" | cut -f1)"
