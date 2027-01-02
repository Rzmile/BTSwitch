package main

import (
	"bytes"
	"crypto/ed25519"
	"crypto/rand"
	"crypto/sha256"
	"crypto/tls"
	"crypto/x509"
	"encoding/base32"
	"encoding/binary"
	"encoding/json"
	"errors"
	"io"
	"math/big"
	"net"
	"strings"
	"time"
	"unicode/utf8"
)

var encoding = base32.StdEncoding.WithPadding(base32.NoPadding)

func newKey() string {
	b := make([]byte, 16)
	if _, err := rand.Read(b); err != nil {
		panic(err)
	}
	return encoding.EncodeToString(b)
}

// A random 128-bit pairing code provisions two role-specific Ed25519 keys.
// Pin the exact peer certificate as the sole trust anchor on each side.
func secureConfig(code string, server bool) (*tls.Config, error) {
	code = strings.ToUpper(strings.ReplaceAll(strings.TrimSpace(code), "-", ""))
	secret, e := encoding.DecodeString(code)
	if e != nil || len(secret) != 16 || encoding.EncodeToString(secret) != code {
		return nil, errors.New("配对码应为 Windows 显示的 26 位字符")
	}
	cert := func(role string) (tls.Certificate, error) {
		seed := sha256.Sum256(append([]byte("BTSwitch/text/1/"+role+"/"), secret...))
		key := ed25519.NewKeyFromSeed(seed[:])
		template := &x509.Certificate{SerialNumber: big.NewInt(1), DNSNames: []string{role + ".btswitch.invalid"}, NotBefore: time.Unix(1704067200, 0), NotAfter: time.Unix(4102444800, 0), KeyUsage: x509.KeyUsageDigitalSignature, ExtKeyUsage: []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth, x509.ExtKeyUsageClientAuth}}
		der, err := x509.CreateCertificate(rand.Reader, template, template, key.Public(), key)
		if err != nil {
			return tls.Certificate{}, err
		}
		leaf, err := x509.ParseCertificate(der)
		return tls.Certificate{Certificate: [][]byte{der}, PrivateKey: key, Leaf: leaf}, err
	}
	self, err := cert("mac")
	if err != nil {
		return nil, err
	}
	other, err := cert("win")
	if err != nil {
		return nil, err
	}
	if server {
		self, other = other, self
	}
	roots := x509.NewCertPool()
	roots.AddCert(other.Leaf)
	c := &tls.Config{Certificates: []tls.Certificate{self}, NextProtos: []string{protocol}, MinVersion: tls.VersionTLS13, SessionTicketsDisabled: true}
	if server {
		c.ClientAuth = tls.RequireAndVerifyClientCert
		c.ClientCAs = roots
	} else {
		c.ServerName = "win.btswitch.invalid"
		c.RootCAs = roots
	}
	return c, nil
}

// The authenticated stream carries a small JSON envelope and a separate UTF-8
// payload. No filesystem paths, logs or text in protocol errors.
const maxText = 64 << 10
const maxHeader = 1024
const protocol = "btswitch-text/1"

type message struct {
	Op, Session string
	Flow        bool `json:",omitempty"` // optional paced transfers with receiver credits for image replies
	Keep        bool `json:",omitempty"`
	Size        int
	Picture     int  `json:",omitempty"`
	Images      bool `json:",omitempty"`
}
type request struct {
	Image                           []byte `json:"-"`
	ImageSize                       int    `json:",omitempty"`
	Images                          bool   `json:",omitempty"`
	AudioPriority                   bool   `json:",omitempty"`
	ForceSlow                       bool   `json:",omitempty"`
	quiet                           func() bool
	Tick                            progressFn `json:"-"`
	Address, Key, Op, Session, Text string
	Live, Enroll                    bool
	Port                            int
}
type result struct {
	Image     []byte `json:"-"`
	ImageSize int    `json:",omitempty"`
	Images    bool   `json:",omitempty"`
	Benchmark string `json:",omitempty"`
	Text      string
	Error     string
	Keep      bool   `json:",omitempty"`
	NewKey    string `json:",omitempty"`
	Retry     bool   `json:",omitempty"`
}

