"""Build the Cube-only upgrade archive from the reviewed compatibility base."""

import gzip
import hashlib
import json
from pathlib import Path
import re
import subprocess
import tarfile
import tempfile

import yaml

HERE = Path(__file__).resolve().parent
VERSION = "1.1.49-cube.12"
BASE = HERE / "base/kubecube-1.1.47.tgz"
BASE_SHA256 = "816ec9022eb44ae1373745356be0a6b615dab1d779837d32d4b7d3e5af89c609"


def image_guard():
    """Check resolved references, including overrides retained by --reuse-values."""
    overlay = yaml.safe_load((HERE / "../../values/envs/cube.yaml").read_text())
    lines = []
    images = overlay["global"]["images"]
    for name, key, override, ref in (
        ("kubecube", "kubecube", '""', images["kubecube"]),
        ("mcp", "mcp", '""', images["mcp"]),
        ("frontend", "frontend", ".Values.frontend.image", images["frontend"]),
        ("agentenv", "agentenv", ".Values.agentenv.image", images["agentenv"]),
        ("tool exporter", "agentenv", ".Values.agentenv.toolsInitImage", overlay["agentenv"]["toolsInitImage"]),
    ):
        if not re.fullmatch(r"[a-z0-9.-]+/[a-z0-9._/-]+:[\w.-]+@sha256:[0-9a-f]{64}", ref):
            raise ValueError(f"Expected a tagged and digest-pinned {name} image")
        image = f'(dict "name" .Values.global.images.{key} "override" {override} "root" .)'
        lines.extend([
            '{{- if ne (include "kubecube.hubImage" ' + image + ') ' + json.dumps(ref) + ' }}',
            '{{- fail "Cube ' + name + ' image differs from the package. Apply the matching cube.yaml last." }}',
            '{{- end }}',
        ])
    return "\n".join(lines) + "\n"


def build(output):
    if hashlib.sha256(BASE.read_bytes()).hexdigest() != BASE_SHA256:
        raise ValueError("Cube compatibility base checksum mismatch")
    with tempfile.TemporaryDirectory() as temp:
        with tarfile.open(BASE) as archive:
            for member in archive:
                path = Path(temp) / member.name
                if not member.isfile() or Path(temp).resolve() not in path.resolve().parents:
                    raise ValueError("Unexpected compatibility archive entry")
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(archive.extractfile(member).read())
        root = Path(temp) / "kubecube"
        subprocess.run(["patch", "-p1", "-i", str(HERE / "compat.patch")], check=True, cwd=root)
        metadata = root / "Chart.yaml"
        metadata.write_text(metadata.read_text().replace("version: 1.1.47", "version: " + VERSION))
        (root / "templates/cube-image-pins.yaml").write_text(image_guard())
        with gzip.GzipFile(filename="", mode="wb", fileobj=output, mtime=0) as compressed:
            with tarfile.open(fileobj=compressed, mode="w", format=tarfile.USTAR_FORMAT) as archive:
                for path in sorted(root.rglob("*")):
                    if path.is_file():
                        entry = tarfile.TarInfo(path.relative_to(temp).as_posix())
                        entry.size = path.stat().st_size
                        with path.open("rb") as stream:
                            archive.addfile(entry, stream)


if __name__ == "__main__":
    with (HERE / f"kubecube-{VERSION}.tgz").open("wb") as result:
        build(result)
