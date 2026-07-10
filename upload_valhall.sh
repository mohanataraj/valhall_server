#!/bin/bash
set -e

###############################################################################
# Project Paths
###############################################################################

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="${SCRIPT_DIR}"
OUTPUT_DIR="${ROOT_DIR}/output"

###############################################################################
# Load .env File
###############################################################################

echo "📝 Loading environment variables from .env..."
if [[ -f "${ROOT_DIR}/.env" ]]; then
    set -a
    source "${ROOT_DIR}/.env"
    set +a
else
    echo "❌ Error: Missing .env file at ${ROOT_DIR}/.env"
    exit 1
fi

TIMESTAMP=$(date +%Y-%m-%d)

echo "☁️ Shipping artifacts to Cloudflare R2 via rclone..."

###############################################################################
# Dependencies & Verification
###############################################################################

# 1. Automatically install rclone if it is missing
if ! command -v rclone &> /dev/null; then
    echo "📦 rclone missing. Installing via apt..."
    sudo apt update && sudo apt install rclone -y
fi

# 2. Verify all custom R2 environment variables exist
if [[ -z "${R2_ACCOUNT_ID:-}" || -z "${R2_ACCESS_KEY_ID:-}" || -z "${R2_SECRET_ACCESS_KEY:-}" || -z "${R2_BUCKET:-}" || -z "${R2_ENDPOINT:-}" ]]; then
    echo "❌ Error: Missing mandatory R2 credentials in the loaded .env file."
    echo "Required: R2_ACCOUNT_ID, R2_ACCESS_KEY_ID, R2_SECRET_ACCESS_KEY, R2_BUCKET, R2_ENDPOINT"
    exit 1
fi

###############################################################################
# Ephemeral Rclone Configuration
###############################################################################

# 3. Inject configuration directly into the shell process environment using new keys
export RCLONE_CONFIG_R2REMOTE_TYPE="s3"
export RCLONE_CONFIG_R2REMOTE_PROVIDER="Cloudflare"
export RCLONE_CONFIG_R2REMOTE_ACCESS_KEY_ID="${R2_ACCESS_KEY_ID}"
export RCLONE_CONFIG_R2REMOTE_SECRET_ACCESS_KEY="${R2_SECRET_ACCESS_KEY}"
export RCLONE_CONFIG_R2REMOTE_ENDPOINT="${R2_ENDPOINT}"

###############################################################################
# Execute Sync
###############################################################################

echo "🔄 Synchronizing output artifacts to R2 bucket: ${R2_BUCKET}..."
rclone sync "$OUTPUT_DIR" "r2remote:${R2_BUCKET}/artifacts/${TIMESTAMP}/" \
    --progress \
    --fast-list

echo "🚀 Ship pipeline complete via rclone."
