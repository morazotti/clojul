# Dirige bin/lia num pseudo-terminal: pty_driver.py HOME BIN 'JSON lista de teclas'
# Imprime a saída bruta do terminal em stdout e o código de saída na última linha.
import json, os, pty, select, sys, time

home, binary, keys = sys.argv[1], sys.argv[2], json.loads(sys.argv[3])
pid, fd = pty.fork()
if pid == 0:
    os.execvpe(binary, [binary], dict(os.environ, HOME=home, TERM="xterm", JULIA_DEPOT_PATH=os.environ.get("JULIA_DEPOT_PATH") or os.path.expanduser("~/.julia")))
out = b""

def drain(secs, until=None):
    global out
    end = time.time() + secs
    while time.time() < end:
        if until and until in out:
            return
        if select.select([fd], [], [], 0.1)[0]:
            try:
                d = os.read(fd, 65536)
            except OSError:
                return
            if not d:
                return
            out += d

drain(60, b"lia> ")           # espera o primeiro prompt
for k in keys:
    mark = len(out)
    os.write(fd, k.encode())
    drain(0.6)
drain(3)
code = None
for _ in range(100):
    try:
        p, st = os.waitpid(pid, os.WNOHANG)
    except ChildProcessError:
        break
    if p:
        code = os.waitstatus_to_exitcode(st); break
    time.sleep(0.1)
else:
    os.kill(pid, 9)
sys.stdout.write(out.decode(errors="replace"))
sys.stdout.write("\n<<EXIT %s>>\n" % code)
