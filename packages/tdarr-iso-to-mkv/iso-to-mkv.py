import argparse
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
from pathlib import Path

PROGRAM = "tdarr-iso-to-mkv"
MAKEMKVCON = os.environ.get("MAKEMKVCON", "makemkvcon")
STAGING_DIR = os.environ.get("TDARR_ISO_STAGING_DIR")

TINFO = re.compile(r'^TINFO:(\d+),(\d+),\d+,"(.*)"\s*$')

ATTRIBUTE_CHAPTERS = 8
ATTRIBUTE_DURATION = 9
ATTRIBUTE_BYTES = 11
ATTRIBUTE_SOURCE = 16

MINIMUM_FEATURE_SECONDS = 300
CANDIDATE_RATIO = 0.95


class Failure(Exception):
    pass


def log(message):
    print(f"{PROGRAM}: {message}", file=sys.stderr)


def to_seconds(value):
    try:
        parts = [int(part) for part in value.split(":")]
    except ValueError:
        return 0
    seconds = 0
    for part in parts:
        seconds = seconds * 60 + part
    return seconds


def run_makemkvcon(arguments, minlength):
    command = [
        MAKEMKVCON,
        "--robot",
        "--progress=-same",
        f"--minlength={minlength}",
        *arguments,
    ]
    return subprocess.run(command, capture_output=True, text=True)


def scan(iso, minlength):
    result = run_makemkvcon(["info", f"iso:{iso}"], minlength)
    if result.returncode != 0:
        sys.stderr.write(result.stderr)
        raise Failure(f"makemkvcon info failed for {iso}")
    return result.stdout


def extract(iso, title, destination, minlength):
    arguments = ["mkv", f"iso:{iso}", str(title), str(destination)]
    result = run_makemkvcon(arguments, minlength)
    sys.stderr.write(result.stdout)
    sys.stderr.write(result.stderr)
    if result.returncode != 0:
        raise Failure(f"makemkvcon mkv failed for title {title} of {iso}")


def parse_titles(info):
    titles = {}
    for line in info.splitlines():
        match = TINFO.match(line)
        if match is None:
            continue
        index = int(match.group(1))
        attribute = int(match.group(2))
        value = match.group(3)
        title = titles.setdefault(
            index,
            {"duration": 0, "chapters": 0, "bytes": 0, "source": ""},
        )
        if attribute == ATTRIBUTE_DURATION:
            title["duration"] = to_seconds(value)
        elif attribute == ATTRIBUTE_CHAPTERS:
            title["chapters"] = to_int(value)
        elif attribute == ATTRIBUTE_BYTES:
            title["bytes"] = to_int(value)
        elif attribute == ATTRIBUTE_SOURCE:
            title["source"] = value
    return titles


def to_int(value):
    try:
        return int(value)
    except ValueError:
        return 0


def select_title(titles):
    longest = max(title["duration"] for title in titles.values())
    if longest < MINIMUM_FEATURE_SECONDS:
        raise Failure(f"longest title is only {longest}s")
    candidates = [
        index
        for index, title in titles.items()
        if title["duration"] >= CANDIDATE_RATIO * longest
    ]
    return max(
        candidates,
        key=lambda index: (
            titles[index]["chapters"],
            titles[index]["bytes"],
            -index,
        ),
    )


def report(titles, selected):
    for index in sorted(titles):
        title = titles[index]
        marker = "  <== SELECTED" if index == selected else ""
        log(
            f"title {index} duration={title['duration']}s "
            f"chapters={title['chapters']} bytes={title['bytes']} "
            f"source={title['source']}{marker}"
        )


def choose_title(iso, forced, minlength):
    if not iso.is_file():
        raise Failure(f"ISO not found: {iso}")
    if not os.access(iso, os.R_OK):
        raise Failure(f"ISO not readable: {iso}")

    log(f"scanning: {iso}")
    titles = parse_titles(scan(iso, minlength))
    if not titles:
        raise Failure(f"no titles found in {iso}")

    if forced is None:
        selected = select_title(titles)
    elif forced in titles:
        selected = forced
    else:
        raise Failure(f"forced title {forced} does not exist")

    report(titles, selected)
    return selected


def move_into_place(source, output):
    partial = output.parent / f"{output.name}.part"
    shutil.move(str(source), str(partial))
    partial.replace(output)


def publish(scratch, output):
    produced = sorted(scratch.glob("*.mkv"))
    if len(produced) != 1:
        raise Failure(
            f"expected exactly 1 MKV, got {len(produced)} in {scratch}"
        )
    if produced[0].stat().st_size == 0:
        raise Failure(f"makemkvcon produced an empty MKV: {produced[0]}")
    move_into_place(produced[0], output)
    log(f"wrote {output} ({output.stat().st_size} bytes)")


