package main

import (
	"fmt"
	"runtime"
	"syscall"
	"unsafe"
)

// Publish only our listening RFCOMM channel. Windows removes this process's
// SDP record on exit. There are no pairing secrets in the public record.
func advertise(fd uintptr) bool {
	type address struct {
		p *[30]byte
		n int32
	}
	type endpoint struct {
		local, remote  address
		kind, protocol int32
	}
	type query struct {
		size              uint32
		name              *uint16
		class             *syscall.GUID
		version, comment  uintptr
		namespace         uint32
		provider, context uintptr
		protocols         uint32
		list, filter      uintptr
		count             uint32
		addresses         *endpoint
		flags             uint32
		blob              uintptr
	}
	var addr [30]byte
	n := int32(len(addr))
	rc, _, _ := ws.NewProc("getsockname").Call(fd, uintptr(unsafe.Pointer(&addr)), uintptr(unsafe.Pointer(&n)))
	if rc != 0 || n != 30 || addr[0] != 32 {
		return false
	}
	id := syscall.GUID{Data1: 0x7ed6a5be, Data2: 0x831f, Data3: 0x4739, Data4: [8]byte{0x94, 0xfd, 0xfb, 0x34, 0x57, 0x67, 0xcb, 0x6a}}
	ep := endpoint{local: address{&addr, n}, kind: 1, protocol: 3}
	q := query{name: utf("BTSwitch Text"), class: &id, namespace: 16, count: 1, addresses: &ep}
	q.size = uint32(unsafe.Sizeof(q))
	rc, _, _ = ws.NewProc("WSASetServiceW").Call(uintptr(unsafe.Pointer(&q)), 0, 0)
	runtime.KeepAlive(q)
	return rc == 0
}

// Require an OS-authenticated, remembered device, and explicit first-use
// consent. No clipboard request is processed until the TLS handshake succeeds.
func approveMac(peer [30]byte) bool {
	if peer[0] != 32 || peer[1] != 0 {
		return false
	}
	var info struct {
		size                                        uint32
		addr                                        uint64
		class, connected, remembered, authenticated uint32
		times                                       [32]byte
		name                                        [248]uint16
	}
	info.size = uint32(unsafe.Sizeof(info))
	for i := 7; i >= 0; i-- {
		info.addr = info.addr*256 + uint64(peer[i+2])
	}
	if info.addr == 0 {
		return false
	}
	proc := syscall.NewLazyDLL("bthprops.cpl").NewProc("BluetoothGetDeviceInfo")
	if proc.Find() != nil {
		return false
	}
	rc, _, _ := proc.Call(0, uintptr(unsafe.Pointer(&info)))
	if rc != 0 || info.authenticated == 0 || info.remembered == 0 {
		return false
	}
	msg := utf(fmt.Sprintf("允许与这台已配对的电脑自动同步新复制的文字吗？\n\n%s  ·  %012X\n\n只在自己刚开启 Mac 上的 BTSwitch 时允许。以后切换键鼠时将自动同步，可能包含验证码和密码。", syscall.UTF16ToString(info.name[:]), info.addr))
	title := utf("BTSwitch · 首次连接")
	box := user.NewProc("MessageBoxTimeoutW")
	if box.Find() != nil {
		return false
	}
	answer, _, _ := box.Call(0, uintptr(unsafe.Pointer(msg)), uintptr(unsafe.Pointer(title)), 0x10000|0x100|0x24, 0, 35000)
	runtime.KeepAlive(msg)
	runtime.KeepAlive(title)
	return answer == 6
}
