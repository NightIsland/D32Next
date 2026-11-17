// tools/dw/dwsrv.cpp - tools/dw/dwserver.h as a TCP DriveWire server for
// XRoar's Becker port (D32Next P1, GPLv3): the reference runs of the becker
// gate get exactly the replies the testbench server gives.
//   dwsrv [-p PORT] [-i INIT] [-l LOG] [-o X0OUT] X0 [X1 ...]
// Listens on 127.0.0.1:PORT (default 65504, XRoar's default becker-port),
// serves one connection until the client closes it, then writes drive 0 to
// X0OUT (if given).  Build: c++ -O2 -o dwsrv dwsrv.cpp
#include "dwserver.h"
#include <arpa/inet.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <sys/socket.h>
#include <unistd.h>
#include <cstdlib>
#include <cstring>

int main(int argc, char **argv) {
	DwServer s;
	int port = 65504, opt, nd = 0;
	const char *x0out = nullptr;
	while ((opt = getopt(argc, argv, "p:i:l:o:")) != -1) {
		if (opt == 'p') port = atoi(optarg);
		else if (opt == 'i') s.init = strtoul(optarg, nullptr, 0);
		else if (opt == 'l') s.log = fopen(optarg, "w");
		else if (opt == 'o') x0out = optarg;
		else return 2;
	}
	for (; optind < argc && nd < 4; optind++, nd++)
		if (!s.load(nd, argv[optind])) { fprintf(stderr, "dwsrv: can't read %s\n", argv[optind]); return 1; }
	int ls = socket(AF_INET, SOCK_STREAM, 0), one = 1;
	setsockopt(ls, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
	sockaddr_in a = {};
	a.sin_family = AF_INET; a.sin_port = htons(port); a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
	if (bind(ls, (sockaddr *)&a, sizeof a) < 0 || listen(ls, 1) < 0) { perror("dwsrv"); return 1; }
	int fd = accept(ls, nullptr, nullptr);
	setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof one);
	uint8_t buf[512];
	ssize_t k;
	while ((k = recv(fd, buf, sizeof buf, 0)) > 0) {
		for (ssize_t i = 0; i < k; i++) s.rx(buf[i]);
		std::vector<uint8_t> o(s.out.begin(), s.out.end());
		s.out.clear();
		for (size_t w = 0; w < o.size(); ) { ssize_t r = send(fd, o.data() + w, o.size() - w, 0); if (r <= 0) break; w += r; }
	}
	if (s.log) fprintf(s.log, "# %lu commands, %lu sector reads, %lu writes\n", s.ncmd, s.nread, s.nwrite), fclose(s.log);
	if (x0out && !s.save(0, x0out)) { fprintf(stderr, "dwsrv: can't write %s\n", x0out); return 1; }
	return 0;
}
