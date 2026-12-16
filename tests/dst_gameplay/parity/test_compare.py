"""Exercise the comparison logic without a game installation."""
import unittest

from compare import CASES, compare


def log(mode, changes=None):
    output = {"tag_string": "ok|true", "tag_array": "error|s:bad argument",
              "sparse": "ok|s:1,3,4|4", "one_nil": "ok|nil"}
    output.update(changes or {})
    lines = ["Version: 765779"]
    if mode != "stock":
        jit = "OFF" if mode == "off" else "ON"
        opts = "other" if mode == "toggle" else "other luna-thunk-v2"
        lines.extend([f"[StarveJIT] Injected into DST (JIT={jit})",
                      f"[StarveJIT] Engine opts (Linux Server 765779): {opts}"])
    lines.append("SJPARITY|begin")
    for key in CASES + CASES[::-1]:
        lines.append("SJPARITY|" + key + "|" + output.get(key, "ok"))
    return "\n".join(lines + ["SJPARITY|end"])


class TestComparison(unittest.TestCase):
    def setUp(self):
        diff = {"tag_array": "ok|true", "sparse": "ok|s:1,4,3|1"}
        self.logs = {"stock": log("stock"), "off": log("off", diff), "on": log("on", diff),
                     "toggle": log("toggle", {"sparse": diff["sparse"]})}

    def test_toggle_is_specific(self):
        rows = compare(self.logs)["cases"]
        self.assertEqual(rows["tag_array"]["differs_from_stock"], ["off", "on"])
        self.assertTrue(rows["tag_array"]["toggle_restores_on"])
        self.assertFalse(rows["sparse"]["toggle_restores_on"])
        self.assertFalse(rows["none"]["toggle_restores_on"])

    def test_candidate_and_nil_arity(self):
        self.logs["candidate"] = log("candidate", {"none": "ok|nil"})
        result = compare(self.logs)
        self.assertEqual(result["new"], ["none"])
        self.assertEqual(result["restored"], ["sparse", "tag_array"])
        self.assertEqual(result["differences"], ["none"])

    def test_reject_invalid_evidence(self):
        original = self.logs["on"]
        for bad in (original[:-5], original + "\nSJPARITY|end",
                    original.replace("765779", "765780"),
                    original.replace("JIT=ON", "JIT=OFF"),
                    original.replace("tag_array", "missing"),
                    original.replace("tag_array|ok|true", "tag_array|ok|false", 1),
                    original.replace("luna-thunk-v2", "other")):
            with self.subTest(log=bad), self.assertRaises(ValueError):
                compare(dict(self.logs, on=bad))
        with self.assertRaises(ValueError):
            compare(dict(self.logs, stock=original))


if __name__ == "__main__":
    unittest.main()
