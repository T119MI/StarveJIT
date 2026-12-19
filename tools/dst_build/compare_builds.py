"""Offline build-to-build comparison & coverage diff reporter for DST ports.

Never iterates solely over `old_b` keys: every comparison computes the ordered
union of `old_b` and `new_b` keys so added, removed, and modified contracts,
struct fields, Luna<T> tables/methods, engine RVAs, and hook sites are reported.
"""

from __future__ import annotations

from typing import Dict, Iterable, List, Tuple

from .schema import BUILD_ROLES, BuildBundle, hex_int


def _ordered_union(a: Iterable[str], b: Iterable[str]) -> List[str]:
    out: List[str] = []
    seen = set()
    for item in list(a) + list(b):
        if item not in seen:
            seen.add(item)
            out.append(item)
    return out


def _diff_named_hex_map(old_map: Dict[str, str], new_map: Dict[str, str]) -> Dict:
    added = [k for k in new_map if k not in old_map]
    removed = [k for k in old_map if k not in new_map]
    changed = 0
    for k in old_map:
        if k not in new_map:
            continue
        ov, nv = old_map[k], new_map[k]
        try:
            if hex_int(ov) != hex_int(nv):
                changed += 1
        except ValueError:
            if ov != nv:
                changed += 1
    return {
        "changed": changed,
        "added": added,
        "removed": removed,
    }


