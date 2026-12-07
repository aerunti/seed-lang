import socket, sys
s = socket.socket()
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", int(sys.argv[1])))
s.listen(4)
open(sys.argv[2], "w").close()
for _ in range(10):
    c, _ = s.accept()
    data = b""
    while b"\r\n\r\n" not in data:
        part = c.recv(4096)
        if not part:
            break
        data += part
    path = data.split(b" ", 2)[1]
    if path == b"/redirect" or path == b"/cross-redirect":
        body = b"redirecting"
        location = b"../remote" if path == b"/redirect" else b"http://outside.test/"
        response = b"HTTP/1.1 302 Found\r\nLocation: " + location + b"\r\nContent-Length: " + str(len(body)).encode() + b"\r\nConnection: close\r\n\r\n" + body
    elif path == b"/remote":
        body = b"remote-ok"
    elif path == b"/start":
        body = b"<a href='/next'>next</a><a href='https://outside.test/'>outside</a><a href='/next'>again</a>"
    else:
        body = b"<p>last page</p>"
    if path != b"/redirect" and path != b"/cross-redirect":
        response = b"HTTP/1.1 200 OK\r\nContent-Length: " + str(len(body)).encode() + b"\r\nConnection: close\r\n\r\n" + body
    c.sendall(response)
    c.close()
s.close()
