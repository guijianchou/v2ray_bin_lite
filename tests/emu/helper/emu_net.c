/* Lab DNS + SOCKS5 helper for the ARM guest matrix.
 * Not a plugin runtime component.
 */
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <netinet/in.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/select.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <unistd.h>

static volatile int g_stop = 0;
static void on_term(int sig) { (void)sig; g_stop = 1; }

static int udp_bind(const char *ip, int port) {
	int fd = socket(AF_INET, SOCK_DGRAM, 0);
	int yes = 1;
	struct sockaddr_in addr;
	setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof(yes));
	memset(&addr, 0, sizeof(addr));
	addr.sin_family = AF_INET;
	addr.sin_port = htons((uint16_t)port);
	inet_pton(AF_INET, ip, &addr.sin_addr);
	if (bind(fd, (struct sockaddr *)&addr, sizeof(addr)) < 0) {
		perror("bind udp");
		exit(1);
	}
	return fd;
}

static int tcp_listen(const char *ip, int port) {
	int fd = socket(AF_INET, SOCK_STREAM, 0);
	int yes = 1;
	struct sockaddr_in addr;
	setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof(yes));
	memset(&addr, 0, sizeof(addr));
	addr.sin_family = AF_INET;
	addr.sin_port = htons((uint16_t)port);
	inet_pton(AF_INET, ip, &addr.sin_addr);
	if (bind(fd, (struct sockaddr *)&addr, sizeof(addr)) < 0 || listen(fd, 32) < 0) {
		perror("listen tcp");
		exit(1);
	}
	return fd;
}

static int read_name(const unsigned char *msg, int len, int off, char *out, int outsz) {
	int n = 0, jumped = 0, start = off, hops = 0;
	out[0] = 0;
	while (off < len && hops++ < 20) {
		unsigned char lab = msg[off];
		if (lab == 0) {
			off++;
			break;
		}
		if ((lab & 0xC0) == 0xC0) {
			if (off + 1 >= len) return -1;
			if (!jumped) start = off + 2;
			off = ((lab & 0x3F) << 8) | msg[off + 1];
			jumped = 1;
			continue;
		}
		off++;
		if (off + lab > len || n + lab + 2 >= outsz) return -1;
		if (n) out[n++] = '.';
		memcpy(out + n, msg + off, lab);
		n += lab;
		out[n] = 0;
		off += lab;
	}
	return jumped ? start : off;
}

static int lookup_a(const char *mapfile, const char *qname, char *ip, int ipsz) {
	FILE *fp = fopen(mapfile, "r");
	char line[256], name[128], addr[64];
	if (!fp) return 0;
	while (fgets(line, sizeof(line), fp)) {
		if (sscanf(line, "%127s %63s", name, addr) == 2 && strcasecmp(name, qname) == 0) {
			snprintf(ip, ipsz, "%s", addr);
			fclose(fp);
			return 1;
		}
	}
	fclose(fp);
	return 0;
}

static int build_reply(const unsigned char *req, int reqlen, const char *mapfile,
		unsigned char *out, int outsz) {
	char qname[256], ip[64];
	int qend, i;
	if (reqlen < 12 || outsz < reqlen + 16) return -1;
	qend = read_name(req, reqlen, 12, qname, sizeof(qname));
	if (qend < 0 || qend + 4 > reqlen) return -1;
	memcpy(out, req, reqlen);
	out[2] = 0x81;
	out[3] = 0x80;
	out[6] = 0;
	out[7] = 0;
	if (!lookup_a(mapfile, qname, ip, sizeof(ip))) {
		out[3] = 0x83; /* NXDOMAIN */
		return reqlen;
	}
	out[7] = 1; /* ANCOUNT */
	i = reqlen;
	out[i++] = 0xC0;
	out[i++] = 0x0C;
	out[i++] = 0x00;
	out[i++] = 0x01; /* A */
	out[i++] = 0x00;
	out[i++] = 0x01; /* IN */
	out[i++] = 0x00;
	out[i++] = 0x00;
	out[i++] = 0x00;
	out[i++] = 0x1E; /* TTL 30 */
	out[i++] = 0x00;
	out[i++] = 0x04;
	inet_pton(AF_INET, ip, out + i);
	return i + 4;
}

