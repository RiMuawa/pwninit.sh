#!/usr/bin/env python3
from pwn import *

exe = ELF("./__BIN_NAME__", checksec=False)
libc = ELF("./__LIBC_NAME__", checksec=False)
ld = "./__LD_NAME__"

context.binary = exe
context.log_level = "debug"

def start(argv=[], *a, **kw):
    if args.GDB:
        return gdb.debug([exe.path] + argv, gdbscript=gdbscript, *a, **kw)
    elif args.REMOTE:
        host = args.HOST or "127.0.0.1"
        port = int(args.PORT or 1337)
        return remote(host, port)
    else:
        return process([exe.path] + argv, *a, **kw)

gdbscript = """
continue
""".strip()

io = start()
io.interactive()