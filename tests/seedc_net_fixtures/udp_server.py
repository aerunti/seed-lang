import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(("127.0.0.1", int(sys.argv[1])))
open(sys.argv[2], "w").close()
for request_index in range(2):
    data, peer = s.recvfrom(2048)
    if request_index == 0:
        open(sys.argv[2] + ".request", "wb").write(data)
    s.sendto(b"\x12\x34" + data, peer)
s.close()
