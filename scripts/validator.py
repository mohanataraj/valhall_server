import csv
import io
import os
import zipfile
from typing import Tuple


def validate_gtfs_ephemeral(filepath: str) -> Tuple[bool, str]:
    """
    Strict GTFS validation for ephemeral Valhalla builds.

    Performs:
      - ZIP magic byte check
      - CRC verification
      - Required file validation
      - Required GTFS column validation
    """

    if not os.path.exists(filepath):
        return False, "missing_file"

    # ZIP magic bytes
    with open(filepath, "rb") as f:
        if f.read(4) != b"PK\x03\x04":
            return False, "invalid_magic_bytes"

    try:
        with zipfile.ZipFile(filepath) as zf:

            # CRC validation
            if zf.testzip():
                return False, "crc_failure"

            # Build basename -> full path mapping
            zip_map = {}

            for name in zf.namelist():
                if name.endswith("/"):
                    continue
                zip_map[os.path.basename(name).lower()] = name

            required = {
                "agency.txt",
                "stops.txt",
                "routes.txt",
                "trips.txt",
                "stop_times.txt",
            }

            if not required.issubset(zip_map.keys()):
                return False, "missing_required_files"

            if (
                "calendar.txt" not in zip_map
                and "calendar_dates.txt" not in zip_map
            ):
                return False, "missing_calendar"

            schema = {
                "agency.txt": [
                    "agency_name",
                    "agency_url",
                    "agency_timezone",
                ],
                "stops.txt": [
                    "stop_id",
                    "stop_lat",
                    "stop_lon",
                ],
                "routes.txt": [
                    "route_id",
                    "route_type",
                ],
                "trips.txt": [
                    "trip_id",
                    "route_id",
                    "service_id",
                ],
                "stop_times.txt": [
                    "trip_id",
                    "arrival_time",
                    "departure_time",
                    "stop_id",
                ],
            }

            for filename, required_columns in schema.items():

                with zf.open(zip_map[filename]) as f:

                    reader = csv.DictReader(
                        io.TextIOWrapper(
                            f,
                            encoding="utf-8-sig",
                            newline=""
                        )
                    )

                    if not reader.fieldnames:
                        return False, f"missing_header_{filename}"

                    header = set(reader.fieldnames)

                    if not set(required_columns).issubset(header):
                        return False, f"invalid_columns_{filename}"

        return True, "ok"

    except zipfile.BadZipFile:
        return False, "bad_zip"

    except Exception as e:
        return False, str(e)