static void serve_dns(const char *ip, int port, const char *mapfile) {
	int ufd = udp_bind(ip, port);
	int tfd = tcp_listen(ip, port);
	unsigned char buf[2048], reply[2048];
	signal(SIGTERM, on_term);
	signal(SIGINT, on_term);
	while (!g_stop) {
		fd_set rfds;
		int maxfd = ufd > tfd ? ufd : tfd;
		struct timeval tv = {1, 0};
		FD_ZERO(&rfds);
		FD_SET(ufd, &rfds);
		FD_SET(tfd, &rfds);
		if (select(maxfd + 1, &rfds, NULL, NULL, &tv) <= 0) continue;
		if (FD_ISSET(ufd, &rfds)) {
			struct sockaddr_in peer;
			socklen_t plen = sizeof(peer);
			int n = recvfrom(ufd, buf, sizeof(buf), 0, (struct sockaddr *)&peer, &plen);
			int rlen;
			if (n > 0 && (rlen = build_reply(buf, n, mapfile, reply, sizeof(reply))) > 0)
				sendto(ufd, reply, rlen, 0, (struct sockaddr *)&peer, plen);
		}
		if (FD_ISSET(tfd, &rfds)) {
			int cfd = accept(tfd, NULL, NULL);
			if (cfd >= 0) {
				unsigned char lenb[2];
				int n, rlen, qlen;
				if (read(cfd, lenb, 2) == 2) {
					qlen = (lenb[0] << 8) | lenb[1];
					if (qlen > 0 && qlen < (int)sizeof(buf) && read(cfd, buf, qlen) == qlen) {
						rlen = build_reply(buf, qlen, mapfile, reply, sizeof(reply));
						if (rlen > 0) {
							lenb[0] = (rlen >> 8) & 0xFF;
							lenb[1] = rlen & 0xFF;
							n = write(cfd, lenb, 2);
							if (n == 2) write(cfd, reply, rlen);
						}
					}
				}
				close(cfd);
			}
		}
	}
}

static int socks_handshake(int cfd, char *dst, int dstsz, int *dport) {
	unsigned char buf[512];
	int n = read(cfd, buf, sizeof(buf));
	if (n < 3 || buf[0] != 5) return -1;
	buf[0] = 5;
	buf[1] = 0;
	if (write(cfd, buf, 2) != 2) return -1;
	n = read(cfd, buf, sizeof(buf));
	if (n < 10 || buf[0] != 5 || buf[1] != 1) return -1;
	if (buf[3] == 1 && n >= 10) {
		snprintf(dst, dstsz, "%u.%u.%u.%u", buf[4], buf[5], buf[6], buf[7]);
		*dport = (buf[8] << 8) | buf[9];
	} else {
		return -1;
	}
	buf[0] = 5;
	buf[1] = 0;
	buf[2] = 0;
	buf[3] = 1;
	buf[4] = buf[5] = buf[6] = buf[7] = 0;
	buf[8] = 0;
	buf[9] = 0;
	if (write(cfd, buf, 10) != 10) return -1;
	return 0;
}

static void relay(int a, int b) {
	unsigned char buf[2048];
	while (!g_stop) {
		fd_set rfds;
		int maxfd = a > b ? a : b;
		struct timeval tv = {1, 0};
		FD_ZERO(&rfds);
		FD_SET(a, &rfds);
		FD_SET(b, &rfds);
		if (select(maxfd + 1, &rfds, NULL, NULL, &tv) < 0) break;
		if (FD_ISSET(a, &rfds)) {
			int n = read(a, buf, sizeof(buf));
			if (n <= 0 || write(b, buf, n) != n) break;
		}
		if (FD_ISSET(b, &rfds)) {
			int n = read(b, buf, sizeof(buf));
			if (n <= 0 || write(a, buf, n) != n) break;
		}
	}
}

static void serve_socks(const char *ip, int port, const char *mode) {
	int lfd;
	signal(SIGTERM, on_term);
	signal(SIGINT, on_term);
	if (strcmp(mode, "refuse") == 0) {
		while (!g_stop) sleep(1);
		return;
	}
	lfd = tcp_listen(ip, port);
	while (!g_stop) {
		fd_set rfds;
		struct timeval tv = {1, 0};
		int cfd;
		FD_ZERO(&rfds);
		FD_SET(lfd, &rfds);
		if (select(lfd + 1, &rfds, NULL, NULL, &tv) <= 0) continue;
		cfd = accept(lfd, NULL, NULL);
		if (cfd < 0) continue;
		if (strcmp(mode, "blackhole") == 0) {
			/* Accept and never complete the SOCKS handshake. */
			if (fork() == 0) {
				char sink[64];
				while (read(cfd, sink, sizeof(sink)) > 0) {
				}
				close(cfd);
				_exit(0);
			}
			close(cfd);
			continue;
		}
		if (fork() == 0) {
			char dst[64];
			int dport = 0, ufd;
			struct sockaddr_in addr;
			close(lfd);
			if (socks_handshake(cfd, dst, sizeof(dst), &dport) == 0) {
				ufd = socket(AF_INET, SOCK_STREAM, 0);
				memset(&addr, 0, sizeof(addr));
				addr.sin_family = AF_INET;
				addr.sin_port = htons((uint16_t)dport);
				inet_pton(AF_INET, dst, &addr.sin_addr);
				if (connect(ufd, (struct sockaddr *)&addr, sizeof(addr)) == 0)
					relay(cfd, ufd);
				close(ufd);
			}
			close(cfd);
			_exit(0);
		}
		close(cfd);
	}
}

