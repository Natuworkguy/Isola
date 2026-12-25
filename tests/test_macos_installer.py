import os, subprocess, tempfile, pathlib, tarfile
installer=pathlib.Path(__file__).resolve().parents[1] / "install.sh"
sha="1"*40
for mode in ("archive", "clone", "failure"):
    with tempfile.TemporaryDirectory() as tmp:
        root=pathlib.Path(tmp)
        bin=root/"bin"; bin.mkdir()
        dest=root/"dest"; dest.mkdir()
        old=dest/"Isola.app"; old.mkdir(); (old/"original").write_text("old")
        fake=root/"fixture"/"Isola-test"/"macOS"; fake.mkdir(parents=True)
        build=fake/"build_app.sh"
        build.write_text('#!/bin/bash\nmkdir -p build/Isola.app\nprintf "%s %s" "$ISOLA_COMMIT" "$ISOLA_CHANNEL" > build/Isola.app/stamp\n')
        build.chmod(0o755)
        tar=root/"source.tar.gz"
        with tarfile.open(tar,"w:gz") as z: z.add(fake.parent,arcname="Isola-test")
        mocks={
            "uname":'echo Darwin',
            "sw_vers":'echo 27.0',
            "xcode-select":'exit 0',
            "xcrun":'exit 0',
            "osascript":'exit 0',
            "sleep":'exit 0',
            "pkill":'exit 0',
            "open":'exit 0',
            "xattr":'exit 0',
            "ditto":'cp -a "$1" "$2"',
            "curl":r'''
out=""; url=""
while [ "$#" -gt 0 ]; do
 case "$1" in -o) out="$2"; shift 2;; https://*) url="$1"; shift;; *) shift;; esac
done
if [[ "$url" == *api.github.com* ]]; then printf '%s' "$SHA"; exit 0; fi
if [ "$MODE" = archive ]; then cp "$FIXTURE_TAR" "$out"; else exit 22; fi
''',
            "git":r'''
if [ "$1" = clone ]; then
 [ "$MODE" = clone ] || exit 1
 for last in "$@"; do :; done
 cp -a "$FIXTURE" "$last"
elif [ "$1" = "-C" ]; then printf '%s\n' "$SHA"; else exit 1; fi
'''
        }
        for cmd, body in mocks.items():
            p=bin/cmd; p.write_text("#!/bin/bash\n"+body+"\n"); p.chmod(0o755)
        env=dict(os.environ,PATH=f"{bin}:{os.environ['PATH']}",ISOLA_DEST=str(dest),MODE=mode,SHA=sha,FIXTURE=str(fake.parent),FIXTURE_TAR=str(tar))
        r=subprocess.run(["bash",str(installer),"--dev"],env=env,capture_output=True,text=True)
        if mode=="failure":
            assert r.returncode != 0 and (old/"original").exists(), r
        else:
            assert r.returncode==0 and (old/"stamp").read_text()==f"{sha} dev", r
        print(mode, "passed")
