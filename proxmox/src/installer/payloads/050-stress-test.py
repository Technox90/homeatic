import datetime, glob, os, signal, subprocess, sys, time, tempfile, shutil

duration = int(sys.argv[1]) * 60
workers = int(sys.argv[2])
path = sys.argv[3]
mode, limit, target = sys.argv[4], int(sys.argv[5]), sys.argv[6]
workdir = None
interrupted = False
process = None
def stop(signum, frame):
    global interrupted
    interrupted = True
for sig in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
    signal.signal(sig, stop)

def cpu():
    with open("/proc/stat") as f:
        v = list(map(int, f.readline().split()[1:9]))
    return sum(v), v[3] + v[4]

def meminfo():
    with open("/proc/meminfo") as f:
        m = {line.split(":")[0]: int(line.split()[1]) for line in f if ":" in line}
    return m

def memory():
    m = meminfo()
    total = m["MemTotal"]
    return 100 * (total-m["MemAvailable"])/total

def temperature():
    values = []
    for name in glob.glob("/sys/class/hwmon/hwmon*/temp*_input"):
        try:
            with open(name) as f:
                t = int(f.read()) / 1000
            if 0 < t < 150:
                values.append(t)
        except (OSError, ValueError):
            pass
    return max(values, default=None)

with open(path, "a", buffering=1) as log:
    def emit(line):
        print(line, flush=True)
        print(line, file=log, flush=True)
    emit(f"{mode}-STRESSTEST | {datetime.datetime.now().isoformat(timespec='seconds')} | {os.uname().nodename}")
    emit(f"Dauer: {duration}s | Temperaturgrenze: {limit} C | Temperatur: Maximum verfügbarer hwmon-Sensoren")
    start = time.monotonic()
    peak_cpu = peak_ram = 0.0
    peak_temp = None
    count = 0
    status = "FEHLER"
    try:
        previous = cpu()
        initial_temp = temperature()
        if initial_temp is None:
            raise RuntimeError("Keine Temperatursensoren verfügbar; sicherer Teststart verweigert.")
        if initial_temp >= limit:
            raise RuntimeError("Temperaturgrenze bereits erreicht.")
        if memory() >= 95:
            raise RuntimeError("RAM-Sicherheitsgrenze bereits erreicht.")
        args = ["nice", "-n", "15", "stress-ng", "--timeout", f"{duration}s", "--metrics-brief"]
        if mode == "CPU":
            args += ["--cpu", str(workers)]
        elif mode == "RAM":
            mib = min(8192, meminfo()["MemAvailable"] // 2048)
            if mib < 128:
                raise RuntimeError("Zu wenig freier RAM.")
            args += ["--vm", "1", "--vm-bytes", f"{mib}M", "--vm-keep", "--verify"]
            emit(f"RAM-Testgröße: {mib} MiB")
        elif mode == "DISK":
            target = os.path.realpath(target)
            if not os.path.isdir(target) or target.startswith(("/dev/", "/proc/", "/sys/", "/run/")) or target == "/":
                raise RuntimeError("Ungültiges Testverzeichnis.")
            fs = subprocess.check_output(["findmnt", "-n", "-o", "FSTYPE", "-T", target], text=True).strip()
            if fs not in {"ext4", "xfs", "btrfs", "zfs", "f2fs"}:
                raise RuntimeError(f"Nur lokale Dateisysteme unterstützt: {fs}")
            if shutil.disk_usage(target).free < 3 * 1024**3:
                raise RuntimeError("Mindestens 3 GiB freier Speicher erforderlich.")
            workdir = tempfile.mkdtemp(prefix=".pve-stress-", dir=target)
            args += ["--hdd", "1", "--hdd-bytes", "1G", "--temp-path", workdir, "--verify"]
            emit(f"Festplattentest: {target} | {fs} | 1 GiB Testdatei")
        process = subprocess.Popen(args, stdout=log, stderr=subprocess.STDOUT, start_new_session=True)
        while not interrupted and process.poll() is None:
            time.sleep(1)
            elapsed = time.monotonic()-start
            current = cpu()
            delta = current[0]-previous[0]
            usage = 100*(1-(current[1]-previous[1])/delta) if delta > 0 else 0
            previous = current
            ram = memory()
            temp = temperature()
            peak_cpu = max(peak_cpu, usage)
            peak_ram = max(peak_ram, ram)
            count += 1
            if temp is not None:
                peak_temp = max(peak_temp if peak_temp is not None else temp, temp)
            temp_text = f"{temp:.1f} C" if temp is not None else "n/a"
            bar = "#" * min(20, max(0, int(usage/5)))
            emit(f"{datetime.datetime.now():%H:%M:%S} | {min(int(elapsed),duration):4d}/{duration}s | CPU [{bar:<20}] {usage:5.1f}% | RAM {ram:5.1f}% | Temp {temp_text} | Load {os.getloadavg()[0]:.2f}")
            if temp is None:
                status = "SENSORABBRUCH"
                break
            if temp >= limit:
                status = "TEMPERATURABBRUCH"
                break
            if ram >= 95:
                status = "RAM-SICHERHEITSABBRUCH"
                break
            if elapsed >= duration+5:
                status = "ZEITLIMIT"
                break
        else:
            status = "ABGEBROCHEN" if interrupted else ("OK" if process.returncode == 0 else "FEHLER")
    except (OSError, RuntimeError, subprocess.SubprocessError) as exc:
        emit(f"Fehler: {exc}")
    finally:
        if process is not None and process.poll() is None:
            try:
                os.killpg(process.pid, signal.SIGTERM)
                process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                os.killpg(process.pid, signal.SIGKILL)
                process.wait()
            except ProcessLookupError:
                pass
        if workdir is not None:
            shutil.rmtree(workdir)
        emit(f"Ergebnis: {status} | Messwerte: {count} | CPU max: {peak_cpu:.1f}% | RAM max: {peak_ram:.1f}% | Temp max: {peak_temp if peak_temp is not None else 'n/a'}")
        emit(f"Bericht: {path}")
sys.exit(0 if status == "OK" else 1)
