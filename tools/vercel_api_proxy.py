"""Vercel API reachability helper for publish_site.ps1.

本机校园网会把 api.vercel.com 解析到 76.76.21.21，而该 IP 不可达；
Vercel 官网的 64.239.x 边缘 IP 可达，并能用 Host: api.vercel.com 正常服务。
这个本地 CONNECT 代理只重映射 api.vercel.com，其它流量原样转发，
不改 hosts、不改系统代理。publish_site.ps1 在直连不可达时自动拉起它。
"""
# 【跨文件】上游：— ｜ 下游：— ｜ 总览：docs/PROJECT_MAP.md



import select
import socket
import threading

LISTEN = ("127.0.0.1", 8899)
REMAP = {"api.vercel.com": "64.239.109.65"}
BUFSIZE = 65536


def _pipe(a, b):
    try:
        while True:
            r, _, _ = select.select([a, b], [], [], 30)
            if not r:
                break
            for s in r:
                data = s.recv(BUFSIZE)
                if not data:
                    return
                (b if s is a else a).sendall(data)
    except OSError:
        pass
    finally:
        for s in (a, b):
            try:
                s.close()
            except OSError:
                pass


def _handle(conn):
    try:
        head = b""
        while b"\r\n\r\n" not in head and len(head) < 8192:
            chunk = conn.recv(1024)
            if not chunk:
                return
            head += chunk
        first = head.split(b"\r\n", 1)[0].decode("ascii", "replace")
        method, target, _ = first.split(" ", 2)
        if method.upper() != "CONNECT":
            conn.sendall(b"HTTP/1.1 405 Method Not Allowed\r\n\r\n")
            return
        host, port = target.rsplit(":", 1)
        ip = REMAP.get(host.lower(), host)
        upstream = socket.create_connection((ip, int(port)), timeout=20)
        conn.sendall(b"HTTP/1.1 200 Connection Established\r\n\r\n")
        threading.Thread(target=_pipe, args=(conn, upstream), daemon=True).start()
    except Exception:
        try:
            conn.close()
        except OSError:
            pass


def main():
    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind(LISTEN)
    srv.listen(32)
    print("vercel api proxy listening on 127.0.0.1:8899", flush=True)
    while True:
        conn, _ = srv.accept()
        threading.Thread(target=_handle, args=(conn,), daemon=True).start()


if __name__ == "__main__":
    main()
