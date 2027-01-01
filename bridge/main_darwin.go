package main

/*
#cgo CFLAGS: -fblocks -Wno-deprecated-declarations
#cgo LDFLAGS: -framework Foundation -framework IOBluetooth -framework CoreFoundation
#include <stdlib.h>
int btOpen(char*, int);
int btSend(void*, int);
void btStop(void);
void btLoop(void);
*/
import "C"
import (
	"crypto/tls"
	"encoding/json"
	"errors"
	"io"
	"net"
	"os"
	"runtime"
	"time"
	"unsafe"
)

func init() { runtime.LockOSThread() }

type channel struct{ net.Conn }

func (c channel) Write(b []byte) (int, error) {
	if len(b) == 0 {
		return 0, nil
	}
	n := int(C.btSend(unsafe.Pointer(&b[0]), C.int(len(b))))
	if n != len(b) {
		return n, io.ErrShortWrite
	}
	return n, nil
}
func run() (result, error) {
	var q request
	var res result
	if e := json.NewDecoder(io.LimitReader(os.Stdin, 1<<20)).Decode(&q); e != nil {
		return res, e
	}
	if q.Op != "test" && q.Op != "enter" && q.Op != "return" {
		return res, errors.New("未知操作")
	}
	cfg, e := secureConfig(q.Key, false)
	if e != nil {
		return res, e
	}
	addr := C.CString(q.Address)
	defer C.free(unsafe.Pointer(addr))
	timeout := time.AfterFunc(15*time.Second, func() { os.Exit(2) })
	fd := C.btOpen(addr, C.int(q.Port))
	if fd < 0 {
		return res, errors.New("无法连接经典蓝牙，请检查系统配对、通道和 Windows 接收端")
	}
	f := os.NewFile(uintptr(fd), "rfcomm")
	raw, e := net.FileConn(f)
	f.Close()
	if e != nil {
		return res, e
	}
	defer raw.Close()
	done := make(chan struct{})
	go func() {
		defer close(done)
		defer C.btStop()
		tlsConn := tls.Client(channel{raw}, cfg)
		if e = tlsConn.Handshake(); e != nil || tlsConn.ConnectionState().NegotiatedProtocol != protocol {
			e = errors.New("蓝牙验证失败，请检查两端配对码")
			return
		}
		timeout.Reset(12 * time.Second)
		res, e = exchange(tlsConn, q)
	}()
	C.btLoop()
	<-done
	timeout.Stop()
	return res, e
}
func main() {
	res, e := run()
	if e != nil {
		res.Error = e.Error()
	}
	json.NewEncoder(os.Stdout).Encode(res)
}
