#!/bin/bash

# Face Groups Counter with flexible date ranges
# Usage: ./script.sh [days_back] or ./script.sh [start_date] [end_date]
# Examples: 
#   ./script.sh 1                    # Last 24 hours
#   ./script.sh 7                    # Last 7 days (runs for each day)
#   ./script.sh 2025-08-22           # Specific day (midnight to midnight)
#   ./script.sh 2025-08-22 2025-08-23 # Date range

TOKEN_FILE="TOKEN"

# Check if TOKEN file exists
if [[ ! -f "$TOKEN_FILE" ]]; then
    echo "Error: TOKEN file not found!"
    echo "Please create a TOKEN file with your authentication token."
    exit 1
fi

# Read token from file
TOKEN=$(cat "$TOKEN_FILE")

if [[ -z "$TOKEN" ]]; then
    echo "Error: TOKEN file is empty!"
    exit 1
fi

# Function to convert date to Unix timestamp in milliseconds (Brisbane time)
date_to_timestamp() {
    local date_str="$1"
    local time_suffix="$2"  # "00:00:00" for start, "23:59:59" for end
    
    # If no time suffix provided, default to start of day
    if [[ -z "$time_suffix" ]]; then
        time_suffix="00:00:00"
    fi
    
    # Set timezone to Brisbane (UTC+10)
    # Note: Brisbane doesn't observe daylight saving, so it's always UTC+10
    export TZ="Australia/Brisbane"
    
    # Convert to timestamp and multiply by 1000 for milliseconds
    local timestamp=$(date -d "$date_str $time_suffix" +%s)
    echo $((timestamp * 1000))
    
    # Reset timezone
    unset TZ
}

# Function to get date string from days back (Brisbane time)
get_date_from_days_back() {
    local days_back="$1"
    export TZ="Australia/Brisbane"
    local date_result=$(date -d "$days_back days ago" +%Y-%m-%d)
    unset TZ
    echo "$date_result"
}

# Function to make API call for a specific URL (handles pagination)
make_api_call() {
    local url="$1"
    
    curl -s "$url" \
      -H 'accept: application/json' \
      -H 'accept-language: en-AU,en;q=0.9,en-US;q=0.8' \
      -H 'cache-control: no-cache' \
      -b "TOKEN=$TOKEN" \
      -H 'dnt: 1' \
      -H 'pragma: no-cache' \
      -H 'priority: u=1, i' \
      -H 'sec-ch-ua: "Not;A=Brand";v="99", "Google Chrome";v="139", "Chromium";v="139"' \
      -H 'sec-ch-ua-mobile: ?0' \
      -H 'sec-ch-ua-platform: "Windows"' \
      -H 'sec-fetch-dest: empty' \
      -H 'sec-fetch-mode: cors' \
      -H 'sec-fetch-site: same-origin' \
      -H 'user-agent: Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/139.0.0.0 Safari/537.36' \
      -H 'x-csrf-token: 37d7d431-a6ac-4a7b-ad25-7a23c90c7af6' \
      --insecure
}

