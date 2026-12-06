#!/usr/bin/env python3
"""A TCP proxy that can misbehave on demand, for testing reconnects.

    flaky_proxy.py <listen-port> <target-host> <target-port> <control-dir>

Touch <control-dir>/drop to cut every open connection (the file is then removed).
While <control-dir>/freeze exists, nothing is relayed in either direction, but
sockets stay open: like a router that has silently forgotten the connection.
"""
import asyncio, os, sys

listen_port, host, port, control = int(sys.argv[1]), sys.argv[2], int(sys.argv[3]), sys.argv[4]
os.makedirs(control, exist_ok=True)
conns = set()

def frozen():
    return os.path.exists(os.path.join(control, "freeze"))

async def pipe(reader, writer):
    try:
        while True:
            data = await reader.read(65536)
            if not data:
                break
            while frozen():
                await asyncio.sleep(0.05)
            writer.write(data)
            await writer.drain()
    except Exception:
        pass
    finally:
        try: writer.close()
        except Exception: pass

async def handle(cr, cw):
    try:
        sr, sw = await asyncio.open_connection(host, port)
    except Exception:
        cw.close(); return
    pair = (cw, sw)
    conns.add(pair)
    await asyncio.gather(pipe(cr, sw), pipe(sr, cw))
    conns.discard(pair)

async def watch():
    drop = os.path.join(control, "drop")
    while True:
        if os.path.exists(drop):
            os.remove(drop)
            for cw, sw in list(conns):
                for w in (cw, sw):
                    try:
                        w.transport.abort()
                    except Exception:
                        pass
            conns.clear()
        await asyncio.sleep(0.05)

async def main():
    server = await asyncio.start_server(handle, "127.0.0.1", listen_port)
    async with server:
        await asyncio.gather(server.serve_forever(), watch())

asyncio.run(main())
