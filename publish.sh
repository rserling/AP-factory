#!/usr/bin/env bash
set -euo pipefail

# --- Configuration (use Git Bash forward-slash paths, e.g., /c/Users/...) ---
DIR_A="/d/kbuilds/staging"
DIR_B="/d/othertrax"
DIR_C="/g/My Drive/othertrax"
DIR_D="/g/My Drive/kbuild/Ambiguous Productions"
FLAG_FILE="$DIR_A/.last_run.flag"

# Fail immediately if any configured directory is missing
for dir in "$DIR_A" "$DIR_B" "$DIR_C" "$DIR_D"; do
    if [[ ! -d "$dir" ]]; then
        echo "ERROR: Directory not found: $dir" >&2
        exit 1
    fi
done

# Capture timestamp at the START of the run
NEXT_FLAG=$(mktemp)
trap 'rm -f "$NEXT_FLAG"' EXIT

# Determine the current highest AP-#### number in DIR_D
shopt -s nullglob
max_num=0
for existing in "$DIR_D"/AP-[0-9][0-9][0-9][0-9]\ -\ *.mp4; do
    base=$(basename "$existing")
    num_str=${base:3:4}
    num=$((10#$num_str))
    if (( num > max_num )); then
        max_num=$num
    fi
done
shopt -u nullglob

# Build the find filter
find_args=("$DIR_A" -maxdepth 1 -type f -iname "*.mp4")
if [[ -f "$FLAG_FILE" ]]; then
    find_args+=(-newer "$FLAG_FILE")
fi

# Process matching files safely
while IFS= read -r -d '' file; do
    filename=$(basename "$file")
    
    # Check if DIR_D already has a file matching "AP-#### - <filename>"
    shopt -s nullglob
    matches=("$DIR_D"/AP-[0-9][0-9][0-9][0-9]" - ${filename}")
    shopt -u nullglob

    if (( ${#matches[@]} > 0 )); then
        # Reuse the existing filename/number and overwrite
        target_path="${matches[0]}"
        new_name=$(basename "$target_path")
        echo "Updating existing in D: $filename -> $new_name"
    else
        # No match found: increment sequence for a new file
        while :; do
            max_num=$((max_num + 1))
            printf -v next_id "AP-%04d" "$max_num"
            new_name="${next_id} - ${filename}"
            target_path="$DIR_D/$new_name"
            [[ ! -e "$target_path" ]] && break
        done
        echo "Creating new in D: $filename -> $new_name"
    fi

    # Force overwrite in B and C (-f), preserve timestamps (-p)
    cp -pf "$file" "$DIR_B/$filename"
    cp -pf "$file" "$DIR_C/$filename"

    # Move to D and overwrite if updating an existing entry (-f)
    mv -f "$file" "$target_path"

done < <(find "${find_args[@]}" -print0 | sort -z)

# Update the flag file to the timestamp captured at the start of this run
mv -f "$NEXT_FLAG" "$FLAG_FILE"
echo "Done."

