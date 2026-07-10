#!/usr/bin/env bash

set -Eeuo pipefail

PLANET_DIR="$(pwd)/data/planet"

mkdir -p "${PLANET_DIR}"

PLANET_URL="https://planet.openstreetmap.org/pbf/planet-latest.osm.pbf"

CHECKSUM_URL="https://planet.openstreetmap.org/pbf/planet-latest.osm.pbf.md5"

echo "Downloading OpenStreetMap planet..."

aria2c \
    --continue=true \
    --always-resume=true \
    --auto-file-renaming=false \
    --file-allocation=none \
    -x16 \
    -s16 \
    --dir="${PLANET_DIR}" \
    --out="planet-latest.osm.pbf" \
    "${PLANET_URL}"

echo "Downloading checksum..."

curl -L "${CHECKSUM_URL}" \
    -o "${PLANET_DIR}/planet-latest.osm.pbf.md5"

echo "Verifying..."

cd "${PLANET_DIR}"

md5sum -c planet-latest.osm.pbf.md5

echo "Planet verified successfully."
