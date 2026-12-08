# emu.py - drive the ZEsarUX emulator (GPL) for the installer's tests (GPLv3).
#
#   python3 tools/installer/emu/emu.py start [DIR [CDIR]]  fresh cards (DIR's files
#                                              copied onto D:, CDIR's onto C:), boot to NextBASIC
#   python3 tools/installer/emu/emu.py restart [DIR [CDIR]]  the same, on the cards as they are
#   python3 tools/installer/emu/emu.py STEP...          one session of steps
#   python3 tools/installer/emu/emu.py stop
#
# Environment: EMU (work folder, default tools/installer/build/emu_out: the cards
# card0.mmc = C:, card1.mmc = D:, emu.log, emu.pid), EMUREF (the clean cards
# card0.orig = the NextZXOS distro and card1.orig = an empty FAT card,
# default /home/claude/chernandezba/bc), ZESARUX (the binary), EMUPORT (ZRCP
# port, default 10712: not the shared harness's 10000).
# Steps: "w:TEXT" wait (60 s, or "w90:TEXT") until the screen shows TEXT,
# "k:TEXT" type TEXT, "e" ENTER, "c:N" caps shift + key N (5-8 = the cursor
# keys, space = BREAK), "x:N" key code N (ZEsarUX util_teclas), "s:N" sleep,
# "o" print the screen, "p:FILE.png" a screenshot, "!:TEXT" fail if the screen shows TEXT.  NextZXOS
# under ZEsarUX sometimes leaves interrupts off after COPY: they are forced
# on after each key and while waiting (docs/progress/installer.md).
import os, socket, subprocess, sys, time
here = os.path.dirname(os.path.abspath(__file__))
W = os.environ.get('EMU', os.path.join(here, '..', 'build', 'emu_out'))
REF = os.environ.get('EMUREF', '/home/claude/ref/zesarux/src')   # tbblue.mmc: the bundled NextZXOS card
ZX = os.environ.get('ZESARUX', '/home/claude/ref/zesarux/src/zesarux')
PORT = int(os.environ.get('EMUPORT', '10712'))
pidf = os.path.join(W, 'emu.pid')

def stop():
    if os.path.exists(pidf):
        try: os.kill(int(open(pidf).read()), 15)
        except (ProcessLookupError, ValueError): pass
        os.remove(pidf); time.sleep(1)

def conn():
    for _ in range(60):
        try: s = socket.create_connection(('127.0.0.1', PORT)); break
        except OSError: time.sleep(1)
    else: sys.exit('emu: no ZRCP on port %d' % PORT)
    s.settimeout(60)
    def c(x=None):
        if x is not None: s.sendall(x.encode() + b'\n')
        b = b''
        while not b.endswith(b'command> '): b += s.recv(65536)
        return b[:-9].decode('latin1')
    c(); return c

def run(steps, c):
    ocr = lambda: c('get-ocr')
    ei = lambda: (c('set-register IFF1=1'), c('set-register IFF2=1'))
    def key(k, caps=False):
        if caps: c('send-keys-event %d 1' % (128 + 7))
        c('send-keys-event %d 1' % k); time.sleep(0.15); c('send-keys-event %d 0' % k)
        if caps: c('send-keys-event %d 0' % (128 + 7))
        time.sleep(0.3); ei()
    for st in steps:
        op, _, arg = st.partition(':')
        if op.startswith('w'):
            t0, lim = time.time(), int(op[1:] or 60)
            while arg not in ocr():
                if time.time() - t0 > lim: print('TIMEOUT waiting for', arg); print(ocr()); sys.exit(1)
                ei(); time.sleep(1)
            t, p = ocr(), None          # then until the screen stands still: the program is
            while t != p: time.sleep(1.5); p, t = t, ocr()   # in its key loop (a key sent earlier is lost)
        elif op == '!':
            if arg in ocr(): print('UNEXPECTED', arg); print(ocr()); sys.exit(1)
        elif op == 'k': c('send-keys-string 120 ' + arg); time.sleep(0.3); ei()
        elif op == 'e': c('send-keys-ascii 150 13'); time.sleep(0.3); ei()
        elif op == 'c': key(128 if arg == ' ' else ord(arg), True)
        elif op == 'x': key(int(arg))
        elif op == 's': time.sleep(float(arg))
        elif op == 'p':                 # a screenshot, e.g. of the Browser (64 columns: no OCR)
            b = os.path.join(W, 'shot.bmp'); c('save-screen ' + b)
            subprocess.check_call(['python3', '-c', 'import sys; from PIL import Image; Image.open(sys.argv[1]).save(sys.argv[2])', b, arg])
        elif op == 'o': print('\n'.join(l for l in ocr().split('\n') if l.strip())); print('-----')
        else: sys.exit('emu: bad step ' + st)

a = sys.argv[1:]
if a == ['stop']: stop()
elif a[:1] in (['start'], ['restart']):
    stop(); os.makedirs(W, exist_ok=True)
    m = os.path.join(W, 'card0.mmc')       # C: = the bundled card; DIR's files go into C:/inst
    if a[0] == 'start': subprocess.check_call(['cp', os.path.join(REF, 'tbblue.mmc'), m])
    env = dict(os.environ, MTOOLS_SKIP_CHECK='1')
    if a[0] == 'start' and a[1:] and os.listdir(a[1]):
        subprocess.call(['mmd', '-i', m + '@@1M', '::/inst'], env=env)
        subprocess.check_call(['mcopy', '-o', '-s', '-i', m + '@@1M'] + [os.path.join(a[1], f) for f in sorted(os.listdir(a[1]))] + ['::/inst/'], env=env)
    p = subprocess.Popen([ZX, '--noconfigfile', '--machine', 'TBBlue', '--mmc-file', os.path.join(W, 'card0.mmc'),
        '--enable-mmc', '--enable-divmmc-ports',
        '--vo', 'null', '--ao', 'null', '--enable-remoteprotocol', '--remoteprotocol-port', str(PORT),
        '--fastwelcomemessage', '--nowelcomemessage'], stdout=open(os.path.join(W, 'emu.log'), 'w'),
        stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL, start_new_session=True, cwd=REF)
    open(pidf, 'w').write(str(p.pid))
    c, t0 = conn(), time.time()       # no forced interrupts while it boots
    while 'Logical drives' not in c('get-ocr'):
        if time.time() - t0 > 120: sys.exit('emu: no NextZXOS menu')
        time.sleep(2)
    for _ in range(5):                  # L = Command Line (NextBASIC), once the menu takes keys
        time.sleep(3); c('send-keys-ascii 300 108'); time.sleep(3)
        if 'Logical drives' not in c('get-ocr'): break
    else: sys.exit('emu: the menu took no key')
else: run(a, conn())
