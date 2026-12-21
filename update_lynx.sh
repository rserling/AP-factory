#!/usr/bin/env bash
set -euo pipefail

# --- Configuration ---
BASE_DIR="$HOME/google-drive/kbuild"
VIDEO_DIR="$BASE_DIR/Ambiguous Productions"
HTML_FILE="$BASE_DIR/lynx.html"
BACKUP_FILE="$BASE_DIR/lynx.html.bak"

# Optional: set manually (e.g., "my-gdrive") or leave blank to auto-detect
RCLONE_REMOTE_NAME=""

# Fail immediately if expected paths are missing or the mount dropped
if [[ ! -d "$VIDEO_DIR" ]]; then
    echo "CRITICAL ERROR: Video directory not found (is rclone mounted?): $VIDEO_DIR" >&2
    exit 1
fi

if [[ ! -f "$HTML_FILE" ]]; then
    echo "CRITICAL ERROR: HTML file not found: $HTML_FILE" >&2
    exit 1
fi

# Auto-detect the rclone remote name if not explicitly set above
if [[ -z "$RCLONE_REMOTE_NAME" ]]; then
    # First check active rclone mount arguments for the remote powering ~/google-drive
    RCLONE_REMOTE_NAME=$(ps -eo args | awk '/[r]clone mount/ {for(i=1;i<=NF;i++) if($i ~ /:$/) {sub(/:$/, "", $i); print $i; exit}}')
    
    # Fallback to the first remote in rclone listremotes if only one exists
    if [[ -z "$RCLONE_REMOTE_NAME" ]]; then
        mapfile -t remotes < <(rclone listremotes | sed 's/:$//')
        if (( ${#remotes[@]} == 1 )); then
            RCLONE_REMOTE_NAME="${remotes[0]}"
        else
            echo "CRITICAL ERROR: Could not auto-detect rclone remote. Set RCLONE_REMOTE_NAME in the script." >&2
            echo "Available remotes: ${remotes[*]:-none}" >&2
            exit 1
        fi
    fi
fi

RCLONE_REMOTE="${RCLONE_REMOTE_NAME}:kbuild/Ambiguous Productions"

# Find only AP-#### .mp4 files newer than lynx.html
new_files=()
while IFS= read -r -d '' file; do
    new_files+=("$(basename "$file")")
done < <(find "$VIDEO_DIR" -maxdepth 1 -type f -name "AP-[0-9][0-9][0-9][0-9] - *.mp4" -newer "$HTML_FILE" -print0 | sort -z)

if (( ${#new_files[@]} == 0 )); then
    echo "No new AP-#### files newer than lynx.html found."
    exit 0
fi

# Fetch the Google Drive File ID only for each matched new file
new_links=()
for filename in "${new_files[@]}"; do
    # Capture stdout and stderr separately so rclone errors are visible
    if ! file_id=$(rclone lsf --format "i" "$RCLONE_REMOTE/$filename"); then
        echo "CRITICAL ERROR: rclone failed querying '$RCLONE_REMOTE/$filename'" >&2
        exit 1
    fi

    # Trim any trailing whitespace/newlines
    file_id="${file_id//$'\r'/}"
    file_id="${file_id//$'\n'/}"

    if [[ -z "$file_id" ]]; then
        echo "WARNING: No Google Drive File ID returned for '$filename'. Skipping." >&2
        continue
    fi

    display_name="${filename%.mp4}"
	sub="drive.usercontent"
    domain="google.com"
    path="/download?id=${file_id}&export=download&confirm=t"
    url="https://${sub}.${domain}${path}"
    new_links+=("<br><a href=\"${url}\">${display_name}</a>")
    echo "Queued: $display_name ($file_id)"
done

if (( ${#new_links[@]} == 0 )); then
    echo "No files were ready to add. lynx.html was not modified." >&2
    exit 1
fi

tmp_html=$(mktemp)
trap 'rm -f "$tmp_html"' EXIT

# Append current lynx.html to lynx.html.bak
cat "$HTML_FILE" >> "$BACKUP_FILE"

# Rebuild lynx.html with new entries inserted before </body></html>
grep -vi '</body></html>' "$HTML_FILE" > "$tmp_html"
for link in "${new_links[@]}"; do
    printf '%s\n' "$link" >> "$tmp_html"
done
printf '</body></html>\n' >> "$tmp_html"

# Overwrite lynx.html in place (also updates its mtime for future -newer checks)
cat "$tmp_html" > "$HTML_FILE"
echo "Updated $HTML_FILE successfully."

