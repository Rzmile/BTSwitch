package main

import (
	"bytes"
	"crypto/tls"
	"encoding/binary"
	"errors"
	"io"
	"net"
	"strings"
	"testing"
	"time"
)

type mock struct {
	seq                     uint32
	text                    string
	readCount, publishCount int
	race                    bool
}

func (m *mock) sequence() uint32 { return m.seq }
func (m *mock) copy(s string)    { m.text = s; m.seq++ }
func (m *mock) read(prev uint32) (string, error) {
	m.readCount++
	if m.seq == prev {
		return "", nil
	}
	return m.text, nil
}
func (m *mock) publish(p string, prev uint32) (uint32, error) {
	m.publishCount++
	if m.race {
		m.copy("local win")
	}
	if m.seq != prev {
		return 0, errChanged
	}
	wide, err := windowsText(p)
	if err != nil {
		return 0, err
	}
	v, err := plainText(wide)
	if err != nil {
		return 0, err
	}
	m.copy(v)
	return m.seq, nil
}

type meter struct {
	net.Conn
	bytes int
}

func (m *meter) Write(p []byte) (int, error) { n, e := m.Conn.Write(p); m.bytes += n; return n, e }

type pair struct {
	st             serverState
	win            mock
	macKey, winKey string
}

func newPair() *pair {
	k := newKey()
	return &pair{win: mock{seq: 5, text: "win pre-existing"}, macKey: k, winKey: k}
}
func (p *pair) run(t *testing.T, q request) (result, int, error) {
	t.Helper()
	a, b := net.Pipe()
	// A net.Pipe retains its deadline closures after Close until they fire.
	// One cancellable watchdog per simulated link avoids retaining old pipes.
	watchdog := time.AfterFunc(3*time.Second, func() { a.Close(); b.Close() })
	defer watchdog.Stop()
	client, server := &meter{Conn: a}, &meter{Conn: b}
	wc, e := secureConfig(p.winKey, true)
	if e != nil {
		t.Fatal(e)
	}
	mc, e := secureConfig(p.macKey, false)
	if e != nil {
		t.Fatal(e)
	}
	done := make(chan error, 1)
	go func() {
		c := tls.Server(server, wc)
		_, err := p.st.handle(c, &p.win, p.win.sequence())
		b.Close()
		done <- err
	}()
	c := tls.Client(client, mc)
	r, err := exchange(c, q)
	a.Close()
	remoteErr := <-done
	if err == nil {
		err = remoteErr
	}
	if err == nil && c.ConnectionState().NegotiatedProtocol != protocol {
		t.Fatal("TLS protocol not selected")
	}
	return r, client.bytes + server.bytes, err
}

const sid = "8AC024AB-F606-4B76-8871-9D9936C1E018"

