#!/usr/bin/env bash

set -Eeuo pipefail

# Centralized Logging Helpers
LOG_TIME() { date "+%Y-%m-%d %H:%M:%S"; }
log_stage() { echo -e "\n\033[1;35m======================================================================\033[0m\n\033[1;35m[%] $(LOG_TIME) -- STAGE: $1\033[0m\n\033[1;35m======================================================================\033[0m"; }
log_info() { echo -e "\033[1;34m[INFO]\033[0m  $(LOG_TIME) -- $1"; }
log_success() { echo -e "\033[1;32m[SUCCESS]\033[0m $(LOG_TIME) -- $1"; }
log_warn() { echo -e "\033[1;33m[WARN]\033[0m  $(LOG_TIME) -- $1"; }
log_error() { echo -e "\033[1;31m[ERROR]\033[0m $(LOG_TIME) -- $1" >&2; }

trap 'log_error "❌ Build pipeline failed unexpectedly on line ${LINENO}"; exit 1' ERR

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
log_info "Checking for environment configurations..."
if [[ -f "${ROOT_DIR}/.env" ]]; then
    set -a
    source "${ROOT_DIR}/.env"
    set +a
    log_success "Loaded environment variables from ${ROOT_DIR}/.env"
else
    log_warn "No .env file discovered at ${ROOT_DIR}/.env. Relying on system fallbacks."
fi

###############################################################################
# Banner
###############################################################################
echo "========================================"
echo "      Stage 06 - Build Valhalla"
echo "========================================"
echo "Project Root : ${ROOT_DIR}"
echo "Data Dir     : ${DATA_DIR}"
echo "Planet Dir   : ${PLANET_DIR}"
echo "Output Dir   : ${OUTPUT_DIR}"
echo "========================================"

###############################################################################
# Pre-Flight Checks & Validations
###############################################################################
log_stage "Pre-Flight Checks & Validations"

if [ "$#" -eq 0 ]; then
    log_warn "No country codes specified. Python GTFS downloads will be skipped."
else
    log_info "Target country arguments parsed directly from CLI execution: $*"
fi

log_info "Verifying Docker engine accessibility..."
if ! command -v docker >/dev/null 2>&1; then
    log_error "Docker is not installed or accessible in the current user path configuration."
    exit 1
fi
log_success "Docker client subsystem validation passed."

log_info "Validating source map directory availability..."
if [[ ! -d "${PLANET_DIR}" ]]; then
    log_error "Critical path missing: ${PLANET_DIR}"
    exit 1
fi
log_success "Planet map storage directory verified at: ${PLANET_DIR}"

###############################################################################
# Locate map automatically & Extract Region Prefix
###############################################################################
log_stage "Locating Target OpenStreetMap Data Extract"

log_info "Scanning ${PLANET_DIR} for valid *.osm.pbf data assets..."
INPUT_MAP=""

while IFS= read -r file; do
    filename="$(basename "$file")"
    case "$filename" in
        *.aria2|map.osm.pbf)
            log_info "Ignoring transport metadata/placeholder asset: ${filename}"
            ;;
        *)
            INPUT_MAP="$file"
            log_info "Identified prime regional extract asset target: ${filename}"
            break
            ;;
    esac
done < <(find "${PLANET_DIR}" -maxdepth 1 -type f -name "*.osm.pbf" | sort)

if [[ -z "${INPUT_MAP}" && -f "${PLANET_DIR}/map.osm.pbf" ]]; then
    log_warn "No explicit regional extract file discovered. Falling back to default baseline: map.osm.pbf"
    INPUT_MAP="${PLANET_DIR}/map.osm.pbf"
fi

if [[ -z "${INPUT_MAP}" ]]; then
    log_error "No valid layout maps matching target extension patterns (*.osm.pbf) could be resolved."
    ls -lah "${PLANET_DIR}"
    exit 1
fi

MAP_FILENAME=$(basename "${INPUT_MAP}")
REGION_PREFIX="${MAP_FILENAME%.osm.pbf}"

log_success "Active Source Map Asset : ${INPUT_MAP}"
log_success "Active Regional Prefix   : ${REGION_PREFIX}"

###############################################################################
# Prepare workspace & Ingest Raw Data Assets
###############################################################################
log_stage "Workspace Preparation & Data Feed Downloads"

log_info "Mapping primary input source layout to active container target path..."
cp -f "${INPUT_MAP}" "${VALHALLA_INPUT}"
log_success "Staged operating map filesystem target to: ${VALHALLA_INPUT}"

# 💡 CHANGED: Only run python environment and downloader if country codes are provided
if [ "$#" -gt 0 ]; then
    log_info "Activating Python virtual environment context..."
    source ~/venv/bin/activate
    log_success "Virtual environment activated successfully."

    log_info "Launching downloader system..."
    log_info "Passing explicit constraints to ingestion script: --countries $*"
    python3 "${ROOT_DIR}/scripts/04_downloads_all.py" --countries "$@"

    log_info "Deactivating Python virtual environment context..."
    deactivate
    log_success "Virtual environment teardown executed cleanly."