func validateText(s string) error {
	if len(s) > maxText {
		return errors.New("文字超过 64 KiB，请分段复制")
	}
	if !utf8.ValidString(s) || strings.IndexByte(s, 0) >= 0 {
		return errors.New("不支持的文字编码或空字符")
	}
	return nil
}

func validSession(v string) bool {
	if len(v) < 8 || len(v) > 64 {
		return false
	}
	for _, c := range v {
		if !(c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9' || c == '-') {
			return false
		}
	}
	return true
}
func writeMessage(w io.Writer, m message) error {
	data, e := json.Marshal(m)
	if e != nil || len(data) > maxHeader {
		return errors.New("无效文字消息")
	}
	packet := make([]byte, len(data)+4)
	binary.BigEndian.PutUint32(packet, uint32(len(data)))
	copy(packet[4:], data)
	_, e = io.Copy(w, bytes.NewReader(packet))
	return e
}
func readMessage(r io.Reader) (m message, err error) {
	var n uint32
	if err = binary.Read(r, binary.BigEndian, &n); err != nil {
		return
	}
	if n == 0 || n > maxHeader {
		return m, errors.New("协议版本不匹配，请检查两端文字版")
	}
	raw := make([]byte, n)
	if _, err = io.ReadFull(r, raw); err != nil {
		return
	}
	if json.Unmarshal(raw, &m) != nil || m.Size < 0 || m.Size > maxText || m.Picture < 0 || m.Picture > maxPicture ||
		(m.Picture != 0 && (m.Size != 0 || (m.Op != "image-enter" && m.Op != "image-probe" && m.Op != "image-data"))) {
		return message{}, errors.New("无效文字消息")
	}
	return m, nil
}
func readText(r io.Reader, n int) (string, error) {
	if n < 0 || n > maxText {
		return "", errors.New("文字超过 64 KiB")
	}
	data := make([]byte, n)
	if _, err := io.ReadFull(r, data); err != nil {
		return "", err
	}
	s := string(data)
	if err := validateText(s); err != nil {
		return "", err
	}
	return s, nil
}

type clipboard interface {
	sequence() uint32
	read(uint32) (string, error)
	// Publish checks the sequence while the clipboard is locked and returns
	// the new sequence before releasing the lock.
	publish(string, uint32) (uint32, error)
}
type serverState struct {
	session  string
	baseline uint32
}

var (
	errChanged     = errors.New("Windows 有新复制内容，已保留。请重新复制后切换")
	errStale       = errors.New("切换会话已结束，请重新切换")
	errProtocol    = errors.New("请确认两端均使用相同的文字剪贴板版本")
	errTooLarge    = errors.New("Windows 文字超过 64 KiB，请分段复制")
	errUnavailable = errors.New("Windows 剪贴板正忙或不可用，请重新复制")
)

