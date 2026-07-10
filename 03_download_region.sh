#!/usr/bin/env bash

set -Eeuo pipefail

# Ensure at least one region is provided
if [ "$#" -eq 0 ]; then
    echo "❌ Error: No regions specified."
    echo "Usage: $0 region1 [region2 region3 ...]"
    exit 1
fi

PLANET_DIR="$(pwd)/data/planet"
mkdir -p "${PLANET_DIR}"

BASE_URL="https://download.geofabrik.de"

for REGION in "$@"; do
    case "$REGION" in
    africa|antarctica|asia|australia-oceania|central-america|europe|north-america|south-america)
        FULL_REGION="$REGION"
        ;;
    */*)
        FULL_REGION="$REGION"
        ;;
    *)
        FULL_REGION="europe/$REGION"
        ;;
    esac

    echo "========================================="
    echo "Downloading ${FULL_REGION} extract"
    echo "========================================="

    DOWNLOAD_URL="${BASE_URL}/${FULL_REGION}-latest.osm.pbf"
    TEMP_PBF_NAME="$(basename "${FULL_REGION}")-latest.osm.pbf"
    TEMP_MD5_NAME="${TEMP_PBF_NAME}.md5"

    # Trap for cleanup on interrupt: remove partial MD5, keep PBF for resume support
    cleanup_on_interrupt() {
        echo -e "\n⚠️ Interrupted. Cleaning up temporary checksums..."
        rm -f "${PLANET_DIR}/${TEMP_MD5_NAME}"
        exit 1
    }
    trap cleanup_on_interrupt INT TERM

    aria2c \
        --continue=true \
        --always-resume=true \
        --auto-file-renaming=false \
        --file-allocation=none \
        --summary-interval=1 \
        -x8 \
        -s8 \
        --dir="${PLANET_DIR}" \
        --out="${TEMP_PBF_NAME}" \
        "${DOWNLOAD_URL}"

    curl -fSL -# \
        "${DOWNLOAD_URL}.md5" \
        -o "${PLANET_DIR}/${TEMP_MD5_NAME}"

    if [[ ! -s "${PLANET_DIR}/${TEMP_MD5_NAME}" ]]; then
        echo "❌ Failed to download or verify checksum file for ${REGION}."
        exit 1
    fi

    # Robust parsing: awk handles arbitrary whitespace automatically
    EXPECTED_HASH=$(awk '{print $1}' "${PLANET_DIR}/${TEMP_MD5_NAME}")
    EXPECTED_FILENAME=$(
        awk '{print $NF}' "${PLANET_DIR}/${TEMP_MD5_NAME}" | 
        sed 's/^\*//' | 
        tr -d '\r'
    )

    if [[ -z "${EXPECTED_HASH}" || -z "${EXPECTED_FILENAME}" ]]; then
        echo "❌ Invalid checksum file: ${TEMP_MD5_NAME}"
        exit 1
    fi

    echo "Verifying integrity before renaming..."
    (
        cd "${PLANET_DIR}"
        
        VERIFY_FILE="$(mktemp ./verify.XXXXXX.md5)"
        trap 'rm -f "$VERIFY_FILE"' EXIT
        
        # Use printf for predictable output
        printf "%s  %s\n" "${EXPECTED_HASH}" "${TEMP_PBF_NAME}" > "$VERIFY_FILE"
        
        if ! md5sum -c "$VERIFY_FILE"; then
            echo "❌ MD5 verification failed for ${TEMP_PBF_NAME}!"
            exit 1
        fi
        
        # Cleanup: Remove old files only AFTER successful verification
        find . -maxdepth 1 -type f -name "$(basename "${FULL_REGION}")-*.osm.pbf" \
            ! -name "${TEMP_PBF_NAME}" ! -name "${EXPECTED_FILENAME}" -delete
        
        find . -maxdepth 1 -type f -name "$(basename "${FULL_REGION}")-*.osm.pbf.md5" \
            ! -name "${TEMP_MD5_NAME}" ! -name "${EXPECTED_FILENAME}.md5" -delete

        # Success: Perform atomic-like renames
        [[ "${TEMP_PBF_NAME}" != "${EXPECTED_FILENAME}" ]] && mv -f "${TEMP_PBF_NAME}" "${EXPECTED_FILENAME}"
        [[ "${TEMP_MD5_NAME}" != "${EXPECTED_FILENAME}.md5" ]] && mv -f "${TEMP_MD5_NAME}" "${EXPECTED_FILENAME}.md5"
        
        rm -f "$VERIFY_FILE"
        trap - EXIT
        
        echo "✅ MD5 verified and files updated."
        
        echo "Creating generic filename..."
        ln -sfn "${EXPECTED_FILENAME}" map.osm.pbf
    )

    # Disable the interrupt trap for the next iteration
    trap - INT TERM

    echo
    echo "========================================="
    echo "✅ ${REGION} verified successfully."
    echo "Final artifact: data/planet/${EXPECTED_FILENAME}"
    echo "========================================="
    echo
done
