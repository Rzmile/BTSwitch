package main

/*
#cgo CFLAGS: -fblocks -Wno-deprecated-declarations
#cgo LDFLAGS: -framework Foundation -framework IOBluetooth -framework CoreBluetooth -framework CoreFoundation -framework CoreAudio
#include "../src/AudioRoute.h"
#include <stdlib.h>
int btOpen(char*, int);
int btSend(void*, int);
void btStop(void);
void btLoop(void);
*/
import "C"
import (
	"bufio"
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

var lost = make(chan struct{}, 1)

//export btLost
func btLost() {
	select {
	case lost <- struct{}{}:
	default:
	}
}

func liveLoop(conn net.Conn, input *bufio.Reader, ready result) (result, error) {
	out := json.NewEncoder(os.Stdout)
	if err := out.Encode(ready); err != nil {
		return result{}, err
	}
	commands := make(chan request)
	go func() {
		defer close(commands)
		for {
			line, err := input.ReadSlice('\n')
			if err != nil {
				return
			}
			var q request
			if json.Unmarshal(line, &q) != nil || q.Live || q.Enroll || q.ImageSize < 0 || q.ImageSize > maxPicture {
				return
			}
			q.Images = q.Images && ready.Images
			if q.ImageSize > 0 {
				if !q.Images {
					return
				}
				q.Image = make([]byte, q.ImageSize)
				if _, err := io.ReadFull(input, q.Image); err != nil {
					return
				}
			}
			commands <- q
		}
	}()
	for {
		select {
		case <-lost:
			return result{}, io.EOF
		case q, ok := <-commands:
			if !ok {
				return result{}, io.EOF
			}
			timeout := 14 * time.Second
			if q.Images {
				timeout = pictureTimeout
				if q.Op == "probe" {
					timeout = probeTimeout
				}
				if q.AudioPriority {
					// Sample only while a picture is moving. Keep the last valid
					// route during device transitions, preferring audio on error.
					slow := true
					var check time.Time
					q.quiet = func() bool {
						if q.ForceSlow {
							return true
						}
						if time.Now().After(check) {
							slow = bool(C.bluetoothOutput(C.bool(slow)))
							check = time.Now().Add(120 * time.Millisecond)
						}
						return slow
					}
				}
				q.Tick = func(n, total int, sending bool) {
					_ = out.Encode(map[string]any{"Progress": n * 100 / total, "Sending": sending})
				}
			}
			limit := time.AfterFunc(timeout, func() { os.Exit(2) })
			res, err := exchange(conn, q)
			limit.Stop()
			if err != nil {
				return result{}, err
			}
			res.Keep = true
			if err = out.Encode(res); err != nil {
				return result{}, err
			}
			if len(res.Image) > 0 {
				if _, err = os.Stdout.Write(res.Image); err != nil {
					return result{}, err
				}
			}
		}
	}
}

func run() (result, error) {
	var q request
	var res result
	input := bufio.NewReaderSize(os.Stdin, 512<<10)
	line, readErr := input.ReadSlice('\n')
	if (readErr != nil && readErr != io.EOF) || json.Unmarshal(line, &q) != nil || q.ImageSize != 0 || q.Images {
		return res, errProtocol
	}
	if q.Op != "test" && q.Op != "enter" && q.Op != "return" || q.Live && q.Op != "test" ||
		q.Enroll && (!q.Live || q.Key != "") || q.Op == "test" && (q.Text != "" || q.Session != "") {
		return res, errProtocol
	}
	var cfg *tls.Config
	var e error
	if !q.Enroll {
		cfg, e = secureConfig(q.Key, false)
		if e != nil {
			return res, e
		}
	}
	addr := C.CString(q.Address)
	defer C.free(unsafe.Pointer(addr))
	timeout := time.AfterFunc(18*time.Second, func() { os.Exit(2) })
	fd := C.btOpen(addr, C.int(q.Port))
	if fd < 0 {
		if fd == -1 {
			return res, errors.New("请在系统蓝牙设置里配对这两台电脑")
		}
		res.Retry = true
		if fd == -4 {
			return res, errors.New("Mac 蓝牙尚未就绪，请检查蓝牙开关与权限")
		}
		return res, errors.New("文字通道未连上 · 请打开 Windows 接收端")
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
		pipe := channel{raw}
		if q.Enroll {
			timeout.Reset(48 * time.Second)
			q.Key, e = enrollClient(pipe)
			if e != nil {
				return
			}
			cfg, e = secureConfig(q.Key, false)
			if e != nil {
				return
			}
		}
		tlsConn := tls.Client(pipe, cfg)
		if e = tlsConn.Handshake(); e != nil || tlsConn.ConnectionState().NegotiatedProtocol != protocol {
			e = errors.New("蓝牙验证失败，请检查两端配对码")
			return
		}
		timeout.Reset(12 * time.Second)
		if !q.Live {
			res, e = exchange(tlsConn, q)
			return
		}
		res.Keep, e = startLink(tlsConn, &res.Images)
		if e != nil {
			return
		}
		if q.Enroll {
			res.NewKey = q.Key
		}
		if res.Keep {
			timeout.Stop()
			res, e = liveLoop(tlsConn, input, res)
		}
	}()
	C.btLoop()
	<-done
	timeout.Stop()
	return res, e
}
func main() {
	res, e := run()
	if e != nil {
		if errors.Is(e, io.EOF) || errors.Is(e, io.ErrUnexpectedEOF) || errors.Is(e, io.ErrShortWrite) {
			res.Error = "文字连接已断开"
			res.Retry = true
		} else {
			res.Error = e.Error()
		}
	}
	json.NewEncoder(os.Stdout).Encode(res)
}
