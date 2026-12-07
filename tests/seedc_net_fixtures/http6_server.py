import socket, sys
s = socket.socket(socket.AF_INET6, socket.SOCK_STREAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("::1", int(sys.argv[1])))
s.listen(1)
open(sys.argv[2], "w").close()
c, _ = s.accept()
data = b""
while b"\r\n\r\n" not in data:
    part = c.recv(4096)
    if not part:
        break
    data += part
body = b"ipv6-http-ok"
c.sendall(b"HTTP/1.1 200 OK\r\nContent-Length: " + str(len(body)).encode() +
          b"\r\nConnection: close\r\n\r\n" + body)
c.close()
s.close()