def convert(iso, title, output, minlength, keep_temp=False):
    output.parent.mkdir(parents=True, exist_ok=True)
    scratch = Path(tempfile.mkdtemp(dir=output.parent, prefix=".iso2mkv."))
    try:
        extract(iso, title, scratch, minlength)
        publish(scratch, output)
    except BaseException:
        if keep_temp:
            log(f"keeping scratch directory for debugging: {scratch}")
            raise
        shutil.rmtree(scratch, ignore_errors=True)
        raise
    shutil.rmtree(scratch, ignore_errors=True)


# The machine holding the ISOs can extract their main titles ahead of time
# with --stage-all, sparing the nodes a round trip of every ISO through the
# network. A node converting an ISO leaves a marker in the staging directory
# and takes the staged MKV if there is one. The marker keeps a later staging
# run from extracting an ISO that a node has already dealt with.
def staged_path(staging_dir, iso):
    return staging_dir / f"{iso.relative_to(iso.anchor)}.mkv"


def marker_path(staging_dir, iso):
    return staging_dir / f"{iso.relative_to(iso.anchor)}.taken"


def take_staged(staging_dir, iso, output):
    marker = marker_path(staging_dir, iso)
    marker.parent.mkdir(parents=True, exist_ok=True)
    marker.touch()

    staged = staged_path(staging_dir, iso)
    if not staged.is_file():
        return False
    output.parent.mkdir(parents=True, exist_ok=True)
    move_into_place(staged, output)
    log(f"took staged {staged} as {output}")
    return True


def find_isos(root):
    return sorted(
        path
        for path in root.rglob("*")
        if path.suffix.lower() == ".iso" and path.is_file()
    )


def stage_all(staging_dir, root, minlength):
    failures = 0
    for iso in find_isos(root):
        marker = marker_path(staging_dir, iso)
        staged = staged_path(staging_dir, iso)
        if not marker.exists() and not staged.exists():
            try:
                title = choose_title(iso, None, minlength)
                convert(iso, title, staged, minlength)
            except Failure as failure:
                log(f"error: {failure}")
                failures += 1
                continue
        # A node that found nothing staged has extracted the ISO itself.
        if marker.exists() and staged.exists():
            log(f"discarding staged copy of taken ISO: {iso}")
            staged.unlink()
    if failures > 0:
        raise Failure(f"{failures} ISO(s) could not be staged")


def absolute(path):
    return Path(os.path.abspath(path))


def parse_arguments():
    parser = argparse.ArgumentParser(prog=PROGRAM)
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("--iso", type=absolute)
    source.add_argument(
        "--stage-all",
        type=absolute,
        metavar="ROOT",
        help="stage the main title of every ISO below ROOT",
    )
    parser.add_argument("--output", type=Path)
    parser.add_argument("--staging-dir", type=absolute, default=STAGING_DIR)
    parser.add_argument("--title", type=int)
    parser.add_argument("--minlength", type=int, default=600)
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--keep-temp", action="store_true")
    arguments = parser.parse_args()
    if arguments.stage_all is not None:
        if arguments.staging_dir is None:
            parser.error("--stage-all requires --staging-dir")
    elif arguments.output is None and not arguments.dry_run:
        parser.error("--output is required unless --dry-run is given")
    return arguments


def terminate(signum, frame):
    raise SystemExit(128 + signum)


def main():
    arguments = parse_arguments()

    # Raised as an exception so that an interrupted extraction still removes
    # its scratch directory.
    signal.signal(signal.SIGTERM, terminate)

    if shutil.which(MAKEMKVCON) is None:
        raise Failure(f"makemkvcon not found in PATH (tried '{MAKEMKVCON}')")

    iso = arguments.iso
    output = arguments.output
    staging_dir = arguments.staging_dir
    minlength = arguments.minlength

    if arguments.stage_all is not None:
        stage_all(staging_dir, arguments.stage_all, minlength)
        return

    if arguments.dry_run:
        title = choose_title(iso, arguments.title, minlength)
        log(f"dry run: would extract title {title}")
        return

    # A forced title may differ from the staged one.
    if staging_dir is not None and arguments.title is None:
        try:
            if take_staged(staging_dir, iso, output):
                return
        except OSError as error:
            log(f"staging directory unusable, extracting instead: {error}")

    title = choose_title(iso, arguments.title, minlength)
    convert(iso, title, output, minlength, arguments.keep_temp)


if __name__ == "__main__":
    try:
        main()
    except Failure as failure:
        print(f"{PROGRAM}: error: {failure}", file=sys.stderr)
        raise SystemExit(1)
