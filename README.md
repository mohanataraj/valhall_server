# Spotte Valhalla World Builder

Spotte uses **Valhalla Routing Engine** as the primary routing backend for road, walking, cycling, hiking, and offline navigation. Additional map metadata such as POIs and geocoding are provided through GeoApify and other services.

The project consists of two environments:

- **Build Server** – Downloads OpenStreetMap data, builds Valhalla tiles, and uploads deployment artifacts to Cloudflare R2.
- **Deployment Server** – Downloads pre-built artifacts from R2 and serves Valhalla using Docker.

---

# Quick Start

## Build a Region

```bash
# Install dependencies
bash 01_install.sh

# Prepare storage directories
bash 02_prepare_storage.sh

# Download an OSM region
bash 03_download_region.sh north-america

# Build Valhalla (runs in background)
nohup bash 04_valhalla_build.sh > valhalla_build.log 2>&1 &

# Watch build progress
tail -f valhalla_build.log

# Upload runtime artifact to Cloudflare R2
bash upload_valhalla.sh
```

---

## Deploy a Region

On the deployment server:

```bash
bash deploy_valhalla.sh north-america-260710 2026-07-10
```

---

# Architecture

```
                React Native App
                       │
                 Cloudflare Worker
                       │
                 Routing API
                       │
                 Valhalla Server
                       │
        ┌──────────────┴──────────────┐
        │                             │
   Road Routing                Transit (Future)
   (Valhalla)                     (MOTIS)
```

Cloudflare Worker provides:

- Rate limiting
- Authentication
- Request validation
- Future caching layer

---

# Deployment Pipeline

```
            Build Server
                  │
        Download OSM Data
                  │
         Build Valhalla Tiles
                  │
      Create Runtime Artifact
                  │
        Upload to Cloudflare R2
                  │
         Deployment Server
                  │
      Download Runtime Artifact
                  │
          Docker Compose Up
```

---

# Runtime Artifact

Each successful build is archived into a runtime package and uploaded to Cloudflare R2.

```
artifacts/
└── 2026-07-10/
    └── north-america-260710-valhalla-runtime.tar.gz
```

The deployment server never rebuilds tiles.

It only downloads and extracts the runtime artifact.

---

# Runtime Directory

```
runtime/
│
├── docker-compose.yml
│
└── data/
    ├── valhalla.json
    ├── valhalla_tiles.tar
    ├── admins.sqlite
    ├── timezones.sqlite
    ├── elevation_data/
    └── transit_tiles/
```

---

# Development Directory

```
/root/data/

├── admins.sqlite
├── default_speeds.json
├── elevation_data/
├── gtfs_feeds/
├── timezones.sqlite
├── valhalla.json
├── valhalla_tiles.tar
└── valhalla_tiles/
```

---

# Docker Compose

```yaml
services:
  valhalla:
    image: ghcr.io/valhalla/valhalla-scripted:latest
    container_name: spotte-valhalla
    restart: unless-stopped

    environment:
      serve_tiles: "True"

    ports:
      - "8002:8002"

    volumes:
      - ./data:/custom_files
```

Start the server:

```bash
docker compose up -d
```

---

# Manual Docker

```bash
docker run -d \
    --name valhalla \
    -p 8002:8002 \
    -v $(pwd)/data:/custom_files \
    -e serve_tiles=True \
    ghcr.io/valhalla/valhalla-scripted:latest
```

---

# Build Scripts

## 01_install.sh

Installs all required packages for building Valhalla.

Includes:

- Docker
- Python
- jq
- unzip
- build dependencies

---

## 02_prepare_storage.sh

Creates the directory structure used during the build.

Downloads supporting datasets if missing.

---

## 03_download_region.sh

Downloads an OpenStreetMap extract for a region.

Example:

```bash
bash 03_download_region.sh north-america
```

Supports any Geofabrik region.

---

## 03_download_planet.sh

Downloads the entire OpenStreetMap planet.

This requires significantly larger storage and build time.

---

## 04_valhalla_build.sh

Builds:

- Valhalla graph
- Elevation
- Admin database
- Timezone database

Produces:

```
valhalla_tiles.tar
```

---

## upload_valhalla.sh

Packages the runtime files.

Uploads to Cloudflare R2.

---

## deploy_valhalla.sh

Runs on the deployment server.

Downloads the requested artifact from R2.

Extracts the runtime.

Starts Docker.

Example:

```bash
bash deploy_valhalla.sh north-america-260710 2026-07-10
```

---

## Environment Configuration

Before running any scripts, copy the example environment file.

```bash
cp .env.example .env
```

Update `.env` with your credentials before building or deploying.

---

# GTFS (Future)

Transit is intentionally separated from road routing.

Version 1 focuses entirely on:

- Driving
- Walking
- Cycling
- Hiking
- Offline Routing
- Route Optimization
- Map Matching
- Isochrones

---

## Future Transit Server

Transit will be hosted independently using **MOTIS**.

Responsibilities include:

- GTFS
- GTFS-Realtime
- Schedule validation
- Delays
- Live vehicles
- Service alerts

This keeps Valhalla focused solely on routing.

---

# Development Roadmap

## Phase 1

Valhalla only

- Driving
- Walking
- Cycling
- Hiking
- Offline routing
- AI Navigation
- Snapped GPS
- Route Optimization

---

## Phase 2

MOTIS

Static GTFS

- Bus
- Metro
- Train
- Ferry
- Tram

---

## Phase 3

Live Transit

GTFS-Realtime

- Live vehicle positions
- Delays
- Arrival countdown
- Service alerts

---

## Phase 4

Travel Platform

```
Driving
      \
Walking --- AI Planner --- Transit
      /
Cycling

       +
Weather

       +
POIs

       +
User Preferences
```

At this stage Spotte becomes a multimodal travel platform.

---

# GTFS Download Scripts

Source:

https://mobilitydatabase.org/

Install Python packages:

```bash
python3 -m pip install aiohttp aiofiles python-dotenv
```

Download feeds:

```bash
python3 scripts/04_download_gtfs.py \
    --concurrency 8
```

Adjust concurrency according to available CPU cores.

---

# GTFS Directory

```
scripts/

├── downloader.py
├── validator.py
├── 04_download_gtfs.py
└── __init__.py
```

Downloads are stored in:

```
data/

└── gtfs_feeds/
```

---

# Future Improvements

- [ ] Prefect orchestration
- [ ] Automatic scheduled rebuilds
- [ ] Multi-region pipeline
- [ ] GTFS pruning
- [ ] Planet build automation
- [ ] Build manifest generation
- [ ] Artifact versioning
- [ ] Health checks
- [ ] Deployment rollback
