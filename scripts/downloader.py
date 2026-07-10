import asyncio
import hashlib
import os
import random

import aiofiles
import aiohttp

from validator import validate_gtfs_ephemeral


TIMEOUT = aiohttp.ClientTimeout(
    total=300,
    connect=15,
    sock_read=120,
)


async def fetch_and_hash(session, url, dest_path):

    part_path = dest_path + ".part"

    for attempt in range(5):

        sha256 = hashlib.sha256()

        try:

            async with session.get(
                url,
                timeout=TIMEOUT,
                allow_redirects=True,
                max_redirects=10,
            ) as resp:

                if resp.status == 429:

                    retry = int(resp.headers.get("Retry-After", "5"))
                    await asyncio.sleep(retry)
                    continue

                if resp.status in (
                    408,
                    421,
                    425,
                    500,
                    502,
                    503,
                    504,
                ):

                    await asyncio.sleep(
                        random.uniform(
                            0,
                            2 * (2 ** attempt),
                        )
                    )
                    continue

                if resp.status != 200:
                    return None, None

                content_type = resp.headers.get(
                    "Content-Type",
                    "",
                ).lower()

                if (
                    "text/html" in content_type
                    or "application/json" in content_type
                ):
                    return None, None

                async with aiofiles.open(part_path, "wb") as f:

                    async for chunk in resp.content.iter_chunked(65536):

                        sha256.update(chunk)
                        await f.write(chunk)

                os.replace(part_path, dest_path)

                return (
                    dest_path,
                    sha256.hexdigest(),
                )

        except asyncio.CancelledError:
            raise

        except Exception:

            if os.path.exists(part_path):
                try:
                    os.remove(part_path)
                except OSError:
                    pass

            await asyncio.sleep(
                random.uniform(
                    0,
                    2 * (2 ** attempt),
                )
            )

    if os.path.exists(part_path):
        try:
            os.remove(part_path)
        except OSError:
            pass

    return None, None


async def download_worker(queue, manifest_queue, session):

    while True:

        task = await queue.get()

        try:

            path, sha = await fetch_and_hash(
                session,
                task["url"],
                task["dest"],
            )

            if path:

                valid, reason = validate_gtfs_ephemeral(path)

                if valid:

                    await manifest_queue.put({
                        **task,
                        "sha256": sha,
                        "status": "ok",
                    })

                else:

                    try:
                        os.remove(path)
                    except FileNotFoundError:
                        pass

                    await manifest_queue.put({
                        **task,
                        "status": "failed",
                        "reason": reason,
                    })

            else:

                await manifest_queue.put({
                    **task,
                    "status": "download_failed",
                })

        except asyncio.CancelledError:
            break

        finally:
            queue.task_done()