static double now_ms(void) {
	struct timeval tv;
	gettimeofday(&tv, NULL);
	return tv.tv_sec * 1000.0 + tv.tv_usec / 1000.0;
}

static int encode_query(const char *name, unsigned char *out) {
	int i = 12, n = 0;
	const char *p = name;
	memset(out, 0, 12);
	out[0] = 0x12;
	out[1] = 0x34;
	out[2] = 0x01;
	out[5] = 1;
	while (*p) {
		const char *dot = strchr(p, '.');
		int lab = dot ? (int)(dot - p) : (int)strlen(p);
		out[i++] = (unsigned char)lab;
		memcpy(out + i, p, lab);
		i += lab;
		p += lab;
		if (*p == '.') p++;
		n++;
		(void)n;
	}
	out[i++] = 0;
	out[i++] = 0;
	out[i++] = 1;
	out[i++] = 0;
	out[i++] = 1;
	return i;
}

static void parse_answer(const unsigned char *msg, int len, char *ip, int ipsz, int *rcode) {
	int off, an, i;
	char tmp[256];
	ip[0] = 0;
	*rcode = len >= 4 ? (msg[3] & 0x0F) : -1;
	if (len < 12) return;
	an = (msg[6] << 8) | msg[7];
	off = read_name(msg, len, 12, tmp, sizeof(tmp));
	if (off < 0) return;
	off += 4;
	for (i = 0; i < an && off + 12 <= len; i++) {
		int type, rdlen;
		off = read_name(msg, len, off, tmp, sizeof(tmp));
		if (off < 0 || off + 10 > len) return;
		type = (msg[off] << 8) | msg[off + 1];
		rdlen = (msg[off + 8] << 8) | msg[off + 9];
		off += 10;
		if (type == 1 && rdlen == 4 && off + 4 <= len) {
			snprintf(ip, ipsz, "%u.%u.%u.%u", msg[off], msg[off + 1], msg[off + 2], msg[off + 3]);
			return;
		}
		off += rdlen;
	}
}

static int query_one(const char *server, int port, const char *name, int timeout_ms,
		char *ip, int ipsz, double *elapsed) {
	int fd = socket(AF_INET, SOCK_DGRAM, 0);
	struct sockaddr_in addr;
	unsigned char q[512], r[2048];
	int qlen = encode_query(name, q);
	struct timeval tv;
	double t0 = now_ms();
	int n, rcode = -1;
	memset(&addr, 0, sizeof(addr));
	addr.sin_family = AF_INET;
	addr.sin_port = htons((uint16_t)port);
	inet_pton(AF_INET, server, &addr.sin_addr);
	tv.tv_sec = timeout_ms / 1000;
	tv.tv_usec = (timeout_ms % 1000) * 1000;
	setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
	sendto(fd, q, qlen, 0, (struct sockaddr *)&addr, sizeof(addr));
	n = recvfrom(fd, r, sizeof(r), 0, NULL, NULL);
	*elapsed = now_ms() - t0;
	close(fd);
	if (n <= 0) {
		ip[0] = 0;
		return 0;
	}
	parse_answer(r, n, ip, ipsz, &rcode);
	return 1;
}

int main(int argc, char **argv) {
	if (argc >= 5 && strcmp(argv[1], "dns") == 0) {
		serve_dns(argv[2], atoi(argv[3]), argv[4]);
		return 0;
	}
	if (argc >= 5 && strcmp(argv[1], "socks") == 0) {
		serve_socks(argv[2], atoi(argv[3]), argv[4]);
		return 0;
	}
	if (argc >= 6 && strcmp(argv[1], "query") == 0) {
		char ip[64];
		double elapsed = 0;
		int ok = query_one(argv[2], atoi(argv[3]), argv[4], atoi(argv[5]), ip, sizeof(ip), &elapsed);
		printf("ok=%d ms=%.1f ip=%s\n", ok, elapsed, ip[0] ? ip : "-");
		return ok ? 0 : 2;
	}
	fprintf(stderr, "usage: emu_net dns IP PORT MAP | socks IP PORT MODE | query IP PORT NAME TIMEOUT_MS\n");
	return 1;
}
