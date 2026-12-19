"""Authoritative DST multi-build identity, binding, layout, codegen & verification package."""

from .pe_elf import ELF64Image, PE64Image, open_binary_image
from .schema import (
    BUILD_ROLES,
    BuildBundle,
    discover_binary_triple,
    get_active_build_id,
    get_supported_build_ids,
    load_active_build,
    load_build,
    verify_triple_identities,
)

__all__ = [
    "BUILD_ROLES",
    "BuildBundle",
    "ELF64Image",
    "PE64Image",
    "discover_binary_triple",
    "get_active_build_id",
    "get_supported_build_ids",
    "load_active_build",
    "load_build",
    "open_binary_image",
    "verify_triple_identities",
]
