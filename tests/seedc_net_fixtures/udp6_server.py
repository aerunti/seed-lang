import socket, sys
s = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM)
s.bind(("::1", int(sys.argv[1])))
open(sys.argv[2], "w").close()
data, peer = s.recvfrom(2048)
s.sendto(b"v6:" + data, peer)
data, peer = s.recvfrom(2048)
s.sendto(b"v6:" + data, peer)
for _ in range(7):
    query, peer = s.recvfrom(4096)
    end = 12
    labels = []
    while query[end] != 0:
        size = query[end]
        labels.append(query[end + 1:end + 1 + size].lower())
        end += size + 1
    end += 5
    qtype = query[end - 4:end - 2]
    if qtype not in (b"\x00\x01", b"\x00\x1c"):
        raise SystemExit("unexpected DNS query type")
    question = query[12:end]
    if qtype == b"\x00\x01":
        answer = b"\xc0\x0c\x00\x01\x00\x01\x00\x00\x00\x3c\x00\x04\x7f\x00\x00\x01"
        flags = b"\x81\x80"
    elif labels == [b"wrong", b"test"]:
        question = b"\x05other\x04test\x00" + question[len(b"\x05wrong\x04test\x00"):]
        answer = (b"\xc0\x0c\x00\x1c\x00\x01\x00\x00\x00\x3c\x00\x10" +
                  socket.inet_pton(socket.AF_INET6, "2001:db8::9"))
        flags = b"\x81\x80"
    elif labels == [b"truncated", b"test"]:
        answer = b""
        flags = b"\x83\x80"
    elif labels == [b"alias", b"test"]:
        cname = b"\x06target\xc0\x12"
        answer = (b"\xc0\x0c\x00\x05\x00\x01\x00\x00\x00\x3c" +
                  len(cname).to_bytes(2, "big") + cname)
        flags = b"\x81\x80"
    else:
        address = "2001:db8::2" if labels == [b"target", b"test"] else "::1" if labels == [b"web", b"test"] else "2001:db8::1"
        answer = (b"\xc0\x0c\x00\x1c\x00\x01\x00\x00\x00\x3c\x00\x10" +
                  socket.inet_pton(socket.AF_INET6, address))
        flags = b"\x81\x80"
    response = (query[:2] + flags + query[4:6] +
                (b"\x00\x00" if labels == [b"truncated", b"test"] else b"\x00\x01") +
                b"\x00\x00\x00\x00" +
                question + answer)
    if labels == [b"localhost"] and qtype == b"\x00\x1c":
        spoof = (query[:2] + b"\x81\x80" + query[4:6] + b"\x00\x01\x00\x00\x00\x00" +
                 question + b"\xc0\x0c\x00\x1c\x00\x01\x00\x00\x00\x3c\x00\x10" +
                 socket.inet_pton(socket.AF_INET6, "2001:db8::dead"))
        rogue = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM)
        rogue.bind(("::1", 0))
        rogue.sendto(spoof, peer)
        rogue.close()
    s.sendto(response, peer)
s.close()
