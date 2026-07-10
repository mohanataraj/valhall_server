#!/usr/bin/env bash

set -Eeuo pipefail

BUILD_ROOT="$(pwd)/data"

mkdir -p "${BUILD_ROOT}"

FREE=$(df --output=avail -BG "${BUILD_ROOT}" | tail -1 | tr -dc '0-9')

if [[ "$FREE" -lt 100 ]]; then

    echo "Need at least 100 GB free."

    exit 1

fi

mkdir -p "${BUILD_ROOT}/planet"

mkdir -p "${BUILD_ROOT}/gtfs_feeds"

mkdir -p "${BUILD_ROOT}/elevation"

mkdir -p "${BUILD_ROOT}/valhalla"

mkdir -p logs

mkdir -p output

mkdir -p tmp

rm -f "${BUILD_ROOT}/planet/"*.aria2

chmod -R 755 "${BUILD_ROOT}"

echo "Storage prepared."
