#!/usr/bin/env bash

set -Eeuo pipefail

trap 'echo "❌ Deployment failed on line ${LINENO}"; exit 1' ERR

###############################################################################
# Project Paths
###############################################################################

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="${SCRIPT_DIR}"
OUTPUT_DIR="${ROOT_DIR}/output"
ARTIFACT="${OUTPUT_DIR}/valhalla-runtime.tar.gz"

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
echo "Stage 08 - Deploy Valhalla Runtime"
echo "========================================"
echo "Project Root : ${ROOT_DIR}"
echo "Artifact     : ${ARTIFACT}"
echo "Target Host  : ${DEPLOY_SERVER_IP:-MISSING}"
echo "Target User  : ${DEPLOY_SERVER_USER:-root}"
echo

###############################################################################
# Checks
###############################################################################

if [[ ! -f "${ARTIFACT}" ]]; then
    echo "❌ Artifact not found: ${ARTIFACT}"
    echo "Please run the build and package stage first."
    exit 1
fi

if [[ -z "${DEPLOY_SERVER_IP:-}" ]]; then
    echo "❌ DEPLOY_SERVER_IP is not defined in .env"
    exit 1
fi

# Set defaults if not provided in .env
REMOTE_USER="${DEPLOY_SERVER_USER:-root}"
REMOTE_PORT="${DEPLOY_SERVER_PORT:-22}"

# Optional SSH Key handling
SSH_KEY_OPT=""
if [[ -n "${DEPLOY_SERVER_KEY:-}" ]]; then
    SSH_KEY_OPT="-i ${DEPLOY_SERVER_KEY}"
fi

###############################################################################
# 1. Upload Artifact
###############################################################################

echo "🚀 Uploading valhalla-runtime.tar.gz to ${REMOTE_USER}@${DEPLOY_SERVER_IP}..."

scp -P "${REMOTE_PORT}" ${SSH_KEY_OPT} "${ARTIFACT}" "${REMOTE_USER}@${DEPLOY_SERVER_IP}:/root/"

###############################################################################
# 2. Remote Execution (Extraction, Docker, Run)
###############################################################################

echo
echo "⚙️  Executing deployment commands on remote server..."

# We use a Here-Doc ('EOF') to run a block of commands on the remote server
ssh -p "${REMOTE_PORT}" ${SSH_KEY_OPT} "${REMOTE_USER}@${DEPLOY_SERVER_IP}" << 'EOF'
set -e

echo "📦 Setting up data directory and extracting files..."
mkdir -p /root/data

# Because we packaged with -C data/, the files are at the root of the tarball.
# We must extract them directly into /root/data.
tar -xzf /root/valhalla-runtime.tar.gz -C /root/data/

echo "🐳 Checking Docker installation..."
if ! command -v docker >/dev/null 2>&1; then
    echo "Docker not found. Installing..."
    apt-get update -y
    apt-get install -y docker.io
    systemctl enable docker
    systemctl start docker
else
    echo "Docker is already installed."
fi

echo "📥 Pulling Valhalla Docker image..."
docker pull ghcr.io/valhalla/valhalla-scripted:latest

echo "🛑 Cleaning up previous containers (if any)..."
docker rm -f spotte-valhalla 2>/dev/null || true

echo "🚦 Starting Valhalla service..."
docker run -d \
    --name spotte-valhalla \
    --restart unless-stopped \
    -p 8002:8002 \
    -v /root/data:/custom_files \
    -e serve_tiles=True \
    ghcr.io/valhalla/valhalla-scripted:latest

echo "🧹 Cleaning up uploaded tarball to save space..."
rm -f /root/valhalla-runtime.tar.gz

EOF

###############################################################################
# Success
###############################################################################

echo
echo "========================================"
echo "✅ Valhalla successfully deployed to production!"
echo "========================================"
echo "Test endpoint: http://${DEPLOY_SERVER_IP}:8002/status"
echo "========================================"
