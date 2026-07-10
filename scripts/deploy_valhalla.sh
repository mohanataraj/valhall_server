#!/usr/bin/env bash

set -Eeuo pipefail

trap 'echo "❌ Deployment failed on line ${LINENO}"; exit 1' ERR

###############################################################################
# Project Paths & Arguments
###############################################################################

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="${SCRIPT_DIR}"

# Expect the country/region prefix as the first argument
if [[ $# -lt 1 ]]; then
    echo "❌ Error: Missing region prefix argument."
    echo "Usage: $0 <region-prefix> [timestamp]"
    echo "Example: $0 andorra-260703"
    exit 1
fi

REGION_PREFIX="$1"
# Use second argument for timestamp if provided, otherwise default to today
TIMESTAMP="${2:-$(date +%Y-%m-%d)}"
TARBALL_NAME="${REGION_PREFIX}-valhalla-runtime.tar.gz"

###############################################################################
# Load .env
###############################################################################

if [[ -f "${ROOT_DIR}/.env" ]]; then
    set -a
    source "${ROOT_DIR}/.env"
    set +a
else
    echo "❌ Missing .env file in ${ROOT_DIR}"
    exit 1
fi

###############################################################################
# Banner
###############################################################################

echo "========================================"
echo "Stage 08 - Deploy Valhalla from R2"
echo "========================================"
echo "Region Target : ${REGION_PREFIX}"
echo "Build Date    : ${TIMESTAMP}"
echo "Artifact File : ${TARBALL_NAME}"
echo "Target Host   : ${DEPLOY_SERVER_IP:-MISSING}"
echo "Target User   : ${DEPLOY_SERVER_USER:-root}"
echo

###############################################################################
# Validation Checks
###############################################################################

if [[ -z "${DEPLOY_SERVER_IP:-}" ]]; then
    echo "❌ DEPLOY_SERVER_IP is not defined in .env"
    exit 1
fi

if [[ -z "${R2_ACCESS_KEY_ID:-}" || -z "${R2_SECRET_ACCESS_KEY:-}" || -z "${R2_BUCKET:-}" || -z "${R2_ENDPOINT:-}" ]]; then
    echo "❌ Error: Missing mandatory R2 credentials in .env file."
    exit 1
fi

REMOTE_USER="${DEPLOY_SERVER_USER:-root}"
REMOTE_PORT="${DEPLOY_SERVER_PORT:-22}"

SSH_KEY_OPT=""
if [[ -n "${DEPLOY_SERVER_KEY:-}" ]]; then
    SSH_KEY_OPT="-i ${DEPLOY_SERVER_KEY}"
fi

###############################################################################
# Remote Deployment Execution via SSH
###############################################################################

echo "🚀 Connecting to remote server to execute pull-based deployment..."

# Note: We intentionally leave EOF unquoted here so that our local environment 
# variables ($R2_BUCKET, $TARBALL_NAME, etc.) expand seamlessly into the remote execution block.
ssh -p "${REMOTE_PORT}" ${SSH_KEY_OPT} "${REMOTE_USER}@${DEPLOY_SERVER_IP}" << EOF
set -e

echo "🐳 Checking Docker installation..."
if ! command -v docker >/dev/null 2>&1; then
    echo "📦 Docker not found. Installing..."
    apt-get update -y
    apt-get install -y docker.io
    systemctl enable docker
    systemctl start docker
else
    echo "✅ Docker is already installed."
fi

echo "📦 Checking rclone installation..."
if ! command -v rclone >/dev/null 2>&1; then
    echo "📦 rclone not found. Installing..."
    apt-get update -y
    apt-get install -y rclone
else
    echo "✅ rclone is already installed."
fi

echo "⚙️  Configuring ephemeral Cloudflare R2 connection profile..."
export RCLONE_CONFIG_R2REMOTE_TYPE="s3"
export RCLONE_CONFIG_R2REMOTE_PROVIDER="Cloudflare"
export RCLONE_CONFIG_R2REMOTE_ACCESS_KEY_ID="${R2_ACCESS_KEY_ID}"
export RCLONE_CONFIG_R2REMOTE_SECRET_ACCESS_KEY="${R2_SECRET_ACCESS_KEY}"
export RCLONE_CONFIG_R2REMOTE_ENDPOINT="${R2_ENDPOINT}"

echo "📥 Downloading artifact from Cloudflare R2..."
rclone copy "r2remote:${R2_BUCKET}/artifacts/${TIMESTAMP}/${TARBALL_NAME}" /root/ --progress

echo "📂 Extracting files to /root/data..."
mkdir -p /root/data
tar -xzf "/root/${TARBALL_NAME}" -C /root/data/

echo "📥 Pulling Valhalla Docker image..."
docker pull ghcr.io/valhalla/valhalla-scripted:latest

echo "🛑 Cleaning up previous containers (if running)..."
docker rm -f spotte-valhalla 2>/dev/null || true

echo "🚦 Spatially launching Valhalla routing container..."
docker run -d \
    --name spotte-valhalla \
    --restart unless-stopped \
    -p 8002:8002 \
    -v /root/data:/custom_files \
    -e serve_tiles=True \
    ghcr.io/valhalla/valhalla-scripted:latest

echo "🧹 Clearing downloaded archive payload to reclaim storage space..."
rm -f "/root/${TARBALL_NAME}"

EOF

###############################################################################
# Success
###############################################################################

echo
echo "========================================"
echo "✅ Valhalla successfully deployed to production!"
echo "========================================"
echo "Target Region : ${REGION_PREFIX}"
echo "Status Check  : http://${DEPLOY_SERVER_IP}:8002/status"
echo "========================================"
