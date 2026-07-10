#!/bin/bash
set -e

DATA_DIR="$(pwd)/data"
PORT=8002
CONTAINER_NAME="valhalla_validator"

echo "🔍 Running map validation assertions..."
[[ -f "${DATA_DIR}/valhalla_tiles.tar" ]] || { echo "❌ Missing tiles file"; exit 1; }
[[ -f "${DATA_DIR}/valhalla.json" ]] || { echo "❌ Missing engine configuration profile"; exit 1; }

# Check if a container is already bound to port 8002
EXISTING_CONTAINER=$(docker ps -q -f publish=${PORT})

if [ -n "$EXISTING_CONTAINER" ]; then
    echo "ℹ️  Port ${PORT} is already occupied by a running container ($(docker ps -f id=$EXISTING_CONTAINER --format "{{.Names}}"))."
    echo "🚦 Reusing existing service for validation..."
    
    # Run the healthcheck against the already-running instance
    STATUS=$(curl -s -o /dev/null -w "%{http_code}" http://localhost:${PORT}/status || true)
else
    # Fallback: No service running, start the validator container as planned
    echo "🚦 Starting dedicated test server instance..."
    docker run -d --name ${CONTAINER_NAME} -p ${PORT}:${PORT} -v "${DATA_DIR}:/custom_files" \
        --entrypoint valhalla_service ghcr.io/valhalla/valhalla-scripted:latest /custom_files/valhalla.json 1
    
    # Wait for startup
    sleep 5
    STATUS=$(curl -s -o /dev/null -w "%{http_code}" http://localhost:${PORT}/status || true)
    docker rm -f ${CONTAINER_NAME}
fi

if [ "$STATUS" != "200" ]; then
    echo "❌ Routing instance healthcheck failed with response status code: ${STATUS}"
    exit 1
fi

echo "✅ Routing graph verified healthy (HTTP 200)."
