import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(("127.0.0.1", int(sys.argv[1])))
open(sys.argv[2], "w").close()
for _ in range(6):
    query, peer = s.recvfrom(4096)
    end = 12
    labels = []
    while query[end] != 0:
        size = query[end]
        labels.append(query[end + 1:end + 1 + size].lower())
        end += size + 1
    end += 5
    question = query[12:end]
    qtype = query[end - 4:end - 2]
    if labels == [b"alias", b"test"]:
        cname = b"\x06target\x04test\x00"
        answer = (b"\xc0\x0c\x00\x05\x00\x01\x00\x00\x00\x3c" +
                  len(cname).to_bytes(2, "big") + cname)
    elif qtype == b"\x00\x1c":
        answer = (b"\xc0\x0c\x00\x1c\x00\x01\x00\x00\x00\x3c\x00\x10" +
                  socket.inet_pton(socket.AF_INET6, "::1"))
    else:
        answer = b"\xc0\x0c\x00\x01\x00\x01\x00\x00\x00\x3c\x00\x04\x7f\x00\x00\x01"
    response = (query[:2] + b"\x81\x80" + query[4:6] + b"\x00\x01\x00\x00\x00\x00" +
                question + answer)
    if labels == [b"localhost"] and qtype == b"\x00\x01":
        spoof = (query[:2] + b"\x81\x80" + query[4:6] + b"\x00\x01\x00\x00\x00\x00" +
                 question + b"\xc0\x0c\x00\x01\x00\x01\x00\x00\x00\x3c\x00\x04\x0a\x00\x00\x01")
        rogue = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        rogue.bind(("127.0.0.1", 0))
        rogue.sendto(spoof, peer)
        rogue.close()
    s.sendto(response, peer)
s.close()
