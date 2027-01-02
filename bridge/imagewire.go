package main

import (
	"bytes"
	"errors"
	"fmt"
	"image"
	_ "image/jpeg"
	_ "image/png"
	"io"
	"net"
	"time"
)

// The clipboard image is one binary payload, never a path, base64 string,
// or set of queued frames. Headers keep the original text size limit.
const maxPicture = 2 << 20
const maxPixels = 4096 * 2160
const burst = 4096
const pictureTimeout = 210 * time.Second
const probeTimeout = 2 * pictureTimeout
const quietPeriod = 50 * time.Millisecond
const quietBurst = 1024
const flowWindow = 8 * 1024

type progressFn func(int, int, bool)
type pictureBoard interface {
	readPicture(uint32) ([]byte, error)
	publishPicture([]byte, uint32) (uint32, error)
	progress(int, int, bool)
}

var errPicture = errors.New("图片太大或格式不支持，请缩小后再复制")
var errNeedImages = errors.New("请将两端都更新到支持图片的版本")

func validPixels(w, h int) bool { return w > 0 && h > 0 && w <= 8192 && h <= 8192 && w*h <= maxPixels }
func checkPicture(data []byte) error {
	if len(data) == 0 || len(data) > maxPicture {
		return errPicture
	}
	cfg, kind, err := image.DecodeConfig(bytes.NewReader(data))
	if err != nil || (kind != "jpeg" && kind != "png") || !validPixels(cfg.Width, cfg.Height) {
		return errPicture
	}
	return nil
}

// A Mac sends one credit per window only when both peers advertised Flow.
// Old peers still exchange a plain byte stream. Small bounded windows let a
// Windows sender follow Mac audio route changes without an unbounded queue.
type pictureFlow struct {
	credits bool
	legacy  bool // old Windows enforces a fixed 90s timeout
	quiet   func() bool
}

func (f pictureFlow) window(c net.Conn, send bool) (bool, error) {
	if !f.credits {
		return f.quiet != nil && f.quiet(), nil
	}
	var flag [1]byte
	if send {
		if _, err := io.ReadFull(c, flag[:]); err != nil {
			return false, err
		}
		if flag[0] > 1 {
			return false, errProtocol
		}
	} else {
		if f.quiet == nil {
			return false, errProtocol
		}
		if f.quiet() {
			flag[0] = 1
		}
		n, err := c.Write(flag[:])
		if err != nil {
			return false, err
		}
		if n != 1 {
			return false, io.ErrShortWrite
		}
	}
	return flag[0] == 1, nil
}

