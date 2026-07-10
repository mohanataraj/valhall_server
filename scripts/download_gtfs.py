#!/usr/bin/env python3

import argparse
import asyncio
import gzip
import json
import os

import aiohttp

from downloader import download_worker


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


async def main():

    parser = argparse.ArgumentParser()

    parser.add_argument(
        "--concurrency",
        type=int,
        default=64,
    )

    args = parser.parse_args()

    os.makedirs("./data", exist_ok=True)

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

        #
        # Enumerate Mobility Database feeds here
        #
        # await download_queue.put({
        #     "url": "...",
        #     "dest": "...",
        #     ...
        # })
        #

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
                "manifest.jsonl.gz",
            )
        )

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


if __name__ == "__main__":
    asyncio.run(main())