else
    log_warn "Continuing process without running GTFS downloader script."
fi

###############################################################################
# Extract & Inflate GTFS Data Feeds
###############################################################################
log_stage "GTFS Schedule Transit Data Decompression & Inflation"

if [[ -d "${GTFS_DIR}" ]]; then
    GTFS_COUNT=$(find "${GTFS_DIR}" -name "*.zip" | wc -l)
    log_info "Discovered downloaded compression packages count: ${GTFS_COUNT}"
    
    if [ "${GTFS_COUNT}" -gt 0 ]; then
        log_info "Beginning raw transit package deflation passes..."
        for zip_file in "${GTFS_DIR}"/*.zip; do
            [[ -e "$zip_file" ]] || continue
            
            folder_name=$(basename "$zip_file" .zip)
            target_extract_dir="${GTFS_DIR}/${folder_name}"
            
            log_info "Processing Archive Extraction: ${folder_name}.zip -> ${target_extract_dir}/"
            mkdir -p "$target_extract_dir"
            unzip -qo "$zip_file" -d "$target_extract_dir"
        done
        log_success "All downloaded GTFS packages successfully unpacked and structured."
    else
        log_warn "GTFS directory contains no zip files. Continuing with build process..."
    fi
else
    log_warn "Target GTFS directory does not exist or is empty: ${GTFS_DIR}. Proceeding anyway."
fi

###############################################################################
# Clean previous outputs (Deep Clean)
###############################################################################
log_stage "Executing Workspace Deep Clean Tasks"

log_info "Purging stale individual files from previous mapping runs..."
for target_file in valhalla_tiles.tar valhalla.json admins.sqlite timezones.sqlite file_hashes.txt manifest.jsonl.gz default_speeds.json; do
    if [[ -f "${DATA_DIR}/${target_file}" ]]; then
        log_info "Removing old engine asset file: ${DATA_DIR}/${target_file}"
        rm -f "${DATA_DIR}/${target_file}"
    fi
done

log_info "Purging stale working directories to protect cross-region boundaries..."
for target_dir in valhalla valhalla_tiles elevation elevation_data gtfs transit_tiles; do
    if [[ -d "${DATA_DIR}/${target_dir}" ]]; then
        log_info "Scrubbing temporary run directory tree: ${DATA_DIR}/${target_dir}"
        rm -rf "${DATA_DIR}/${target_dir}"
    fi
done

log_success "Workspace scrub operation complete. Environment state is now clean."

###############################################################################
# Pull image & Build Routing Graph
###############################################################################
log_stage "Fetching Infrastructure Images & Building Engine Tiles"

log_info "Synchronizing core build images with registry target: ${VALHALLA_IMAGE}..."
docker pull "${VALHALLA_IMAGE}"
log_success "Docker routing builder image pulled and current."

echo "======================================================================="
log_info "🚀 INITIATING STEP-BY-STEP MAP GRAPH BUILD GENERATION"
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

log_success "Valhalla core tile processing matrix run loop exited successfully."

###############################################################################
# Verify Outputs
###############################################################################
log_stage "Validating Compilation Run Structural Integrity"

required=(
    "valhalla_tiles.tar"
    "valhalla.json"
)

log_info "Auditing output target footprints for runtime infrastructure essentials..."
for file in "${required[@]}"; do
    if [[ ! -f "${DATA_DIR}/${file}" ]]; then
        log_error "Critical verification failure! Required engine asset not found: ${DATA_DIR}/${file}"
        exit 1
    fi
    log_info "Verified valid target structural file presence: ${file}"
done
log_success "All integrity validations passed successfully."

###############################################################################
# Success & Packaging
###############################################################################
log_stage "Bundling Release Execution Tarball"

TARBALL_NAME="${REGION_PREFIX}-valhalla-runtime.tar.gz"
log_info "Assembling structural packaging targets array..."
mkdir -p "${OUTPUT_DIR}"

PACKAGING_TARGETS=()
POSSIBLE_ARTIFACTS=("valhalla.json" "valhalla_tiles.tar" "admins.sqlite" "timezones.sqlite" "transit_tiles")

for artifact in "${POSSIBLE_ARTIFACTS[@]}"; do
    if [[ -e "${DATA_DIR}/${artifact}" ]]; then
        log_info "Including in deployment matrix package: ${artifact}"
        PACKAGING_TARGETS+=("${artifact}")
    else
        log_warn "Skipping packaging asset (not generated by this map config): ${artifact}"
    fi
done

log_info "Compressing structural assets into: ${OUTPUT_DIR}/${TARBALL_NAME}"
tar -czf "${OUTPUT_DIR}/${TARBALL_NAME}" -C "${DATA_DIR}" "${PACKAGING_TARGETS[@]}"

echo -e "\n=========================================================="
log_success "Valhalla matrix deployment packaging completed cleanly."
echo "=========================================================="
echo "Input Map Source : ${INPUT_MAP}"
echo "Output Tarball   : ${OUTPUT_DIR}/${TARBALL_NAME}"
echo "Included Blocks  : ${PACKAGING_TARGETS[*]}"
echo -e "==========================================================\n"
