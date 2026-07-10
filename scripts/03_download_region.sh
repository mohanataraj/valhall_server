#!/usr/bin/env bash

set -Eeuo pipefail

# Ensure at least one region is provided
if [ "$#" -eq 0 ]; then
    echo "❌ Error: No regions specified."
    echo "Usage: $0 region1 [region2 region3 ...]"
    echo "Example: $0 andorra monaco"
    echo "Example (other continents): $0 asia/india north-america/canada"
    exit 1
fi

PLANET_DIR="$(pwd)/data/planet"
mkdir -p "${PLANET_DIR}"

BASE_URL="https://download.geofabrik.de"

# Iterate through all arguments passed to the script
for REGION in "$@"; do
    # Default to Europe if no continent prefix is provided to match your old setup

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

    # Discover the actual redirected filename (e.g. andorra-260703.osm.pbf)
    FINAL_URL=$(curl -fsSLI -o /dev/null -w '%{url_effective}' \
        "${BASE_URL}/${FULL_REGION}-latest.osm.pbf")

    PBF_NAME=$(basename "$FINAL_URL")
    MD5_NAME="${PBF_NAME}.md5"

    echo "Resolved file: ${PBF_NAME}"

    aria2c \
        --continue=true \
        --always-resume=true \
        --auto-file-renaming=false \
        --file-allocation=none \
        -x8 \
        -s8 \
        --dir="${PLANET_DIR}" \
        --out="${PBF_NAME}" \
        "$FINAL_URL"

    echo
    echo "Downloading checksum..."

    # Appending .md5 directly to the resolved target URL is safer across subdirectories
    curl -fsSL \
        "${FINAL_URL}.md5" \
        -o "${PLANET_DIR}/${MD5_NAME}"

    echo
    echo "Verifying checksum..."

    # Using a subshell context () keeps directory changes isolated per loop iteration
    (
        cd "${PLANET_DIR}"
        md5sum -c "${MD5_NAME}"

        echo
        echo "Creating generic filename..."
        # ⚠️ NOTE: If passing multiple regions, this symlink gets overwritten 
        # on each iteration, leaving it pointing to the LAST region processed.
        ln -sf "${PBF_NAME}" map.osm.pbf
    )

    echo
    echo "========================================="
    echo "✅ ${REGION} verified successfully."
    echo "Actual file : ${PBF_NAME}"
    echo "========================================="
    echo
done