// Pace writes, never read-ahead. Never accumulate credits for missed slots.
func movePicture(c net.Conn, data []byte, send bool, tick progressFn, flow pictureFlow) error {
	if len(data) == 0 || len(data) > maxPicture {
		return errPicture
	}
	var last, next time.Time
	for at := 0; at < len(data); {
		quiet, err := flow.window(c, send)
		if err != nil {
			return err
		}
		size := burst
		period := 20 * time.Millisecond
		if quiet {
			size = quietBurst
			period = quietPeriod
			if flow.legacy && len(data) > 1400*1024 {
				period = 30 * time.Millisecond
			}
		}
		limit := min(at+flowWindow, len(data))
		for at < limit {
			end := min(at+size, limit)
			if send {
				if wait := time.Until(next); wait > 0 {
					time.Sleep(wait)
				}
				next = time.Now().Add(period)
				n, err := c.Write(data[at:end])
				if err != nil {
					return err
				}
				if n != end-at {
					return io.ErrShortWrite
				}
				// Even after a blocking write leave a gap for other devices.
				gapTime := time.Millisecond
				if quiet {
					gapTime = 8 * time.Millisecond
				}
				if gap := time.Now().Add(gapTime); gap.After(next) {
					next = gap
				}
			} else if _, err := io.ReadFull(c, data[at:end]); err != nil {
				return err
			}
			if tick != nil && (last.IsZero() || time.Since(last) >= 200*time.Millisecond || end == len(data)) {
				tick(end, len(data), send)
				last = time.Now()
			}
			at = end
		}
	}
	return nil
}
func readPicture(c net.Conn, n int, tick progressFn, flow pictureFlow) ([]byte, error) {
	if n <= 0 || n > maxPicture {
		return nil, errPicture
	}
	data := make([]byte, n)
	if err := movePicture(c, data, false, tick, flow); err != nil {
		return nil, err
	}
	return data, checkPicture(data)
}
func imageReply(c net.Conn, op string, n int) error {
	return writeMessage(c, message{Op: op, Picture: n})
}
func (s *serverState) receivePicture(c net.Conn, cb clipboard, base uint32, m message) (bool, error) {
	board, ok := cb.(pictureBoard)
	if !ok || m.Size != 0 || m.Picture < 1 || m.Picture > maxPicture {
		return false, errProtocol
	}
	bench := m.Op == "image-probe"
	if !bench {
		*s = serverState{}
		if base == 0 {
			_ = imageReply(c, "busy", 0)
			return false, errUnavailable
		}
	}
	if err := writeMessage(c, message{Op: "image-ready", Flow: m.Flow}); err != nil {
		return false, err
	}
	data, err := readPicture(c, m.Picture, board.progress, pictureFlow{})
	if err != nil {
		return false, err
	}
	if bench {
		// Echo only the caller's own test payload. No clipboard access.
		return false, sendBackPicture(c, board, data, m.Flow)
	}
	seq, err := board.publishPicture(data, base)
	if err != nil || seq == 0 {
		op := "busy"
		if errors.Is(err, errChanged) {
			op = "changed"
		} else if errors.Is(err, errPicture) {
			op = "image-invalid"
		}
		_ = imageReply(c, op, 0)
		if err == nil {
			err = errUnavailable
		}
		return false, err
	}
	if err = imageReply(c, "text-ok", 0); err != nil {
		return false, err
	}
	*s = serverState{session: m.Session, baseline: seq}
	return true, nil
}
func sendBackPicture(c net.Conn, board pictureBoard, data []byte, flow bool) error {
	if err := checkPicture(data); err != nil {
		return err
	}
	if err := writeMessage(c, message{Op: "image-data", Picture: len(data), Flow: flow}); err != nil {
		return err
	}
	if err := movePicture(c, data, true, board.progress, pictureFlow{credits: flow}); err != nil {
		return err
	}
	ack, err := readMessage(c)
	if err != nil {
		return err
	}
	if ack != (message{Op: "text-ok"}) {
		return errProtocol
	}
	return nil
}
func receiveBack(c net.Conn, n int, tick progressFn, flow bool, quiet func() bool) (result, error) {
	b, err := readPicture(c, n, tick, pictureFlow{credits: flow, quiet: quiet})
	if err != nil {
		return result{}, err
	}
	// Verify the entire image before handing it to the pasteboard.
	if _, _, err := image.Decode(bytes.NewReader(b)); err != nil {
		return result{}, errPicture
	}
	return result{Image: b, ImageSize: len(b)}, imageReply(c, "text-ok", 0)
}
func sendPicture(c net.Conn, q request) (result, error) {
	var empty result
	if !validSession(q.Session) || q.Text != "" || !q.Images || (q.Op != "enter" && q.Op != "probe") {
		return empty, errProtocol
	}
	if err := checkPicture(q.Image); err != nil {
		return empty, err
	}
	if err := writeMessage(c, message{Op: "image-" + q.Op, Session: q.Session, Picture: len(q.Image), Flow: q.quiet != nil}); err != nil {
		return empty, err
	}
	ack, err := readMessage(c)
	if err != nil {
		return empty, err
	}
	if ack.Op == "busy" {
		return empty, errUnavailable
	}
	if (ack.Flow && q.quiet == nil) || ack != (message{Op: "image-ready", Flow: ack.Flow}) {
		return empty, errNeedImages
	}
	start := time.Now()
	if err = movePicture(c, q.Image, true, q.Tick, pictureFlow{quiet: q.quiet, legacy: !ack.Flow}); err != nil {
		return empty, err
	}
	ack, err = readMessage(c)
	if err != nil {
		return empty, err
	}
	sent := time.Since(start)
	if q.Op == "probe" {
		if (ack.Flow && q.quiet == nil) || ack.Op != "image-data" || ack.Picture != len(q.Image) {
			return empty, errProtocol
		}
		start = time.Now()
		echo, err := readPicture(c, ack.Picture, q.Tick, pictureFlow{credits: ack.Flow, quiet: q.quiet})
		if err != nil {
			return empty, err
		}
		if !bytes.Equal(q.Image, echo) {
			return empty, errPicture
		}
		if err = imageReply(c, "text-ok", 0); err != nil {
			return empty, err
		}
		return result{Benchmark: fmt.Sprintf("%d B · Mac→Win %.0f ms · Win→Mac %.0f ms", len(q.Image), sent.Seconds()*1000, time.Since(start).Seconds()*1000)}, nil
	}
	switch ack.Op {
	case "changed":
		return empty, errChanged
	case "busy":
		return empty, errUnavailable
	case "image-invalid":
		return empty, errPicture
	}
	if ack != (message{Op: "text-ok"}) {
		return empty, errProtocol
	}
	return empty, nil
}
