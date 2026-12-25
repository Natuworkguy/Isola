"""Exercise the exact shell launched by Updater, without installing anything."""
import os
from pathlib import Path
import subprocess
import tempfile
import textwrap
import unittest

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "macOS/Sources/Isola/Updater.swift").read_text()
HELPER = textwrap.dedent(SOURCE.split('static let downloadInstaller = #"""', 1)[1].split('"""#', 1)[0])
CURL = r"""#!/bin/bash
set -eu
out=""
url=""
while [ "$#" -gt 0 ]; do
    case "$1" in
        -o) out="$2"; shift 2 ;;
        https://*) url="$1"; shift ;;
        *) shift ;;
    esac
done
printf '%s\n' "$url" >> "$CALLS"
if [[ "$url" = *raw.githubusercontent.com* ]] && [ "$MODE" = rawfail ]; then exit 22; fi
if [ "$MODE" = allfail ]; then exit 22; fi
if [ "$MODE" = mainfail ] && [[ "$url" = */main/install.sh || "$url" = *ref=main ]]; then exit 22; fi
if [ "$MODE" = badraw ] && [[ "$url" = *raw.githubusercontent.com* ]]; then printf '%s' '{"error":"bad response"}' > "$out"; exit 0; fi
cat > "$out" <<'EOF'
#!/usr/bin/env bash
# Isola installer for macOS.
printf '%s\n' "$*" > "$EXECUTED"
exit "${INSTALL_RESULT:-0}"
EOF
"""

class UpdaterTests(unittest.TestCase):
    def run_case(self, mode, channel="dev", installer_result=0):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            curl = root / "curl"
            curl.write_text(CURL)
            curl.chmod(0o755)
            env = dict(os.environ, PATH=f"{root}:{os.environ['PATH']}", MODE=mode,
                       ISOLA_LOG=str(root / "log"), CALLS=str(root / "calls"),
                       EXECUTED=str(root / "executed"), INSTALL_RESULT=str(installer_result))
            result = subprocess.run(["/bin/bash", "-c", HELPER, "isola-update", channel],
                                    env=env, timeout=10)
            calls = (root / "calls").read_text().splitlines()
            executed = (root / "executed").read_text().strip() if (root / "executed").exists() else None
            return result.returncode, calls, executed, (root / "log").read_text()

    def test_raw_download(self):
        code, calls, args, _ = self.run_case("ok")
        self.assertEqual((code, len(calls), args), (0, 1, "--dev"))

    def test_503_uses_api(self):
        code, calls, args, log = self.run_case("rawfail")
        self.assertEqual((code, args), (0, "--dev"))
        self.assertEqual(len(calls), 2)
        self.assertIn("raw.githubusercontent.com", calls[0])
        self.assertIn("api.github.com", calls[1])
        self.assertIn("trying the GitHub API", log)
        self.assertTrue(all("dev" in url for url in calls))

    def test_reject_non_script(self):
        code, calls, args, _ = self.run_case("badraw")
        self.assertEqual((code, len(calls), args), (0, 2, "--dev"))

    def test_no_execution_if_both_fail(self):
        code, calls, args, _ = self.run_case("allfail")
        self.assertEqual((code, len(calls), args), (1, 2, None))

    def test_release_can_fall_back_to_dev_installer(self):
        code, calls, args, _ = self.run_case("mainfail", channel="release")
        self.assertEqual((code, len(calls), args), (0, 3, ""))
        self.assertIn("/dev/install.sh", calls[-1])

    def test_installer_failure_propagates(self):
        code, _, args, _ = self.run_case("rawfail", installer_result=7)
        self.assertEqual((code, args), (7, "--dev"))

if __name__ == "__main__":
    unittest.main()