def compare_build_bundles(old_b: BuildBundle, new_b: BuildBundle) -> Dict:
    """Compare two checked-in DST BuildBundles and summarize identity, Luna, layout & RVA deltas."""
    identities: Dict[str, Dict] = {}
    for role in BUILD_ROLES:
        om = old_b.role_meta(role)
        nm = new_b.role_meta(role)
        if role == "linux_server":
            identities[role] = {
                "old_build_id": om["gnu_build_id"],
                "new_build_id": nm["gnu_build_id"],
                "old_size": om["size_bytes"],
                "new_size": nm["size_bytes"],
            }
        else:
            identities[role] = {
                "old_pe": (om["timestamp"], om["size_of_image"], om["entry_point"]),
                "new_pe": (nm["timestamp"], nm["size_of_image"], nm["entry_point"]),
                "old_size": om["size_bytes"],
                "new_size": nm["size_bytes"],
            }

    old_contracts = old_b.meta.get("contracts", {})
    new_contracts = new_b.meta.get("contracts", {})
    contract_diffs: Dict[str, Tuple] = {}
    for k in _ordered_union(old_contracts.keys(), new_contracts.keys()):
        ov = old_contracts.get(k)
        nv = new_contracts.get(k)
        if (k not in old_contracts) or (k not in new_contracts) or (ov != nv):
            contract_diffs[k] = (ov, nv)

    layout_diffs: List[Dict] = []
    old_layouts = old_b.meta.get("layouts", {})
    new_layouts = new_b.meta.get("layouts", {})
    for cls_nm in _ordered_union(old_layouts.keys(), new_layouts.keys()):
        o_abis = old_layouts.get(cls_nm, {})
        n_abis = new_layouts.get(cls_nm, {})
        for abi_nm in _ordered_union(o_abis.keys(), n_abis.keys()):
            ofields = o_abis.get(abi_nm, {})
            nfields = n_abis.get(abi_nm, {})
            for fnm in _ordered_union(ofields.keys(), nfields.keys()):
                in_old = fnm in ofields
                in_new = fnm in nfields
                ov = ofields.get(fnm)
                nv = nfields.get(fnm)
                if not in_old:
                    layout_diffs.append(
                        {
                            "class": cls_nm,
                            "abi": abi_nm,
                            "field": fnm,
                            "status": "added",
                            "old": None,
                            "new": nv,
                            "delta": None,
                        }
                    )
                elif not in_new:
                    layout_diffs.append(
                        {
                            "class": cls_nm,
                            "abi": abi_nm,
                            "field": fnm,
                            "status": "removed",
                            "old": ov,
                            "new": None,
                            "delta": None,
                        }
                    )
                elif hex_int(ov) != hex_int(nv):
                    layout_diffs.append(
                        {
                            "class": cls_nm,
                            "abi": abi_nm,
                            "field": fnm,
                            "status": "changed",
                            "old": ov,
                            "new": nv,
                            "delta": hex_int(nv) - hex_int(ov),
                        }
                    )

    luna_diffs: List[Dict] = []
    all_luna_classes = _ordered_union(
        old_b.bindings.get("luna_class_order", ()),
        new_b.bindings.get("luna_class_order", ()),
    )
    for role in BUILD_ROLES:
        o_rt = old_b.bindings.get("luna_tables", {}).get(role, {})
        n_rt = new_b.bindings.get("luna_tables", {}).get(role, {})
        for cls_nm in _ordered_union(all_luna_classes, _ordered_union(o_rt.keys(), n_rt.keys())):
            om = o_rt.get(cls_nm, {}).get("methods")
            nm = n_rt.get(cls_nm, {}).get("methods")
            if om != nm:
                def _mname(entry: object) -> str:
                    if isinstance(entry, (list, tuple)) and entry:
                        return str(entry[0])
                    if isinstance(entry, dict) and "name" in entry:
                        return str(entry["name"])
                    return str(entry)

                om_names = [_mname(x) for x in (om or [])]
                nm_names = [_mname(x) for x in (nm or [])]
                om_set, nm_set = set(om_names), set(nm_names)
                luna_diffs.append(
                    {
                        "role": role,
                        "class": cls_nm,
                        "status": "added" if om is None else ("removed" if nm is None else "changed"),
                        "old_count": len(om_names),
                        "new_count": len(nm_names),
                        "added_methods": [m for m in nm_names if m not in om_set],
                        "removed_methods": [m for m in om_names if m not in nm_set],
                        "reordered": (om_set == nm_set and om_names != nm_names),
                    }
                )

    old_lin_rvas = dict(old_b.bindings.get("linux_engine_rvas", ()))
    new_lin_rvas = dict(new_b.bindings.get("linux_engine_rvas", ()))
    lin_rva_diff = _diff_named_hex_map(old_lin_rvas, new_lin_rvas)

    def flatten_win64_profile(b: BuildBundle, role: str) -> Dict[str, str]:
        prof = b.bindings.get("win64_engine_profiles", {}).get(role, {})
        flat: Dict[str, str] = {}
        for sec_nm, flist in b.bindings.get("win64_engine_schema", ()):
            sec = prof.get(sec_nm)
            if isinstance(sec, dict):
                for fnm in flist:
                    if fnm in sec:
                        flat[f"{sec_nm}.{fnm}"] = str(sec[fnm])
            elif sec_nm in prof:
                flat[sec_nm] = str(prof[sec_nm])
        for top_k, top_v in prof.items():
            if not isinstance(top_v, dict) and top_k not in flat:
                flat[top_k] = str(top_v)
        return flat

    w_srv_diff = _diff_named_hex_map(
        flatten_win64_profile(old_b, "windows_server"),
        flatten_win64_profile(new_b, "windows_server"),
    )
    w_cli_diff = _diff_named_hex_map(
        flatten_win64_profile(old_b, "windows_client"),
        flatten_win64_profile(new_b, "windows_client"),
    )

    def win64_hooks(b: BuildBundle, role: str) -> Dict[str, str]:
        # The named hooks share one list. Each role resolves the names
        # through its own Lua and engine helper tables, as in codegen.
        bindings = b.bindings
        symbols = {**bindings["win64_inject_helpers"][role], **bindings["win64_lua_symbols"][role]}
        return {h["name"]: symbols[h["name"]] for h in bindings["win64_inject_hooks"]}

    hook_diffs = {
        "linux_inject_hooks": _diff_named_hex_map(
            {h["name"]: old_b.bindings.get("linux_lua_symbols", {}).get(h["name"], old_b.bindings.get("linux_inject_helpers", {}).get(h["name"], "0")) for h in old_b.bindings.get("linux_inject_hooks", ())},
            {h["name"]: new_b.bindings.get("linux_lua_symbols", {}).get(h["name"], new_b.bindings.get("linux_inject_helpers", {}).get(h["name"], "0")) for h in new_b.bindings.get("linux_inject_hooks", ())},
        ),
        "win64_server_lua_hooks": _diff_named_hex_map(
            win64_hooks(old_b, "windows_server"), win64_hooks(new_b, "windows_server"),
        ),
        "win64_client_lua_hooks": _diff_named_hex_map(
            win64_hooks(old_b, "windows_client"), win64_hooks(new_b, "windows_client"),
        ),
        "win64_client_sites": _diff_named_hex_map(
            old_b.bindings["win64_client_exclusive"]["rvas"],
            new_b.bindings["win64_client_exclusive"]["rvas"],
        ),
    }

    return {
        "old_build": old_b.build_id,
        "new_build": new_b.build_id,
        "identities": identities,
        "contract_diffs": contract_diffs,
        "layout_diffs": layout_diffs,
        "luna_method_table_diffs": luna_diffs,
        "changed_counts": {
            "linux_engine_rvas": lin_rva_diff["changed"],
            "win64_server_engine_rvas": w_srv_diff["changed"],
            "win64_client_engine_rvas": w_cli_diff["changed"],
        },
        "symbol_key_diffs": {
            "linux_engine_rvas": {"added": lin_rva_diff["added"], "removed": lin_rva_diff["removed"]},
            "win64_server_engine_rvas": {"added": w_srv_diff["added"], "removed": w_srv_diff["removed"]},
            "win64_client_engine_rvas": {"added": w_cli_diff["added"], "removed": w_cli_diff["removed"]},
        },
        "hook_diffs": hook_diffs,
    }