func (s *serverState) handle(c net.Conn, cb clipboard, atConnect uint32) (bool, error) {
	m, err := readMessage(c)
	if err != nil {
		return false, err
	}
	return s.packet(c, cb, atConnect, m)
}
func (s *serverState) packet(c net.Conn, cb clipboard, atConnect uint32, m message) (bool, error) {
	var err error
	reply := func(op string, n int) error { return writeMessage(c, message{Op: op, Size: n}) }
	fail := func(reason string, e error) (bool, error) { _ = reply(reason, 0); return false, e }
	if m.Op == "text-test" && m.Size == 0 && m.Session == "" {
		return false, reply("text-ok", 0)
	}
	if !validSession(m.Session) {
		return fail("invalid", errProtocol)
	}
	switch m.Op {
	case "image-enter", "image-probe":
		return s.receivePicture(c, cb, atConnect, m)
	case "text-enter":
		*s = serverState{}
		if atConnect == 0 {
			return fail("busy", errUnavailable)
		}
		if err = reply("text-ready", 0); err != nil {
			return false, err
		}
		text, err := readText(c, m.Size)
		if err != nil {
			return fail("invalid", err)
		}
		seq := atConnect
		if len(text) > 0 {
			seq, err = cb.publish(text, atConnect)
			if errors.Is(err, errChanged) {
				return fail("changed", err)
			}
			if err != nil || seq == 0 {
				return fail("busy", errUnavailable)
			}
		}
		if err = reply("text-ok", 0); err != nil {
			return false, err
		}
		*s = serverState{session: m.Session, baseline: seq}
		return len(text) > 0, nil
	case "text-return":
		if m.Session != s.session || m.Size != 0 {
			return fail("stale", errStale)
		}
		base := s.baseline
		// Consume once, even on a disconnect. Never read again on a retry.
		*s = serverState{}
		if board, ok := cb.(pictureBoard); ok && m.Images {
			pic, e := board.readPicture(base)
			if errors.Is(e, errChanged) {
				return fail("changed", e)
			}
			if e != nil {
				return fail("image-invalid", e)
			}
			if len(pic) > 0 {
				return true, sendBackPicture(c, board, pic, m.Flow)
			}
		}
		text, err := cb.read(base)
		if errors.Is(err, errTooLarge) || len(text) > maxText {
			return fail("large", errTooLarge)
		}
		if err != nil {
			return fail("busy", errUnavailable)
		}
		if err = validateText(text); err != nil {
			return fail("invalid", err)
		}
		if err = reply("text-data", len(text)); err != nil {
			return false, err
		}
		if text != "" {
			if _, err = io.WriteString(c, text); err != nil {
				return false, err
			}
		}
		ack, err := readMessage(c)
		if err != nil {
			return false, err
		}
		if ack.Op != "text-ok" || ack.Size != 0 || ack.Session != "" {
			return false, errProtocol
		}
		return len(text) > 0, nil
	default:
		return fail("invalid", errProtocol)
	}
}

func exchange(c net.Conn, q request) (result, error) {
	var res result
	if len(q.Image) > 0 {
		return sendPicture(c, q)
	}
	if q.Op != "test" && q.Op != "enter" && q.Op != "return" || q.Op != "enter" && q.Text != "" ||
		q.Op != "test" && !validSession(q.Session) || q.Op == "test" && q.Session != "" {
		return res, errProtocol
	}
	if err := validateText(q.Text); err != nil {
		return res, err
	}
	flow := q.Images && q.Op == "return" && q.quiet != nil
	if err := writeMessage(c, message{Op: "text-" + q.Op, Session: q.Session, Size: len(q.Text), Images: q.Images && q.Op == "return", Flow: flow}); err != nil {
		return res, err
	}
	expect := func(op string) (int, error) {
		m, e := readMessage(c)
		if e != nil {
			return 0, e
		}
		if op == "text-data" && q.Images && m.Op == "image-data" && m.Picture > 0 && m.Session == "" {
			if m.Flow && !flow {
				return 0, errProtocol
			}
			flow = m.Flow
			return -m.Picture, nil
		}
		if m.Op == op && m.Session == "" && (op == "text-data" || m.Size == 0) {
			return m.Size, nil
		}
		switch m.Op {
		case "image-invalid":
			return 0, errPicture
		case "changed":
			return 0, errChanged
		case "stale":
			return 0, errStale
		case "busy":
			return 0, errUnavailable
		case "large":
			return 0, errTooLarge
		}
		return 0, errProtocol
	}
	switch q.Op {
	case "enter":
		if _, e := expect("text-ready"); e != nil {
			return res, e
		}
		if q.Text != "" {
			if _, e := io.WriteString(c, q.Text); e != nil {
				return res, e
			}
		}
	case "return":
		n, e := expect("text-data")
		if e != nil {
			return res, e
		}
		if n < 0 {
			return receiveBack(c, -n, q.Tick, flow, q.quiet)
		}
		if res.Text, e = readText(c, n); e != nil {
			return result{}, e
		}
		if e = writeMessage(c, message{Op: "text-ok"}); e != nil {
			return result{}, e
		}
		return res, nil
	}
	_, e := expect("text-ok")
	return res, e
}