# Function to get total count across all pages for a specific date range
query_date_range() {
    local start_timestamp="$1"
    local end_timestamp="$2"
    local label="$3"
    
    echo "Querying $label..."
    # Display times in Brisbane timezone
    export TZ="Australia/Brisbane"
    echo "  Start: $(date -d @$((start_timestamp/1000)))"
    echo "  End:   $(date -d @$((end_timestamp/1000)))"
    unset TZ
    
    local total_count=0
    local page=1
    local next_url="https://192.168.1.1/proxy/protect/api/recognition/face/groups?end=$end_timestamp&start=$start_timestamp&pageSize=400"
    
    while [[ -n "$next_url" ]]; do
        echo "  Fetching page $page..."
        local result=$(make_api_call "$next_url")
        
        if [[ $? -ne 0 ]]; then
            echo "  Error: Failed to make API request for page $page"
            return 1
        fi
        
        local page_count=$(echo "$result" | jq -r '.groups | length' 2>/dev/null)
        
        if [[ "$page_count" == "null" || -z "$page_count" ]]; then
            echo "  Error: Invalid response or no groups field on page $page"
            echo "  Response: $result" | head -c 200
            return 1
        fi
        
        total_count=$((total_count + page_count))
        echo "    Page $page: $page_count groups (running total: $total_count)"
        
        # Check for next page
        local next_link=$(echo "$result" | jq -r '.links.next // empty' 2>/dev/null)
        if [[ -n "$next_link" ]]; then
            # Fix the URL path - API returns relative path without the proxy prefix
            if [[ "$next_link" == /recognition/* ]]; then
                next_url="https://192.168.1.1/proxy/protect/api$next_link"
            else
                next_url="https://192.168.1.1$next_link"
            fi
            page=$((page + 1))
        else
            next_url=""
        fi
    done
    
    echo "  Total groups found: $total_count"
    echo ""
    return 0
}

# Main logic
main() {
    echo "=== Face Groups Counter (Brisbane Time) ==="
    echo "Using token from $TOKEN_FILE"
    echo ""
    
    # Check if jq is installed
    if ! command -v jq &> /dev/null; then
        echo "Error: jq is required but not installed."
        echo "Install it with: sudo apt install jq  (or brew install jq on macOS)"
        exit 1
    fi
    
    # Parse arguments
    if [[ $# -eq 0 ]]; then
        # Default: last 24 hours (Brisbane time)
        echo "No arguments provided. Using last 24 hours (Brisbane time)."
        export TZ="Australia/Brisbane"
        local end_timestamp=$(date +%s)000
        local start_timestamp=$((end_timestamp - 86400000))  # 24 hours ago
        unset TZ
        query_date_range "$start_timestamp" "$end_timestamp" "Last 24 Hours"
        
    elif [[ $# -eq 1 ]]; then
        local arg="$1"
        
        # Check if argument is a number (days back) or a date
        if [[ "$arg" =~ ^[0-9]+$ ]]; then
            # It's a number - treat as days back
            local days_back="$arg"
            echo "Querying last $days_back day(s) (Brisbane time)..."
            echo ""
            
            for ((i=days_back-1; i>=0; i--)); do
                local target_date=$(get_date_from_days_back $i)
                local start_ts=$(date_to_timestamp "$target_date" "00:00:00")
                local end_ts=$(date_to_timestamp "$target_date" "23:59:59")
                query_date_range "$start_ts" "$end_ts" "$target_date"
            done
        else
            # It's a date - query that specific day
            local start_ts=$(date_to_timestamp "$arg" "00:00:00")
            local end_ts=$(date_to_timestamp "$arg" "23:59:59")
            query_date_range "$start_ts" "$end_ts" "$arg"
        fi
        
    elif [[ $# -eq 2 ]]; then
        # Date range: start_date end_date
        local start_date="$1"
        local end_date="$2"
        local start_ts=$(date_to_timestamp "$start_date" "00:00:00")
        local end_ts=$(date_to_timestamp "$end_date" "23:59:59")
        query_date_range "$start_ts" "$end_ts" "$start_date to $end_date"
        
    else
        echo "Usage:"
        echo "  $0                    # Last 24 hours"
        echo "  $0 <days_back>        # Last N days (shows each day)"
        echo "  $0 <date>             # Specific day (YYYY-MM-DD)"
        echo "  $0 <start> <end>      # Date range (YYYY-MM-DD YYYY-MM-DD)"
        echo ""
        echo "Examples:"
        echo "  $0 1                  # Last 24 hours"
        echo "  $0 7                  # Last 7 days"
        echo "  $0 2025-08-22         # August 22, 2025"
        echo "  $0 2025-08-20 2025-08-22  # Aug 20-22, 2025"
        exit 1
    fi
}

# Run main function
main "$@"