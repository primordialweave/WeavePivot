from pathlib import Path
import datetime
import hashlib
import json
import os
import platform
import statistics
import subprocess
import sys
import tempfile
import time

root = Path(__file__).resolve().parent
binary = Path(sys.argv[1]).resolve()
if not binary.is_file():
    raise SystemExit("Provide the Release .app/Contents/MacOS/WeavePivot as the argument")

def command(*args):
    return subprocess.check_output(args, text=True).strip()

def exclusive(child=None):
    r = subprocess.run(["/usr/bin/pgrep", "-x", "WeavePivot"], stdout=subprocess.PIPE, text=True)
    if r.returncode not in (0,1):
        raise RuntimeError("Process check failed")
    seen=set(map(int, r.stdout.split()))
    if seen != ({child.pid} if child is not None else set()):
        raise RuntimeError("Concurrent WeavePivot or measurement process missing; no third-party process will be stopped")

def append(value):
    line=json.dumps(value, ensure_ascii=False, sort_keys=True)
    with (root/"samples.jsonl").open("a") as f:
        print(line,file=f, flush=True)
    if "at_second" not in value:
        print(line, flush=True)

def until(deadline):
    while (remainder:=deadline-time.monotonic())>0:
        time.sleep(min(1.0,remainder))

def snapshot(number,tu):
    start=time.monotonic()
    row=json.loads(command(str(root/"cpu_sample"),str(number)))
    end=time.monotonic()
    return (start+end)/2, {k:row[k]*tu for k in ("user_raw","system_raw")},row

if (root/"samples.jsonl").exists() or (root/"summary.json").exists():
    raise SystemExit("Prior run exists in the evidence directory; choose a fresh directory")
subprocess.run(["/usr/bin/xcrun","clang","-O2","-Wall","-Wextra",str(root/"cpu_sample.c"),"-o",str(root/"cpu_sample")],check=True)
cal=json.loads(command(str(root/"cpu_sample")))
tu=(cal["tb_numerator"]/cal["tb_denominator"])/1e9
if abs(cal["self_process_clock_seconds"]-cal["raw_times_timebase_seconds"])>.002:
    raise SystemExit("Clock calibration failed")
(root/"calibration.json").write_text(json.dumps(cal,indent=2)+"\n")
exclusive()
append(dict(kind="method", start=datetime.datetime.now().astimezone().isoformat(), macos=platform.mac_ver()[0], arch=platform.machine(), binary_sha256=hashlib.sha256(binary.read_bytes()).hexdigest(), ready_seconds=30, continuous_seconds=30, sample_period_seconds=1, clock="proc_pidinfo(PROC_PIDTASKINFO) user + system in Mach absolute ticks / monotonic wall time", threshold_percent=.5, calibration=cal))
runs=[]
for n in range(1,4):
    home=Path(tempfile.mkdtemp(prefix=f"run-{n}-",dir=root))
    tmp=home/"tmp"
    tmp.mkdir(mode=0o700)
    for folder in ("Library/Application Support","Library/Preferences","Library/Caches"):
        (home/folder).mkdir(mode=0o700,parents=True,exist_ok=True)
    env={**os.environ,"HOME":str(home),"CFFIXED_USER_HOME":str(home),"TMPDIR":str(tmp)+"/"}
    exclusive()
    app=subprocess.Popen([str(binary)],env=env,cwd=home,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
    t_start=time.monotonic()
    try:
        append(dict(kind="launched",run=n,pid=app.pid,unique_home=home.name))
        until(t_start+30)
        exclusive(app)
        if app.poll() is not None: raise RuntimeError("Release exited during settling interval")
        # Verifies that the app created its normal persistence in this run's dedicated profile.
        support = home/"Library/Application Support/WeavePivot"
        if not support.is_dir(): raise RuntimeError("Missing app-owned, per-run application support directory")
        anchor=time.monotonic()
        for i in range(31):
            until(anchor+i)
            tick,secs,raw=snapshot(app.pid,tu)
            if i==0:
                base=tick
                base_user=secs["user_raw"];base_system=secs["system_raw"]
            elapsed=tick-base
            u=secs["user_raw"]-base_user;s=secs["system_raw"]-base_system
            append(dict(run=n,at_second=i,wall_s=elapsed,cumulative_delta_user_s=u,cumulative_delta_sys_s=s,**raw))
        exclusive(app)
        if app.poll() is not None: raise RuntimeError("Release exited during sample")
        pct=100*(u+s)/elapsed
        run=dict(kind="run",run=n,wall_s=elapsed,settled_s=base-t_start,user_s=u,system_s=s,cpu_s=u+s,cpu_percent=pct,strictly_below_threshold=pct<.5)
        runs.append(run)
        append(run)
    finally:
        if app.poll() is None:
            app.terminate() # Only this Popen child PID.
            try: app.wait(timeout=7)
            except subprocess.TimeoutExpired:
                app.kill()
                app.wait(timeout=2)
        until(time.monotonic()+.25)
        append(dict(kind="stopped",run=n,pid=app.pid,returncode=app.returncode))
values=[r["cpu_percent"] for r in runs]
summary=dict(runs=runs,min_percent=min(values),median_percent=statistics.median(values),max_percent=max(values),passed=sum(r['strictly_below_threshold'] for r in runs),total=len(runs),all_below_0_5pct=all(v<.5 for v in values))
exclusive()
(root/"summary.json").write_text(json.dumps(summary,indent=2)+"\n")
print(json.dumps(summary),flush=True)
