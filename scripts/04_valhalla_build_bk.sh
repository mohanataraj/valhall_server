#!/usr/bin/env bash

set -Eeuo pipefail

trap 'echo "❌ Stage 06 failed on line ${LINENO}"; exit 1' ERR

###############################################################################
# Project Paths
###############################################################################

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="${SCRIPT_DIR}"
OUTPUT_DIR="${ROOT_DIR}/output"
DATA_DIR="${ROOT_DIR}/data"
PLANET_DIR="${DATA_DIR}/planet"
GTFS_DIR="${DATA_DIR}/gtfs_feeds"
ARCHIVE_DIR="${DATA_DIR}/gtfs_archive"

VALHALLA_IMAGE="${VALHALLA_IMAGE:-ghcr.io/valhalla/valhalla-scripted:latest}"
VALHALLA_INPUT="${DATA_DIR}/file.osm.pbf"

###############################################################################
# Load .env
###############################################################################

if [[ -f "${ROOT_DIR}/.env" ]]; then
    set -a
    source "${ROOT_DIR}/.env"
    set +a
fi

###############################################################################
# Banner
###############################################################################

echo "========================================"
echo "Stage 06 - Build Valhalla"
echo "========================================"
echo "Project Root : ${ROOT_DIR}"
echo "Data Dir     : ${DATA_DIR}"
echo "Planet Dir   : ${PLANET_DIR}"
echo "Output Dir   : ${OUTPUT_DIR}"
echo

###############################################################################
# Pre-Flight Checks & Validations
###############################################################################

# Ensure at least one country code is provided before doing heavy work
if [ "$#" -eq 0 ]; then
    echo "INFO: No country codes specified."
    echo "Usage: $0 country_code1 [country_code2 ...]"
    echo "Example: $0 IN AD"
fi

if ! command -v docker >/dev/null 2>&1; then
    echo "❌ Docker is not installed."
    exit 1
fi

if [[ ! -d "${PLANET_DIR}" ]]; then
    echo "❌ Missing directory: ${PLANET_DIR}"
    exit 1
fi

###############################################################################
# Locate map automatically & Extract Region Prefix
###############################################################################

echo "Searching for OSM extract..."

INPUT_MAP=""

# Find valid osm.pbf files, ignoring aria2 downloads and generic "map.osm.pbf" if possible
while IFS= read -r file; do
    filename="$(basename "$file")"
    case "$filename" in
        *.aria2|map.osm.pbf)
            # Skip download locks and generic map placeholders
            ;;
        *)
            INPUT_MAP="$file"
            break
            ;;
    esac
done < <(find "${PLANET_DIR}" -maxdepth 1 -type f -name "*.osm.pbf" | sort)

# Fallback to map.osm.pbf if no specific country file is found
if [[ -z "${INPUT_MAP}" && -f "${PLANET_DIR}/map.osm.pbf" ]]; then
    INPUT_MAP="${PLANET_DIR}/map.osm.pbf"
fi

if [[ -z "${INPUT_MAP}" ]]; then
    echo
    echo "❌ No valid .osm.pbf map found."
    ls -lah "${PLANET_DIR}"
    exit 1
fi

# Extract the base prefix name (e.g., extracts "andorra-260703" from "andorra-260703.osm.pbf")
MAP_FILENAME=$(basename "${INPUT_MAP}")
REGION_PREFIX="${MAP_FILENAME%.osm.pbf}"

echo "Using Map     : ${INPUT_MAP}"
echo "Region Prefix: ${REGION_PREFIX}"

###############################################################################
# Prepare workspace & Ingest Raw Data Assets
###############################################################################

echo
echo "Preparing Valhalla workspace..."
cp -f "${INPUT_MAP}" "${VALHALLA_INPUT}"

# Activate Virtual Environment, Run Downloads script, and Deactivate
echo "🔄 Activating Python virtual environment..."
source ~/venv/bin/activate

echo "📥 Running GTFS and dependency download script..."

if [ "$#" -gt 0 ]; then
    echo "Countries: $*"
    python3 "${ROOT_DIR}/scripts/04_downloads_all.py" --countries "$@"
else
    echo "No country codes supplied. Downloading all data for the detected map."
    python3 "${ROOT_DIR}/scripts/04_downloads_all.py"
fi

echo "🔄 Deactivating Python virtual environment..."
deactivate

###############################################################################
# Extract & Inflate GTFS Data Feeds (CRITICAL: Must run BEFORE pruning)
###############################################################################

