"""Exercise the metadata launcher with a private POSIX search path."""

import os
from pathlib import Path
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[2]
PROBE = r'''import VersoBlueprint.Process

open Informal.Process

#eval show IO Unit from do
  let some first ← IO.getEnv "VBP_PROBE_BIN" | throw <| IO.userError "missing test bin"
  -- A shell invoked via a symlink reports argv[0]. A bare command here would
  -- still make libuv spawn a child for every missing prefix.
  let args := #["-c", "printf '  %s  ' \"$0\""]
  unless (← runTrimmedCommand? "vbp-probe" args) == some (first ++ "/vbp-probe") do
    throw <| IO.userError "expected the first PATH hit, resolved before launch"
  for cmd in ["vbp-no-exec", "vbp-no-interpreter"] do
    unless (← runTrimmedCommand? cmd #[]) == some "second" do
      throw <| IO.userError s!"{cmd}: unusable file masked the later executable"
  for cmd in ["vbp-fails", "vbp-empty", "vbp-absent"] do
    unless (← runTrimmedCommand? cmd #[]).isNone do
      throw <| IO.userError s!"{cmd}: expected no metadata"
'''


def main() -> None:
    if os.name != "posix":
        return
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        first, second = root / "first bin", root / "second"
        first.mkdir()
        second.mkdir()
        (first / "vbp-probe").symlink_to("/bin/sh")
        for name, script in {
            "vbp-probe": None,
            "vbp-no-exec": "#!/bin/sh\necho first",
            "vbp-no-interpreter": "#!/missing-vbp-interpreter",
            "vbp-fails": "#!/bin/sh\necho failed\nexit 1",
            "vbp-empty": "#!/bin/sh\necho '  '",
        }.items():
            if script is not None:
                (first / name).write_text(script + "\n", encoding="utf-8")
                if name != "vbp-no-exec":
                    (first / name).chmod(0o755)
            (second / name).write_text("#!/bin/sh\necho second\n", encoding="utf-8")
            (second / name).chmod(0o755)
        source = root / "MetadataProbe.lean"
        source.write_text(PROBE, encoding="utf-8")
        path = os.pathsep.join([str(root / "missing"), str(first), str(second), os.environ["PATH"]])
        subprocess.run(
            [ROOT / "scripts/lean-low-priority", "lake", "lean", source],
            cwd=ROOT,
            env=dict(os.environ, PATH=path, VBP_PROBE_BIN=str(first)),
            check=True,
        )


if __name__ == "__main__":
    main()
