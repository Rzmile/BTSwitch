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
const pictureTimeout = 90 * time.Second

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

// Pace the sender, never the reader. Leave time for HID traffic and avoid
// catch-up bursts when the link stalls. Coalesce display updates to ~5 Hz.
func movePicture(c net.Conn, data []byte, send bool, tick progressFn) error {
	if len(data) == 0 || len(data) > maxPicture {
		return errPicture
	}
	var last time.Time
	for at := 0; at < len(data); {
		start := time.Now()
		end := min(at+burst, len(data))
		var err error
		if send {
			var n int
			n, err = c.Write(data[at:end])
			if err == nil && n != end-at {
				return io.ErrShortWrite
			}
		} else {
			_, err = io.ReadFull(c, data[at:end])
		}
		if err != nil {
			return err
		}
		if tick != nil && (last.IsZero() || time.Since(last) >= 200*time.Millisecond || end == len(data)) {
			tick(end, len(data), send)
			last = time.Now()
		}
		if send && end < len(data) {
			time.Sleep(max(time.Millisecond, 20*time.Millisecond-time.Since(start)))
		}
		at = end
	}
	return nil
}
func readPicture(c net.Conn, n int, tick progressFn) ([]byte, error) {
	if n <= 0 || n > maxPicture {
		return nil, errPicture
	}
	data := make([]byte, n)
	if err := movePicture(c, data, false, tick); err != nil {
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
	if err := imageReply(c, "image-ready", 0); err != nil {
		return false, err
	}
	data, err := readPicture(c, m.Picture, board.progress)
	if err != nil {
		return false, err
	}
	if bench {
		// Echo only the caller's own test payload. No clipboard access.
		return false, sendBackPicture(c, board, data)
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
func sendBackPicture(c net.Conn, board pictureBoard, data []byte) error {
	if err := checkPicture(data); err != nil {
		return err
	}
	if err := imageReply(c, "image-data", len(data)); err != nil {
		return err
	}
	if err := movePicture(c, data, true, board.progress); err != nil {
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
func receiveBack(c net.Conn, n int, tick progressFn) (result, error) {
	b, err := readPicture(c, n, tick)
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
	if err := writeMessage(c, message{Op: "image-" + q.Op, Session: q.Session, Picture: len(q.Image)}); err != nil {
		return empty, err
	}
	ack, err := readMessage(c)
	if err != nil {
		return empty, err
	}
	if ack.Op == "busy" {
		return empty, errUnavailable
	}
	if ack != (message{Op: "image-ready"}) {
		return empty, errNeedImages
	}
	start := time.Now()
	if err = movePicture(c, q.Image, true, q.Tick); err != nil {
		return empty, err
	}
	ack, err = readMessage(c)
	if err != nil {
		return empty, err
	}
	sent := time.Since(start)
	if q.Op == "probe" {
		if ack.Op != "image-data" || ack.Picture != len(q.Image) {
			return empty, errProtocol
		}
		start = time.Now()
		echo, err := readPicture(c, ack.Picture, q.Tick)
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