func (p *pair) must(t *testing.T, q request) result {
	t.Helper()
	r, _, err := p.run(t, q)
	if err != nil {
		t.Fatal(err)
	}
	return r
}
func enter(s string) request { return request{Op: "enter", Session: sid, Text: s} }
func back() request          { return request{Op: "return", Session: sid} }
func TestCopySwitchBothWays(t *testing.T) {
	p := newPair()
	p.must(t, request{Op: "test"})
	if p.win.readCount+p.win.publishCount != 0 {
		t.Fatal("pairing touched clipboard content")
	}
	p.must(t, enter(""))
	if p.win.text != "win pre-existing" || p.win.publishCount != 0 {
		t.Fatal("erased destination")
	}
	if p.must(t, back()).Text != "" {
		t.Fatal("old clipboard sent")
	}
	for _, s := range []string{"文字与 emoji 🧑‍💻", "https://example.invalid?q=你好&k=🍊", "func f() {\n\tprintln(\"<>&\")\n}\n", " a\t \n", strings.Repeat("中", maxText/3), strings.Repeat("\n", maxText)} {
		p.must(t, enter(s))
		if p.win.text != s {
			t.Fatal("outbound mismatch")
		}
		if p.must(t, back()).Text != "" {
			t.Fatal("echo")
		}
		p.must(t, enter(""))
		p.win.copy(s)
		if p.must(t, back()).Text != s {
			t.Fatal("inbound mismatch")
		}
	}
}
func TestInvalidPairAndSession(t *testing.T) {
	p := newPair()
	p.macKey = newKey()
	if _, _, err := p.run(t, enter("sample")); err == nil {
		t.Fatal("wrong pair accepted")
	}
	if p.win.publishCount != 0 || p.win.readCount != 0 {
		t.Fatal("unpaired access")
	}
	p.macKey = p.winKey
	if _, _, e := p.run(t, back()); !errors.Is(e, errStale) {
		t.Fatal(e)
	}
	p.must(t, enter(""))
	q := back()
	q.Session = "wrong-session"
	if _, _, e := p.run(t, q); !errors.Is(e, errStale) {
		t.Fatal(e)
	}
	if p.win.readCount != 0 {
		t.Fatal("stale request read clipboard")
	}
	p.win.copy("new")
	p.must(t, back())
	if _, _, e := p.run(t, back()); !errors.Is(e, errStale) || p.win.readCount != 1 {
		t.Fatal("repeat return")
	}
}
func TestNewerCopyWins(t *testing.T) {
	p := newPair()
	p.win.race = true
	if _, _, e := p.run(t, enter("older")); !errors.Is(e, errChanged) {
		t.Fatal(e)
	}
	if p.win.text != "local win" || p.st.session != "" {
		t.Fatal("overwrote concurrent copy or left live session")
	}
}
func TestLimitsAndFormats(t *testing.T) {
	for _, s := range []string{"a\x00b", "\xff", strings.Repeat("a", maxText+1)} {
		if validateText(s) == nil {
			t.Fatal("accepted invalid text")
		}
		if _, e := windowsText(s); e == nil {
			t.Fatal("UTF-16 accepted invalid input")
		}
	}
	for _, s := range [][]byte{nil, {1}, {65, 0}, {0, 216, 0, 0}, {1, 220, 0, 0}, {0, 216}} {
		if _, e := plainText(s); e == nil {
			t.Fatal("invalid wide text")
		}
	}
	b, e := windowsText("a\r\n🧪\nb\t")
	if e != nil || !bytes.HasPrefix(b, []byte{97, 0, 13, 0, 10, 0}) {
		t.Fatal("CRLF")
	}
	got, e := plainText(append(b, 7, 8, 9, 10))
	if e != nil || got != "a\n🧪\nb\t" {
		t.Fatal("wide decoding")
	}
	if _, e := plainText(append(bytes.Repeat([]byte{0x61, 0}, maxText+1), 0, 0)); !errors.Is(e, errTooLarge) {
		t.Fatal(e)
	}
	p := newPair()
	p.must(t, enter(""))
	p.win.copy(strings.Repeat("a", maxText+1))
	if _, _, e := p.run(t, back()); !errors.Is(e, errTooLarge) || p.st.session != "" {
		t.Fatal(e)
	}
}
func TestFraming(t *testing.T) {
	for _, n := range []uint32{0, maxHeader + 1, 0xffffffff} {
		var b bytes.Buffer
		binary.Write(&b, binary.BigEndian, n)
		if _, e := readMessage(&b); e == nil {
			t.Fatal("bad frame")
		}
	}
	for _, n := range []int{-1, maxText + 1} {
		var b bytes.Buffer
		writeMessage(&b, message{Op: "text-enter", Size: n})
		if _, e := readMessage(&b); e == nil {
			t.Fatal("bad payload size")
		}
	}
	if _, e := readText(strings.NewReader("x"), 4); !errors.Is(e, io.ErrUnexpectedEOF) {
		t.Fatal("partial text")
	}
	if _, e := readText(strings.NewReader("\x00"), 1); e == nil {
		t.Fatal("NUL")
	}
}
func TestIncompleteTransfer(t *testing.T) {
	for _, op := range []string{"enter", "text-enter"} {
		p := newPair()
		a, b := net.Pipe()
		a.SetDeadline(time.Now().Add(time.Second))
		b.SetDeadline(time.Now().Add(time.Second))
		done := make(chan error, 1)
		go func() { _, e := p.st.handle(b, &p.win, p.win.seq); b.Close(); done <- e }()
		if e := writeMessage(a, message{Op: op, Session: sid, Size: 12}); e != nil {
			t.Fatal(e)
		}
		m, e := readMessage(a)
		if e != nil {
			t.Fatal(e)
		}
		if op == "enter" && m.Op == "text-ready" {
			t.Fatal("old file protocol accepted")
		}
		if op == "text-enter" {
			if m.Op != "text-ready" {
				t.Fatal("missing ready")
			}
			a.Write([]byte("short"))
		}
		a.Close()
		if e := <-done; e == nil || p.st.session != "" || p.win.publishCount > 0 {
			t.Fatal("partial or legacy transfer committed")
		}
	}
}
func TestSimulatedTraffic(t *testing.T) {
	p := newPair()
	for _, size := range []int{0, 256, 1024, 10 << 10, maxText} {
		value := strings.Repeat("x", size)
		_, out, e := p.run(t, enter(value))
		if e != nil {
			t.Fatal(e)
		}
		p.win.copy(value)
		r, in, e := p.run(t, back())
		if e != nil || r.Text != value {
			t.Fatal("return", e)
		}
		t.Logf("UTF-8 payload %d bytes | TLS bytes both ways per switch | to Win %d, to Mac %d", size, out, in)
	}
}

func TestWindowsPrivacyFlags(t *testing.T) {
	for _, tc := range []struct {
		kind   uintptr
		marker string
		value  []byte
		block  bool
	}{
		{0, "", nil, false},
		{15, "", nil, true}, {8, "", nil, true}, {2, "", nil, true}, {17, "", nil, true},
		{0, "FileGroupDescriptorW", nil, true}, {0, "PNG", nil, true},
		{0, "ExcludeClipboardContentFromMonitorProcessing", nil, true},
		{0, "CanIncludeInClipboardHistory", []byte{0, 0, 0, 0}, true},
		{0, "CanUploadToCloudClipboard", []byte{0, 0, 0, 0}, true},
		{0, "CanUploadToCloudClipboard", []byte{1, 0, 0, 0}, false},
		{0, "CanIncludeInClipboardHistory", []byte{1, 0, 0, 0}, false},
		{0, "CanUploadToCloudClipboard", nil, true},
	} {
		reg := func(s string) uintptr {
			if s == tc.marker {
				return 1001
			}
			return 1000
		}
		avail := func(k uintptr) bool { return k == tc.kind || k == 1001 }
		get := func(k uintptr, n int) ([]byte, error) {
			if k != 1001 || n != 4 {
				t.Fatal("unexpected data read")
			}
			return tc.value, nil
		}
		if skipText(reg, avail, get) != tc.block {
			t.Fatalf("incorrect handling kind=%d marker=%s", tc.kind, tc.marker)
		}
	}
}
