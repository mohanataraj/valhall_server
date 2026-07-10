#!/usr/bin/env bash

set -Eeuo pipefail

trap 'echo "❌ Install failed on line $LINENO"; exit 1' ERR

echo "=================================================="
echo "🚀 Spotte Valhalla Builder - Environment Setup"
echo "=================================================="

echo ""
echo "📦 Updating package index..."
sudo apt-get update -y

echo ""
echo "📦 Installing system dependencies..."

sudo apt-get install -y \
    curl \
    ca-certificates \
    gnupg \
    lsb-release \
    software-properties-common \
    python3 \
    python3-pip \
    python3-venv \
    aria2 \
    jq \
    git \
    unzip \
    pigz \
    zstd \
    pv \
    parallel \
    build-essential

#########################################################
# Docker
#########################################################

if ! command -v docker >/dev/null 2>&1; then

    echo ""
    echo "🐳 Installing Docker..."

    sudo install -m 0755 -d /etc/apt/keyrings

    curl -fsSL https://download.docker.com/linux/ubuntu/gpg \
        | sudo gpg --dearmor \
        -o /etc/apt/keyrings/docker.gpg

    sudo chmod a+r /etc/apt/keyrings/docker.gpg

    echo \
"deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] \
https://download.docker.com/linux/ubuntu \
$(lsb_release -cs) stable" \
| sudo tee /etc/apt/sources.list.d/docker.list >/dev/null

    sudo apt-get update -y

    sudo apt-get install -y \
        docker-ce \
        docker-ce-cli \
        containerd.io \
        docker-buildx-plugin \
        docker-compose-plugin

    sudo usermod -aG docker "$USER" || true

else
    echo "✅ Docker already installed."
fi

#########################################################
# NodeJS (required for Wrangler)
#########################################################

if ! command -v node >/dev/null 2>&1; then

    echo ""
    echo "📦 Installing Node.js LTS..."

    curl -fsSL https://deb.nodesource.com/setup_lts.x | sudo -E bash -

    sudo apt-get install -y nodejs

else
    echo "✅ Node.js already installed."
fi

#########################################################
# Cloudflare Wrangler (R2 CLI)
#########################################################

if ! command -v wrangler >/dev/null 2>&1; then

    echo ""
    echo "☁️ Installing Cloudflare Wrangler..."

    sudo npm install -g wrangler

else
    echo "✅ Wrangler already installed."
fi

#########################################################
# Python Virtual Environment
#########################################################

echo ""
echo "🐍 Creating Python virtual environment..."

python3 -m venv .venv

source .venv/bin/activate

echo ""
echo "⬆️ Upgrading pip..."

python -m pip install --upgrade pip setuptools wheel

echo ""
echo "📦 Installing Python dependencies..."

pip install \
    aiohttp==3.9.3 \
    aiofiles==23.2.1 \
    python-dotenv==1.0.1

#########################################################
# Verify installations
#########################################################

echo ""
echo "=================================================="
echo "Installed Versions"
echo "=================================================="

python3 --version
pip --version
docker --version
node --version
npm --version
wrangler --version
aria2c --version | head -1

echo ""
echo "=================================================="
echo "✅ Environment setup complete."
echo "=================================================="

echo ""
echo "☁️ Installing rclone..."

if ! command -v rclone >/dev/null 2>&1; then
    curl https://rclone.org/install.sh | sudo bash
else
    echo "✅ rclone already installed."
fi
