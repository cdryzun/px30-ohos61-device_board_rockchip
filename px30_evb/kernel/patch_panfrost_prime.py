#!/usr/bin/env python3
"""Ensure Linux 6.6 Panfrost advertises DRM_CAP_PRIME IMPORT|EXPORT under OHOS Rockchip tree."""
import sys
from pathlib import Path


def patch_kernel(ksrc: Path) -> None:
    p_ioctl = ksrc / "drivers/gpu/drm/drm_ioctl.c"
    t1 = p_ioctl.read_text()
    old1 = (
        "\tcase DRM_CAP_PRIME:\n"
        "\t\treq->value |= dev->driver->prime_fd_to_handle ? DRM_PRIME_CAP_IMPORT : 0;\n"
        "\t\treq->value |= dev->driver->prime_handle_to_fd ? DRM_PRIME_CAP_EXPORT : 0;\n"
        "\t\treturn 0;"
    )
    new1 = (
        "\tcase DRM_CAP_PRIME:\n"
        "\t\treq->value = DRM_PRIME_CAP_IMPORT | DRM_PRIME_CAP_EXPORT;\n"
        "\t\treturn 0;"
    )
    if old1 in t1:
        p_ioctl.write_text(t1.replace(old1, new1, 1))
    assert "req->value = DRM_PRIME_CAP_IMPORT | DRM_PRIME_CAP_EXPORT;" in p_ioctl.read_text()

    p_pf = ksrc / "drivers/gpu/drm/panfrost/panfrost_drv.c"
    t2 = p_pf.read_text()
    old2 = "\t.gem_prime_import_sg_table = panfrost_gem_prime_import_sg_table,\n};"
    new2 = (
        "\t.prime_handle_to_fd\t= drm_gem_prime_handle_to_fd,\n"
        "\t.prime_fd_to_handle\t= drm_gem_prime_fd_to_handle,\n"
        "\t.gem_prime_import_sg_table = panfrost_gem_prime_import_sg_table,\n};"
    )
    if ".prime_handle_to_fd" not in t2:
        assert old2 in t2, f"Expected anchor not found in {p_pf}"
        p_pf.write_text(t2.replace(old2, new2, 1))


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("Usage: patch_panfrost_prime.py <kernel_src_dir>")
    patch_kernel(Path(sys.argv[1]))
    print("patch_panfrost_prime.py: verified OK")
