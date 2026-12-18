#!/usr/bin/env python3
"""Pure comparison of decoded Kestrel session archives.

Only navigation identity and layout are compared. Every error names the field
that changed and never includes an address, an identifier or the archive.
"""
import math

# Split fractions are recomputed by the browser when a pair is restored.
FRACTION_TOLERANCE = 1e-6


class SessionSnapshotError(ValueError):
    """A session cannot be read or no longer matches its relaunch."""


def session_snapshot(session):
    """Return a canonical snapshot of one decoded session dictionary."""
    if not isinstance(session, dict):
        raise SessionSnapshotError("session: expected an object")

    raw_pages = session.get("pages")
    if not isinstance(raw_pages, list):
        raise SessionSnapshotError("pages: expected an array")
    pages = []
    ids = set()
    for index, page in enumerate(raw_pages):
        if not isinstance(page, dict):
            raise SessionSnapshotError(f"pages[{index}]: expected an object")
        page_id = page.get("id")
        address = page.get("address")
        if not isinstance(page_id, str) or not page_id:
            raise SessionSnapshotError(f"pages[{index}].id: missing or invalid")
        if page_id in ids:
            raise SessionSnapshotError(f"pages[{index}].id: duplicated")
        ids.add(page_id)
        if not isinstance(address, str) or not address:
            raise SessionSnapshotError(f"pages[{index}].address: missing or invalid")
        group = page.get("group")
        if group is None:
            group_snapshot = None
        elif isinstance(group, dict):
            group_snapshot = (group.get("id"), group.get("name"), group.get("collapsed"))
            for field, value in zip(("id", "name", "collapsed"), group_snapshot):
                expected = bool if field == "collapsed" else str
                if not isinstance(value, expected):
                    raise SessionSnapshotError(f"pages[{index}].group.{field}: missing or invalid")
        else:
            raise SessionSnapshotError(f"pages[{index}].group: expected an object or null")
        pages.append((page_id, address, group_snapshot))

    selected = session.get("selected")
    # The recovery fixture has no selected pins: a selection must name a page.
    if selected is not None and (not isinstance(selected, str) or selected not in ids):
        raise SessionSnapshotError("selected: does not identify a saved page")

    raw_pairs = session.get("pairs", [])
    if not isinstance(raw_pairs, list):
        raise SessionSnapshotError("pairs: expected an array")
    pairs = []
    occupied = set()
    for index, pair in enumerate(raw_pairs):
        if not isinstance(pair, dict):
            raise SessionSnapshotError(f"pairs[{index}]: expected an object")
        left, right = pair.get("left"), pair.get("right")
        for field, value in (("left", left), ("right", right)):
            if not isinstance(value, str) or value not in ids:
                raise SessionSnapshotError(f"pairs[{index}].{field}: does not identify a saved page")
        if left == right or left in occupied or right in occupied:
            raise SessionSnapshotError(f"pairs[{index}]: reuses a saved page")
        fraction = pair.get("fraction")
        if not isinstance(fraction, (int, float)) or isinstance(fraction, bool) or not math.isfinite(fraction):
            raise SessionSnapshotError(f"pairs[{index}].fraction: missing or invalid")
        third = pair.get("third")
        if third is not None and (not isinstance(third, str) or third not in ids or third in occupied | {left, right}):
            raise SessionSnapshotError(f"pairs[{index}].third: does not identify an unpaired page")
        stacked = pair.get("stacked")
        if stacked is not None and not isinstance(stacked, bool):
            raise SessionSnapshotError(f"pairs[{index}].stacked: expected a boolean")
        pairs.append((left, right, float(fraction), stacked if stacked is not None else False, third))
        occupied.update({left, right, third} if third else {left, right})

    if not isinstance(session.get("sidebar"), bool):
        raise SessionSnapshotError("sidebar: expected a boolean")
    return {"pages": tuple(pages), "selected": selected, "pairs": tuple(pairs),
            "sidebar": session["sidebar"]}


def pin_snapshot(archive):
    """Return a canonical snapshot of a decoded Kestrel pinned-tab archive."""
    if not isinstance(archive, list):
        raise SessionSnapshotError("pins: expected an array")
    pins = []
    ids = set()
    for index, record in enumerate(archive):
        if not isinstance(record, dict):
            raise SessionSnapshotError(f"pins[{index}]: expected an object")
        page = record.get("page")
        if not isinstance(page, dict):
            raise SessionSnapshotError(f"pins[{index}].page: expected an object")
        page_id = page.get("id")
        address = page.get("urlString")
        if not isinstance(page_id, str) or not page_id:
            raise SessionSnapshotError(f"pins[{index}].page.id: missing or invalid")
        if page_id in ids:
            raise SessionSnapshotError(f"pins[{index}].page.id: duplicated")
        ids.add(page_id)
        if not isinstance(address, str) or not address:
            raise SessionSnapshotError(f"pins[{index}].page.urlString: missing or invalid")
        pins.append((page_id, address, page.get("title"), record.get("customTitle")))
    return tuple(pins)


def compare_pin_archives(before, after):
    """Compare two decoded pinned-tab archives by identity, not by count."""
    expected = pin_snapshot(before)
    actual = pin_snapshot(after)
    if expected != actual:
        if len(expected) != len(actual):
            raise SessionSnapshotError("pins: count changed across relaunch")
        fields = ("id", "urlString", "title", "customTitle")
        for index, (left, right) in enumerate(zip(expected, actual)):
            for field, first, second in zip(fields, left, right):
                if first != second:
                    raise SessionSnapshotError(f"pins[{index}].{field}: changed across relaunch")
        raise SessionSnapshotError("pins: identity changed across relaunch")
    return expected


def compare_sessions(before, after):
    """Compare two decoded session dictionaries by identity, not by count."""
    expected = session_snapshot(before)
    actual = session_snapshot(after)

    if expected["pages"] != actual["pages"]:
        if len(expected["pages"]) != len(actual["pages"]):
            raise SessionSnapshotError("pages: count changed across relaunch")
        fields = ("id", "address", "group")
        for index, (left, right) in enumerate(zip(expected["pages"], actual["pages"])):
            for field, first, second in zip(fields, left, right):
                if first != second:
                    raise SessionSnapshotError(f"pages[{index}].{field}: changed across relaunch")
        raise SessionSnapshotError("pages: identity changed across relaunch")

    if expected["selected"] != actual["selected"]:
        raise SessionSnapshotError("selected: changed across relaunch")
    if expected["sidebar"] != actual["sidebar"]:
        raise SessionSnapshotError("sidebar: changed across relaunch")

    if len(expected["pairs"]) != len(actual["pairs"]):
        raise SessionSnapshotError("pairs: count changed across relaunch")
    fields = ("left", "right", "fraction", "stacked", "third")
    for index, (left, right) in enumerate(zip(expected["pairs"], actual["pairs"])):
        for field, first, second in zip(fields, left, right):
            if field == "fraction":
                matched = math.isclose(first, second, abs_tol=FRACTION_TOLERANCE)
            else:
                matched = first == second
            if not matched:
                raise SessionSnapshotError(f"pairs[{index}].{field}: changed across relaunch")
    return expected
