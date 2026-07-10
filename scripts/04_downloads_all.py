#!/usr/bin/env python3

import argparse
import asyncio
import gzip
import json
import os

import aiohttp
from dotenv import load_dotenv

from downloader import download_worker

# ----------------------------------------------------
# Environment & Paths
# ----------------------------------------------------

BASE_DIR = os.path.abspath(
    os.path.join(
        os.path.dirname(__file__),
        "..",
    )
)

DATA_DIR = os.path.join(BASE_DIR, "data")
GTFS_DIR = os.path.join(DATA_DIR, "gtfs_feeds")

load_dotenv(
    os.path.join(
        os.path.dirname(__file__),
        "..",
        ".env",
    )
)

REFRESH_TOKEN = os.getenv("MOBILITY_API_REFRESH_TOKEN")

if not REFRESH_TOKEN:
    raise RuntimeError(
        "MOBILITY_API_REFRESH_TOKEN missing from .env"
    )


# ----------------------------------------------------
# Manifest Writer
# ----------------------------------------------------

async def manifest_writer(queue, path):
    with gzip.open(
        path,
        "wt",
        encoding="utf-8",
    ) as f:
        counter = 0
        while True:
            item = await queue.get()
            if item is None:
                queue.task_done()
                break

            f.write(json.dumps(item) + "\n")
            counter += 1

            if counter % 100 == 0:
                f.flush()

            queue.task_done()


# ----------------------------------------------------
# Mobility Database
# ----------------------------------------------------

async def get_access_token(session):
    print("Requesting Mobility Database access token...")
    async with session.post(
        "https://api.mobilitydatabase.org/v1/tokens",
        json={
            "refresh_token": REFRESH_TOKEN,
        },
    ) as response:
        response.raise_for_status()
        payload = await response.json()

    token = payload["access_token"]
    print("✓ Access token acquired")
    return token


async def enqueue_country_feeds(session, queue, country_code, access_token):
    print(f"Fetching GTFS feeds for country: {country_code}...")

    async with session.get(
        "https://api.mobilitydatabase.org/v1/gtfs_feeds",
        headers={
            "Authorization": f"Bearer {access_token}",
        },
        params={
            "country_code": country_code,
            "limit": 100,
        },
    ) as response:
        response.raise_for_status()
        payload = await response.json()

    if isinstance(payload, list):
        feeds = payload
    else:
        feeds = payload.get("results", [])

    print(f"[{country_code}] Found {len(feeds)} feed(s)")

    os.makedirs(GTFS_DIR, exist_ok=True)
    queued = 0

    for feed in feeds:
        dataset = feed.get("latest_dataset")
        if not dataset:
            continue

        download_url = dataset.get("hosted_url")
        if not download_url:
            continue

        feed_id = str(feed["id"])
        provider = feed.get("provider", "unknown")
        destination = os.path.join(
            GTFS_DIR,
            f"{feed_id}.zip",
        )

        await queue.put(
            {
                "feed_id": feed_id,
                "provider": provider,
                "url": download_url,
                "dest": destination,
            }
        )
        queued += 1

    print(f"[{country_code}] Queued {queued} download(s)")


# ----------------------------------------------------
# Main
# ----------------------------------------------------

async def main():
    parser = argparse.ArgumentParser()

    parser.add_argument(
        "--countries",
        nargs="+",
        required=True,
        help="ISO 2-letter country codes (e.g., AD IN US)",
    )

    parser.add_argument(
        "--concurrency",
        type=int,
        default=8,
    )

    args = parser.parse_args()

    # Clean and uppercase all incoming country inputs
    target_countries = [c.strip().upper() for c in args.countries]

    os.makedirs(DATA_DIR, exist_ok=True)

    download_queue = asyncio.Queue(
        maxsize=args.concurrency * 2
    )
    manifest_queue = asyncio.Queue()

    connector = aiohttp.TCPConnector(
        limit=args.concurrency * 2,
        limit_per_host=8,
        enable_cleanup_closed=True,
    )

    timeout = aiohttp.ClientTimeout(
        total=300,
        connect=15,
        sock_read=120,
    )

    async with aiohttp.ClientSession(
        connector=connector,
        timeout=timeout,
        headers={
            "User-Agent": "Spotte-Valhalla-Builder/1.0",
        },
    ) as session:
        
        # Get token once for all lookups
        access_token = await get_access_token(session)

        # Sequentially scan each country and feed them to the async download queue
        for country in target_countries:
            await enqueue_country_feeds(
                session,
                download_queue,
                country,
                access_token,
            )

        # Spin up parallel downloader workers
        workers = [
            asyncio.create_task(
                download_worker(
                    download_queue,
                    manifest_queue,
                    session,
                )
            )
            for _ in range(args.concurrency)
        ]

        manifest_task = asyncio.create_task(
            manifest_writer(
                manifest_queue,
                os.path.join(DATA_DIR, "manifest.jsonl.gz"),
            )
        )

        # Wait until everything added to the download queue is completely processed
        await download_queue.join()

        for worker in workers:
            worker.cancel()

        await asyncio.gather(
            *workers,
            return_exceptions=True,
        )

        await manifest_queue.put(None)
        await manifest_queue.join()
        await manifest_task

    print()
    print(f"Finished processing GTFS feeds for: {', '.join(target_countries)}")


if __name__ == "__main__":
    asyncio.run(main())
