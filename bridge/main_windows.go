//go:build windows

package main

import (
	"bufio"
	"crypto/tls"
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"net"
	"os"
	"path/filepath"
	"runtime"
	"runtime/debug"
	"strings"
	"sync"
	"syscall"
	"time"
	"unsafe"
)

var (
	ws     = syscall.NewLazyDLL("ws2_32.dll")
	kernel = syscall.NewLazyDLL("kernel32.dll")
	user   = syscall.NewLazyDLL("user32.dll")
	crypt  = syscall.NewLazyDLL("crypt32.dll")
)

var (
	closeSocket    = ws.NewProc("closesocket")
	sendBytes      = ws.NewProc("send")
	recvBytes      = ws.NewProc("recv")
	acceptSocket   = ws.NewProc("accept")
	setOption      = ws.NewProc("setsockopt")
	clipAvailable  = user.NewProc("IsClipboardFormatAvailable")
	registerFormat = user.NewProc("RegisterClipboardFormatW")
	clipSequence   = user.NewProc("GetClipboardSequenceNumber")
	clipData       = user.NewProc("GetClipboardData")
	openClip       = user.NewProc("OpenClipboard")
	setClip        = user.NewProc("SetClipboardData")
	lockGlobal     = kernel.NewProc("GlobalLock")
	unlockGlobal   = kernel.NewProc("GlobalUnlock")
	freeGlobal     = kernel.NewProc("GlobalFree")
	allocGlobal    = kernel.NewProc("GlobalAlloc")
	moveBytes      = kernel.NewProc("RtlMoveMemory")
)

func utf(s string) *uint16 { v, _ := syscall.UTF16PtrFromString(s); return v }

type serial struct {
	fd   uintptr
	once sync.Once
}

type btAddr string

func (b btAddr) Network() string                   { return "rfcomm" }
func (b btAddr) String() string                    { return string(b) }
func (s *serial) LocalAddr() net.Addr              { return btAddr("Windows") }
func (s *serial) RemoteAddr() net.Addr             { return btAddr("Mac") }
func (s *serial) SetDeadline(time.Time) error      { return errors.ErrUnsupported }
func (s *serial) SetReadDeadline(time.Time) error  { return errors.ErrUnsupported }
func (s *serial) SetWriteDeadline(time.Time) error { return errors.ErrUnsupported }
func (s *serial) Close() error {
	s.once.Do(func() { closeSocket.Call(s.fd) })
	return nil
}
func (s *serial) Read(p []byte) (int, error) {
	if len(p) == 0 {
		return 0, nil
	}
	n, _, _ := recvBytes.Call(s.fd, uintptr(unsafe.Pointer(&p[0])), uintptr(len(p)), 0)
	runtime.KeepAlive(p)
	if int32(n) <= 0 {
		return 0, io.EOF
	}
	return int(n), nil
}
func (s *serial) Write(p []byte) (int, error) {
	total := 0
	for len(p) > 0 {
		n, _, _ := sendBytes.Call(s.fd, uintptr(unsafe.Pointer(&p[0])), uintptr(len(p)), 0)
		runtime.KeepAlive(p)
		if int32(n) <= 0 {
			return total, io.ErrClosedPipe
		}
		total += int(n)
		p = p[n:]
	}
	return total, nil
}
func socketOption(fd, level, opt uintptr, value int32) bool {
	n, _, _ := setOption.Call(fd, level, opt, uintptr(unsafe.Pointer(&value)), 4)
	return n == 0
}
func listen() (uintptr, int, error) {
	var data syscall.WSAData
	if err := syscall.WSAStartup(0x202, &data); err != nil {
		return 0, 0, err
	}
	success := false
	defer func() {
		if !success {
			syscall.WSACleanup()
		}
	}()
	// AF_BTH, SOCK_STREAM, BTHPROTO_RFCOMM. SOCKADDR_BTH is packed to 1 byte.
	fd, _, _ := ws.NewProc("socket").Call(32, 1, 3)
	if fd == ^uintptr(0) {
		return 0, 0, errors.New("无法启动经典蓝牙，请检查蓝牙适配器")
	}
	defer func() {
		if !success {
			closeSocket.Call(fd)
		}
	}()
	if !socketOption(fd, 3, 0x80000001, 1) || !socketOption(fd, 3, 2, 1) {
		return 0, 0, errors.New("系统不支持已认证的蓝牙加密连接")
	}
	var addr [30]byte
	addr[0] = 32
	for port := 27; port >= 1; port-- {
		binary.LittleEndian.PutUint32(addr[26:], uint32(port))
		code, _, _ := ws.NewProc("bind").Call(fd, uintptr(unsafe.Pointer(&addr[0])), 30)
		if code != 0 {
			continue
		}
		code, _, _ = ws.NewProc("listen").Call(fd, 2)
		if code == 0 {
			success = true
			return fd, port, nil
		}
		break
	}
	return 0, 0, errors.New("没有可用的蓝牙 RFCOMM 通道")
}