echo
if [[ -d "${GTFS_DIR}" ]]; then
    GTFS_COUNT=$(find "${GTFS_DIR}" -name "*.zip" | wc -l)
    echo "GTFS feeds downloaded: ${GTFS_COUNT}"
    
    if [ "${GTFS_COUNT}" -gt 0 ]; then
        echo "📦 Extracting zip files into target directories..."
        
        for zip_file in "${GTFS_DIR}"/*.zip; do
            # Safeguard in case no zip files actually match the glob
            [[ -e "$zip_file" ]] || continue
            
            # Extract folder name (e.g., "/path/mdb-921.zip" -> "mdb-921")
            folder_name=$(basename "$zip_file" .zip)
            target_extract_dir="${GTFS_DIR}/${folder_name}"
            
            echo "➡️ Inflating ${folder_name}.zip into ${target_extract_dir}/"
            mkdir -p "$target_extract_dir"
            
            # -q = quiet mode, -o = overwrite existing files without prompting
            unzip -qo "$zip_file" -d "$target_extract_dir"
        done
        echo "✅ All GTFS feeds extracted successfully."
    fi
else
    echo "❌ No GTFS directory found."
    exit 1
fi


###############################################################################
# Clean previous outputs (Deep Clean)
###############################################################################

echo
echo "Performing deep clean of previous regional build artifacts..."

# Remove previous output files
rm -f \
    "${DATA_DIR}/valhalla_tiles.tar" \
    "${DATA_DIR}/valhalla.json" \
    "${DATA_DIR}/admins.sqlite" \
    "${DATA_DIR}/timezones.sqlite" \
    "${DATA_DIR}/file_hashes.txt" \
    "${DATA_DIR}/manifest.jsonl.gz" \
    "${DATA_DIR}/default_speeds.json"

# Remove generated workspace folders to prevent cross-country data leakage
rm -rf \
    "${DATA_DIR}/valhalla" \
    "${DATA_DIR}/valhalla_tiles" \
    "${DATA_DIR}/elevation" \
    "${DATA_DIR}/elevation_data" \
    "${DATA_DIR}/gtfs" \
    "${DATA_DIR}/transit_tiles"

echo "🧹 Workspace clean complete."

###############################################################################
# Pull image & Build Routing Graph
###############################################################################

echo
echo "Pulling Valhalla Docker image..."
docker pull "${VALHALLA_IMAGE}"

echo
echo "Building routing graph..."
echo "ℹ️ serve_tiles=False is set, container will exit automatically when done."

echo "======================================================================="
echo "🚀 RUNNING MANUAL STEP-BY-STEP BUILD (Bypassing Issue #5276 Wrapper)"
echo "======================================================================="

docker run --rm \
    --name spotte-valhalla-builder \
    --cpuset-cpus="0-3" \
    -v "${DATA_DIR}:/custom_files" \
    -v "${GTFS_DIR}:/gtfs_feeds:ro" \
    -e build_elevation=True \
    -e build_admins=True \
    -e build_time_zones=True \
    -e build_transit=False \
    -e build_tar=True \
    -e force_rebuild=True \
    -e serve_tiles=False \
    "${VALHALLA_IMAGE}"


###############################################################################
# Verify Outputs
###############################################################################

echo
echo "Verifying outputs..."

required=(
    "valhalla_tiles.tar"
    "valhalla.json"
)

for file in "${required[@]}"; do
    if [[ ! -f "${DATA_DIR}/${file}" ]]; then
        echo "❌ Missing required artifact: ${file}"
        exit 1
    fi
done

###############################################################################
# Success & Packaging
###############################################################################

TARBALL_NAME="${REGION_PREFIX}-valhalla-runtime.tar.gz"

echo
echo "Packaging artifacts into ${TARBALL_NAME}..."
mkdir -p "${OUTPUT_DIR}"

# Safely harvest only the files that were successfully generated
PACKAGING_TARGETS=()
POSSIBLE_ARTIFACTS=("valhalla.json" "valhalla_tiles.tar" "admins.sqlite" "timezones.sqlite" "transit_tiles")

for artifact in "${POSSIBLE_ARTIFACTS[@]}"; do
    if [[ -e "${DATA_DIR}/${artifact}" ]]; then
        PACKAGING_TARGETS+=("${artifact}")
    fi
done

# Archive includes only verified valid targets out of the data folder
tar -czf "${OUTPUT_DIR}/${TARBALL_NAME}" -C "${DATA_DIR}" "${PACKAGING_TARGETS[@]}"

echo "========================================"
echo "✅ Valhalla packaging completed successfully"
echo "========================================"
echo "Input Map : ${INPUT_MAP}"
echo "Artifact  : ${OUTPUT_DIR}/${TARBALL_NAME}"
echo "Components: ${PACKAGING_TARGETS[*]}"
echo "========================================"