// Negotiate reuse before ever handing a switch request to the transport.
// v1.10.0 replies text-ok without Keep, then closes. Never replay a transfer.
func startLink(c net.Conn, supports ...*bool) (bool, error) {
	if err := writeMessage(c, message{Op: "text-test", Keep: true}); err != nil {
		return false, err
	}
	m, err := readMessage(c)
	if err != nil {
		return false, err
	}
	if m.Op != "text-ok" || m.Session != "" || m.Size != 0 {
		return false, errProtocol
	}
	if len(supports) > 0 {
		*supports[0] = m.Keep && m.Images
	}
	return m.Keep, nil
}

// One authenticated pipe, one owner. An idle receiver blocks on the first
// byte, with no timer and no clipboard access. Once a frame begins, limit it.
func (s *serverState) serve(c net.Conn, cb clipboard, before uint32, report func(string, bool, error)) error {
	live := false
	for {
		var first [1]byte
		if live {
			if _, err := io.ReadFull(c, first[:]); err != nil {
				return err
			}
			before = cb.sequence()
		}
		timeout := time.AfterFunc(15*time.Second, func() { c.Close() })
		var reader io.Reader = c
		if live {
			reader = io.MultiReader(bytes.NewReader(first[:]), c)
		}
		m, err := readMessage(reader)
		if err != nil {
			timeout.Stop()
			return err
		}
		if !live && m == (message{Op: "text-test", Keep: true}) {
			_, pictures := cb.(pictureBoard)
			err = writeMessage(c, message{Op: "text-ok", Keep: true, Images: pictures})
			timeout.Stop()
			if err != nil {
				return err
			}
			report("linked", false, nil)
			live = true
			continue
		}
		if m.Op == "image-probe" {
			timeout.Reset(probeTimeout)
		} else if m.Picture > 0 || m.Images {
			timeout.Reset(pictureTimeout)
		}
		sent, err := s.packet(c, cb, before, m)
		timeout.Stop()
		report(m.Op, sent, err)
		if err != nil || !live {
			return err
		}
	}
}

const joinHeader = "BTSWITCH-PAIR-1\n"

func enrollClient(c net.Conn) (string, error) {
	if _, err := io.WriteString(c, joinHeader); err != nil {
		return "", err
	}
	var code [26]byte
	if _, err := io.ReadFull(c, code[:]); err != nil {
		return "", errors.New("Windows 未同意首次连接，已有配对请保留原设置")
	}
	if _, err := secureConfig(string(code[:]), false); err != nil {
		return "", err
	}
	return string(code[:]), nil
}

type prefixConn struct {
	net.Conn
	r io.Reader
}

func (c *prefixConn) Read(b []byte) (int, error) { return c.r.Read(b) }

// Only on an authenticated, encrypted OS Bluetooth socket. Never send a
// stored pairing code. Approval creates a fresh secret for this connection.
func readHello(c net.Conn, approve func() bool) (net.Conn, string, error) {
	var first [1]byte
	if _, err := io.ReadFull(c, first[:]); err != nil {
		return nil, "", err
	}
	if first[0] == 0x16 {
		return &prefixConn{c, io.MultiReader(bytes.NewReader(first[:]), c)}, "", nil
	}
	if first[0] != joinHeader[0] {
		return nil, "", errProtocol
	}
	tail := make([]byte, len(joinHeader)-1)
	if _, err := io.ReadFull(c, tail); err != nil || string(tail) != joinHeader[1:] || !approve() {
		return nil, "", errProtocol
	}
	code := newKey()
	_, err := io.WriteString(c, code)
	return c, code, err
}
