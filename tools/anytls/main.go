// Merlin client overlay for anytls-go v0.0.13. Protocol/session code stays upstream.
package main

import (
	"anytls/proxy"
	"anytls/util"
	"context"
	"crypto/sha256"
	"crypto/tls"
	"crypto/x509"
	"flag"
	"fmt"
	"net"
	"net/url"
	"os"
	"time"

	"github.com/sirupsen/logrus"
)

var passwordSha256 []byte

func main() {
	socks := flag.String("socks", "127.0.0.1:1080", "SOCKS5 listen address (IPv4)")
	legacyListen := flag.String("l", "", "Compatibility alias for -socks")
	nat := flag.String("nat", "", "TCP REDIRECT listen address (IPv4)")
	server := flag.String("s", "", "Server address or anytls:// link")
	sni := flag.String("sni", "", "Certificate hostname; defaults to server hostname")
	password := flag.String("p", "", "Password")
	insecure := flag.Bool("insecure", false, "Explicitly disable certificate verification")
	caFile := flag.String("ca", "", "Additional trusted PEM CA file")
	minimumIdle := flag.Int("m", 5, "Reserved min idle session")
	version := flag.Bool("version", false, "Print version and exit")
	shortVersion := flag.Bool("v", false, "Print version and exit")
	flag.Parse()
	if *version || *shortVersion {
		fmt.Println("AnyTLS v0.0.13-merlin.1 (Go 1.23; verified TLS)")
		return
	}
	if *legacyListen != "" {
		*socks = *legacyListen
	}
	if u, err := url.Parse(*server); err == nil && u.Scheme == "anytls" {
		*server = u.Host
		if u.User != nil {
			*password = u.User.Username()
		}
		if *sni == "" {
			*sni = u.Query().Get("sni")
		}
	}
	host, _, err := net.SplitHostPort(*server)
	if err != nil || *password == "" {
		logrus.Fatal("Set a valid -s host:port and nonempty -p password")
	}
	if *sni == "" {
		*sni = host
	}
	if ip := net.ParseIP(host); ip != nil && ip.To4() == nil {
		logrus.Fatal("This Merlin build supports IPv4 only")
	}
	roots, err := x509.SystemCertPool()
	if roots == nil {
		roots = x509.NewCertPool()
	}
	if *caFile != "" {
		pem, readErr := os.ReadFile(*caFile)
		if readErr != nil || !roots.AppendCertsFromPEM(pem) {
			logrus.Fatal("Cannot load trusted CA file: ", *caFile)
		}
	}
	if !*insecure && (err != nil || len(roots.Subjects()) == 0) {
		logrus.Warn("No system CA certificates found; TLS verification will fail until a trusted CA bundle is installed")
	}
	config := &tls.Config{ServerName: *sni, RootCAs: roots, InsecureSkipVerify: *insecure, MinVersion: tls.VersionTLS12}
	if *insecure {
		logrus.Warn("Certificate verification explicitly disabled")
	}
	sum := sha256.Sum256([]byte(*password))
	passwordSha256 = sum[:]
	ctx := context.Background()
	client := NewMyClient(ctx, func(ctx context.Context) (net.Conn, error) {
		conn, err := proxy.SystemDialer.DialContext(ctx, "tcp4", *server)
		if err != nil {
			return nil, err
		}
		t := tls.Client(conn, config)
		_ = t.SetDeadline(time.Now().Add(10 * time.Second))
		if err = t.HandshakeContext(ctx); err != nil {
			_ = conn.Close()
			return nil, fmt.Errorf("TLS verification/handshake: %w", err)
		}
		_ = t.SetDeadline(time.Time{})
		return t, nil
	}, *minimumIdle, false)
	listener, err := net.Listen("tcp4", *socks)
	if err != nil {
		logrus.Fatal("SOCKS listen: ", err)
	}
	if *nat != "" {
		redirect, err := net.Listen("tcp4", *nat)
		if err != nil {
			logrus.Fatal("TCP REDIRECT listen: ", err)
		}
		go serveRedirect(ctx, redirect, client)
	}
	logrus.Info("[Client] ", util.ProgramVersionName, " Merlin verified TLS; SOCKS ", *socks, "; REDIRECT ", *nat)
	for {
		conn, err := listener.Accept()
		if err != nil {
			logrus.Fatal("SOCKS accept: ", err)
		}
		go handleTcpConnection(ctx, conn, client)
	}
}