// Each interaction with the clipboard holds it only for the local snapshot or commit.
type winClip struct{ display func(string) }

func (winClip) sequence() uint32 {
	r, _, _ := clipSequence.Call()
	return uint32(r)
}
func withClipboard(fn func() error) error {
	runtime.LockOSThread()
	defer runtime.UnlockOSThread()
	class := utf("STATIC")
	wnd, _, _ := user.NewProc("CreateWindowExW").Call(0, uintptr(unsafe.Pointer(class)), 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
	runtime.KeepAlive(class)
	if wnd == 0 {
		return errors.New("无法创建剪贴板窗口")
	}
	defer user.NewProc("DestroyWindow").Call(wnd)
	for i := 0; i < 25; i++ {
		ok, _, _ := openClip.Call(wnd)
		if ok != 0 {
			defer user.NewProc("CloseClipboard").Call()
			return fn()
		}
		time.Sleep(20 * time.Millisecond)
	}
	return errors.New("剪贴板忙，请重新复制")
}

const cfUnicodeText = 13

func registered(name string) uintptr {
	p := utf(name)
	kind, _, _ := registerFormat.Call(uintptr(unsafe.Pointer(p)))
	runtime.KeepAlive(p)
	return kind
}
func available(kind uintptr) bool {
	r, _, _ := clipAvailable.Call(kind)
	return r != 0
}
func dataPrefix(kind uintptr, limit int) ([]byte, error) {
	return clipboardBytes(kind, limit, true)
}
func clipboardBytes(kind uintptr, limit int, prefix bool) ([]byte, error) {
	h, _, _ := clipData.Call(kind)
	if h == 0 {
		return nil, errUnavailable
	}
	size, _, _ := kernel.NewProc("GlobalSize").Call(h)
	if size == 0 {
		return nil, errUnavailable
	}
	if size > uintptr(limit) {
		if !prefix {
			return nil, errPicture
		}
		size = uintptr(limit)
	}
	p, _, _ := lockGlobal.Call(h)
	if p == 0 {
		return nil, errUnavailable
	}
	defer unlockGlobal.Call(h)
	buf := make([]byte, int(size))
	moveBytes.Call(uintptr(unsafe.Pointer(&buf[0])), p, size)
	runtime.KeepAlive(buf)
	return buf, nil
}

func (w winClip) read(base uint32) (text string, err error) {
	if base == 0 || w.sequence() == base {
		return "", nil
	}
	err = withClipboard(func() error {
		n := w.sequence()
		if n == 0 || n == base || !available(cfUnicodeText) || skipText(registered, available, dataPrefix) {
			return nil
		}
		b, e := dataPrefix(cfUnicodeText, maxWideBytes)
		if e != nil {
			return e
		}
		text, e = plainText(b)
		return e
	})
	return
}

// Allocate everything before emptying the clipboard. SetClipboardData takes
// ownership only on success. On errors free any remaining HGLOBAL ourselves.
func globalData(data []byte) uintptr {
	h, _, _ := allocGlobal.Call(0x42, uintptr(len(data)))
	if h == 0 {
		return 0
	}
	p, _, _ := lockGlobal.Call(h)
	if p == 0 {
		freeGlobal.Call(h)
		return 0
	}
	moveBytes.Call(p, uintptr(unsafe.Pointer(&data[0])), uintptr(len(data)))
	runtime.KeepAlive(data)
	unlockGlobal.Call(h)
	return h
}
func (w winClip) publish(text string, base uint32) (seq uint32, err error) {
	data, e := windowsText(text)
	if e != nil || text == "" {
		return 0, errWide
	}
	return w.publishFormats(base, clipFormat{cfUnicodeText, data})
}

type clipFormat struct {
	kind uintptr
	data []byte
}

func (w winClip) publishFormats(base uint32, formats ...clipFormat) (seq uint32, err error) {
	formats = append([]clipFormat{{registered("ExcludeClipboardContentFromMonitorProcessing"), []byte{1, 0, 0, 0}}}, formats...)
	items := make([]struct{ kind, h uintptr }, len(formats))
	defer func() {
		for _, item := range items {
			if item.h != 0 {
				freeGlobal.Call(item.h)
			}
		}
	}()
	for i, f := range formats {
		items[i].kind = f.kind
		items[i].h = globalData(f.data)
		if f.kind == 0 || items[i].h == 0 {
			return 0, errUnavailable
		}
	}
	err = withClipboard(func() error {
		if base == 0 || w.sequence() != base {
			return errChanged
		}
		if ok, _, _ := user.NewProc("EmptyClipboard").Call(); ok == 0 {
			return errUnavailable
		}
		for i, item := range items {
			if ok, _, _ := setClip.Call(item.kind, item.h); ok == 0 {
				return errUnavailable
			}
			items[i].h = 0
		}
		seq = w.sequence()
		return nil
	})
	return
}

type blob struct {
	n uint32
	b *byte
}

func protect(data []byte, seal bool) ([]byte, error) {
	if len(data) == 0 {
		return nil, errors.New("配对数据为空")
	}
	in := blob{uint32(len(data)), &data[0]}
	var out blob
	name := "CryptUnprotectData"
	if seal {
		name = "CryptProtectData"
	}
	ok, _, err := crypt.NewProc(name).Call(uintptr(unsafe.Pointer(&in)), 0, 0, 0, 0, 1, uintptr(unsafe.Pointer(&out)))
	runtime.KeepAlive(data)
	if ok == 0 {
		return nil, err
	}
	defer syscall.LocalFree(syscall.Handle(uintptr(unsafe.Pointer(out.b))))
	return append([]byte(nil), unsafe.Slice(out.b, out.n)...), nil
}
func loadKey() (string, bool, error) {
	dir, e := os.UserConfigDir()
	if e != nil {
		return "", false, e
	}
	dir = filepath.Join(dir, "BTSwitch")
	if e = os.MkdirAll(dir, 0700); e != nil {
		return "", false, e
	}
	path := filepath.Join(dir, "text-pair.dpapi")
	data, e := os.ReadFile(path)
	if os.IsNotExist(e) {
		return newKey(), true, nil
	}
	if e != nil {
		return "", false, e
	}
	b, e := protect(data, false)
	return string(b), false, e
}

func rememberKey(key string) error {
	dir, err := os.UserConfigDir()
	if err != nil {
		return err
	}
	data, err := protect([]byte(key), true)
	if err != nil {
		return err
	}
	path := filepath.Join(dir, "BTSwitch", "text-pair.dpapi")
	f, err := os.OpenFile(path, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0600)
	if err != nil {
		return err
	}
	_, err = f.Write(data)
	if e := f.Close(); err == nil {
		err = e
	}
	if err != nil {
		os.Remove(path)
	}
	return err
}

// PROCESS_MEMORY_COUNTERS_EX. Query our own process on request only.
func showUsage() {
	var info struct {
		size, faults                             uint32
		peakWorkingSet, workingSet               uintptr
		peakPaged, paged, peakNonPaged, nonPaged uintptr
		pagefile, peakPagefile, privateUsage     uintptr
	}
	info.size = uint32(unsafe.Sizeof(info))
	proc, err := syscall.GetCurrentProcess()
	if err != nil {
		fmt.Println("\n无法读取进程信息")
		return
	}
	ok, _, _ := kernel.NewProc("K32GetProcessMemoryInfo").Call(uintptr(proc), uintptr(unsafe.Pointer(&info)), uintptr(info.size))
	if ok == 0 {
		fmt.Println("\n无法读取内存信息")
		return
	}
	const mb = 1024 * 1024
	fmt.Printf("\n工作集 %.1f MiB，峰值 %.1f MiB，私有提交 %.1f MiB", float64(info.workingSet)/mb, float64(info.peakWorkingSet)/mb, float64(info.privateUsage)/mb)
	var count uint32
	ok, _, _ = kernel.NewProc("GetProcessHandleCount").Call(uintptr(proc), uintptr(unsafe.Pointer(&count)))
	if ok != 0 {
		fmt.Printf("，句柄 %d", count)
	}
	fmt.Println()
}

// Refresh a single line in an interactive terminal. A redirected stream
// doesn't need a copy of every switch, even if it is just a status code.
func consoleStatus() func(string) {
	var mode uint32
	if syscall.GetConsoleMode(syscall.Handle(os.Stdout.Fd()), &mode) != nil {
		return func(string) {}
	}
	return func(text string) {
		fmt.Print("\r                                                                \r", text)
	}
}

func run() error {
	kernel.NewProc("SetConsoleOutputCP").Call(65001)
	mutexName := utf("Local\\BTSwitch-Text-Clipboard")
	mutex, _, merr := kernel.NewProc("CreateMutexW").Call(0, 0, uintptr(unsafe.Pointer(mutexName)))
	runtime.KeepAlive(mutexName)
	if mutex != 0 {
		defer syscall.CloseHandle(syscall.Handle(mutex))
	}
	if mutex == 0 || merr == syscall.Errno(183) {
		return errors.New("请检查是否已经运行 BTSwitch 接收端")
	}
	fd, port, e := listen()
	if e != nil {
		return e
	}
	defer syscall.WSACleanup()
	defer closeSocket.Call(fd)
	key, first, e := loadKey()
	if e != nil {
		return e
	}
	cfg, e := secureConfig(key, true)
	if e != nil {
		return e
	}
	if !advertise(fd) {
		fmt.Println("系统未发布蓝牙服务。已配对的 Mac 仍可直接连接。")
	}
	fmt.Printf("BTSwitch 1.11.0 beta  |  正在等待 Mac · 蓝牙通道 %d\n", port)
	var keyLock sync.Mutex
	show := func() {
		keyLock.Lock()
		defer keyLock.Unlock()
		fmt.Printf("\n备用配对码（请勿分享） %s\n", key)
	}
	if first {
		fmt.Println("首次请保持两台电脑的系统蓝牙配对，启动 Mac 端并确认设备。无需输入配对码。")
	} else {
		fmt.Println("已保存配对，等待 Mac 自动连接。")
	}
	fmt.Println("窗口可最小化。P 回车查看备用码，M 回车查看内存。切换时同步新文字和图片，请留意密码和验证码。")
	go func() {
		in := bufio.NewScanner(os.Stdin)
		for in.Scan() {
			switch strings.ToLower(strings.TrimSpace(in.Text())) {
			case "p":
				show()
			case "m":
				showUsage()
			}
		}
	}()
	status := consoleStatus()
	state := serverState{}
	for {
		var peer [30]byte
		n := int32(len(peer))
		client, _, _ := acceptSocket.Call(fd, uintptr(unsafe.Pointer(&peer)), uintptr(unsafe.Pointer(&n)))
		if client == ^uintptr(0) {
			return errors.New("蓝牙连接中断，请重启接收端")
		}
		conn := &serial{fd: client}
		before := winClip{}.sequence()
		watchdog := time.AfterFunc(15*time.Second, func() { conn.Close() })
		raw, fresh, err := readHello(conn, func() bool {
			if !first || n != 30 {
				return false
			}
			watchdog.Reset(48 * time.Second)
			return approveMac(peer)
		})
		selected := cfg
		if err == nil && fresh != "" {
			selected, err = secureConfig(fresh, true)
		}
		if err != nil {
			watchdog.Stop()
			conn.Close()
			status("未能建立新配对。已有配对请使用原设备。")
			continue
		}
		link := tls.Server(raw, selected)
		err = link.Handshake()
		if !watchdog.Stop() || err != nil || link.ConnectionState().NegotiatedProtocol != protocol {
			conn.Close()
			status("配对验证失败，请检查两端的配对记录。")
			continue
		}
		if first {
			if fresh == "" {
				fresh = key
			}
			if err = rememberKey(fresh); err != nil {
				conn.Close()
				return err
			}
			keyLock.Lock()
			key = fresh
			keyLock.Unlock()
			cfg = selected
			first = false
		}
		live := false
		err = state.serve(link, winClip{status}, before, func(op string, sent bool, err error) {
			if err != nil {
				status("本次未同步，请查看 Mac 的提示。")
				return
			}
			switch op {
			case "linked":
				live = true
				status("✓ Mac 已连接，复制文字或图片后切换即可。")
			case "text-test":
				status("✓ 文字连接正常。")
			case "image-probe":
				status("✓ 图片测速完成，剪贴板未改动。")
			case "image-enter":
				status("✓ 图片已就绪，请按 Ctrl+V。")
			case "text-enter":
				if sent {
					status("✓ 文字已就绪，请按 Ctrl+V。")
				} else {
					status("已切到 Windows，可以复制文字或图片。")
				}
			case "text-return":
				if sent {
					status("✓ 内容已发送，请等 Mac 显示 ⇄✓。")
				} else {
					status("没有可回传的新内容。")
				}
			}
		})
		conn.Close()
		if live && (err == io.EOF || err == io.ErrUnexpectedEOF) {
			status("连接已断开，等待 Mac 自动重连。")
		}
	}
}
func main() {
	debug.SetMemoryLimit(64 << 20)
	if err := run(); err != nil {
		fmt.Println(err)
		fmt.Println("按回车退出")
		bufio.NewReader(os.Stdin).ReadString('\n')
	}
}
