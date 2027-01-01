package main

/*
int peerFD(void);
*/
import "C"
import (
	"crypto/tls"
	"errors"
	"net"
	"os"
	"strconv"
	"strings"
)

func pacedSize(mode string) int {
	if !strings.HasPrefix(mode, "speed-") {
		return 0
	}
	n, _ := strconv.Atoi(strings.TrimPrefix(mode, "speed-"))
	if n < 1 || n > maxText {
		return 0
	}
	return n
}

type fakeClipboard struct{ mode string }

func (w fakeClipboard) sequence() uint32 { return 101 }
func (w fakeClipboard) read(prev uint32) (string, error) {
	if prev == w.sequence() {
		return "", nil
	}
	s := "你好 Mac 🍊\n  next();\n"
	if n := pacedSize(w.mode); n > 0 {
		s = strings.Repeat("w", n)
	} else if w.mode == "limit" {
		s = strings.Repeat("w", maxText)
	}
	b, err := windowsText(s)
	if err != nil {
		return "", err
	}
	return plainText(b)
}
func (w fakeClipboard) publish(s string, base uint32) (uint32, error) {
	expected := "你好 Windows 🧑‍💻\nhttps://example.invalid/a?x=1&y=2\n\tprint(\"<test>\")\n"
	if n := pacedSize(w.mode); n > 0 {
		expected = strings.Repeat("m", n)
	} else if w.mode == "limit" {
		expected = strings.Repeat("\n", maxText)
	}
	b, e := windowsText(s)
	if e != nil {
		return 0, e
	}
	got, e := plainText(b)
	if e != nil || got != expected || base != w.sequence() || w.mode == "unchanged" {
		return 0, errors.New("unexpected synthetic clipboard")
	}
	return base + 1, nil
}

type picturePeer struct {
	fakeClipboard
	picture []byte
}

func (w *picturePeer) progress(int, int, bool) {}
func (w *picturePeer) publishPicture(data []byte, base uint32) (uint32, error) {
	if w.mode != "image" || base != w.sequence() {
		return 0, errChanged
	}
	dib, err := packDIB(data)
	if err != nil {
		return 0, err
	}
	w.picture, err = encodePicture(dib, false)
	return base + 1, err
}
func (w *picturePeer) readPicture(base uint32) ([]byte, error) {
	if base != w.sequence()+1 || w.mode != "image" {
		return nil, nil
	}
	return w.picture, nil
}
func mockServer(q request) {
	f := os.NewFile(uintptr(C.peerFD()), "fake-windows")
	conn, e := net.FileConn(f)
	f.Close()
	if e != nil {
		panic(e)
	}
	defer conn.Close()
	cfg, e := secureConfig(os.Getenv("BTS_SIM_KEY"), true)
	if e != nil {
		panic(e)
	}
	cb := &picturePeer{fakeClipboard: fakeClipboard{q.Address}}
	// The real server stays alive. Each test helper has a new process, so
	// provision the return leg with a prior session (checked across both
	// connections by TestCopySwitchBothWays).
	st := serverState{}
	if q.Op == "return" {
		st = serverState{session: q.Session, baseline: 100}
		if q.Address == "unchanged" {
			st.baseline = cb.sequence()
		}
	}
	if q.Live && q.Address != "legacy" {
		_ = st.serve(tls.Server(conn, cfg), cb, cb.sequence(), func(string, bool, error) {})
		return
	}
	_, _ = st.handle(tls.Server(conn, cfg), cb, cb.sequence())
}
