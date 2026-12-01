package main

import (
	"context"
	"encoding/binary"
	"fmt"
	"net"
	"syscall"
	"unsafe"

	"github.com/sagernet/sing/common/bufio"
	M "github.com/sagernet/sing/common/metadata"
	"github.com/sirupsen/logrus"
)

// SO_ORIGINAL_DST reads the IPv4 destination before iptables REDIRECT. Never
// fall back to the local listener address: that would create a proxy loop.
func originalDestination(conn *net.TCPConn) (M.Socksaddr, error) {
	raw, err := conn.SyscallConn()
	if err != nil {
		return M.Socksaddr{}, err
	}
	var address [16]byte
	size := uint32(len(address))
	var socketErr syscall.Errno
	err = raw.Control(func(fd uintptr) {
		_, _, socketErr = syscall.Syscall6(syscall.SYS_GETSOCKOPT, fd, syscall.IPPROTO_IP, 80,
			uintptr(unsafe.Pointer(&address[0])), uintptr(unsafe.Pointer(&size)), 0)
	})
	if err != nil {
		return M.Socksaddr{}, err
	}
	if socketErr != 0 {
		return M.Socksaddr{}, socketErr
	}
	if size < 8 || address[0] != syscall.AF_INET || address[1] != 0 {
		return M.Socksaddr{}, fmt.Errorf("invalid IPv4 original destination")
	}
	port := binary.BigEndian.Uint16(address[2:4])
	if port == 0 {
		return M.Socksaddr{}, fmt.Errorf("missing original destination port")
	}
	destination := M.ParseSocksaddrHostPort(net.IP(address[4:8]).String(), port)
	if destination.String() == conn.LocalAddr().String() {
		return M.Socksaddr{}, fmt.Errorf("connection was not redirected")
	}
	return destination, nil
}

func serveRedirect(ctx context.Context, listener net.Listener, client *myClient) {
	for {
		conn, err := listener.Accept()
		if err != nil {
			logrus.Error("REDIRECT accept: ", err)
			return
		}
		go func() {
			defer conn.Close()
			destination, err := originalDestination(conn.(*net.TCPConn))
			if err != nil {
				logrus.Error("REDIRECT destination: ", err)
				return
			}
			proxy, err := client.CreateProxy(ctx, destination)
			if err != nil {
				logrus.Error("REDIRECT proxy: ", err)
				return
			}
			defer proxy.Close()
			_ = bufio.CopyConn(ctx, conn, proxy)
		}()
	}
}
