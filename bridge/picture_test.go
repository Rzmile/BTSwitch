package main

import (
	"bytes"
	"errors"
	"image"
	"image/color"
	"image/jpeg"
	"image/png"
	"net"
	"testing"
	"time"
)

func testPNG(t *testing.T, w, h int) []byte {
	t.Helper()
	pic := image.NewNRGBA(image.Rect(0, 0, w, h))
	var seed uint32 = 42
	for y := 0; y < h; y++ {
		for x := 0; x < w; x++ {
			seed = seed*1664525 + 1013904223
			pic.SetNRGBA(x, y, color.NRGBA{byte(seed >> 8), byte(seed >> 16), byte(seed >> 24), 255})
		}
	}
	var p bytes.Buffer
	if err := png.Encode(&p, pic); err != nil {
		t.Fatal(err)
	}
	return p.Bytes()
}
func TestPictureDIB(t *testing.T) {
	b := testPNG(t, 19, 23)
	raw, err := packDIB(b)
	if err != nil {
		t.Fatal(err)
	}
	got, err := encodePicture(raw, false)
	if err != nil {
		t.Fatal(err)
	}
	a, _ := png.Decode(bytes.NewReader(b))
	z, e := png.Decode(bytes.NewReader(got))
	if e != nil || a.Bounds() != z.Bounds() {
		t.Fatal(e)
	}
	for y := 0; y < 23; y++ {
		for x := 0; x < 19; x++ {
			if color.NRGBAModel.Convert(a.At(x, y)) != color.NRGBAModel.Convert(z.At(x, y)) {
				t.Fatal("channel or row mismatch")
			}
		}
	}
	top := make([]byte, 48)
	le.PutUint32(top, 40)
	le.PutUint32(top[4:], 1)
	le.PutUint32(top[8:], 0xfffffffe)
	le.PutUint16(top[12:], 1)
	le.PutUint16(top[14:], 32)
	top[42] = 255
	dst, err := unpackDIB(top)
	if err != nil || dst.NRGBAAt(0, 0) != (color.NRGBA{255, 0, 0, 255}) || dst.NRGBAAt(0, 1).R != 0 {
		t.Fatal("top down BGRX")
	}
	for _, v := range [][]byte{nil, top[:39], top[:47], raw[:len(raw)-1]} {
		if _, err := unpackDIB(v); err == nil {
			t.Fatal("accepted short bitmap")
		}
	}
	le.PutUint32(top[4:], 0x7fffffff)
	if _, err := unpackDIB(top); err == nil {
		t.Fatal("accepted oversized bitmap")
	}
	if _, err := packDIB(b[:len(b)/2]); err == nil {
		t.Fatal("accepted incomplete png")
	}
}
func TestPNGBudget(t *testing.T) {
	p := cappedPNG{limit: 8}
	if n, e := p.Write([]byte("12345678")); n != 8 || e != nil {
		t.Fatal(n, e)
	}
	if n, e := p.Write([]byte("9")); n != 0 || !errors.Is(e, errPicture) || p.Len() != 8 {
		t.Fatal("accepted excess bytes")
	}
	// Transparent images retain the larger PNG budget instead of becoming JPEG.
	original := testPNG(t, 650, 420)
	img, e := png.Decode(bytes.NewReader(original))
	if e != nil {
		t.Fatal(e)
	}
	rgba := img.(*image.RGBA)
	rgba.SetRGBA(0, 0, color.RGBA{})
	var input bytes.Buffer
	if e := png.Encode(&input, rgba); e != nil {
		t.Fatal(e)
	}
	out, e := encodePicture(input.Bytes(), true)
	if e != nil || len(out) <= 700<<10 || len(out) > maxPicture {
		t.Fatal(len(out), e)
	}
	result, e := png.Decode(bytes.NewReader(out))
	if e != nil {
		t.Fatal(e)
	}
	if _, _, _, a := result.At(0, 0).RGBA(); a != 0 {
		t.Fatal("alpha lost")
	}
}
func TestOpaqueDIBPhoto(t *testing.T) {
	raw, err := packDIB(testPNG(t, 720, 430))
	if err != nil {
		t.Fatal(err)
	}
	ref, err := unpackDIB(bytes.Clone(raw))
	if err != nil {
		t.Fatal(err)
	}
	var want bytes.Buffer
	if err := jpeg.Encode(&want, ref, &jpeg.Options{Quality: 80}); err != nil {
		t.Fatal(err)
	}
	got, err := encodePicture(raw, false)
	if err != nil || !bytes.Equal(got, want.Bytes()) {
		t.Fatal("opaque DIB JPEG changed", err)
	}
}

func TestPhotoBound(t *testing.T) {
	src := testPNG(t, 2420, 310)
	b, e := encodePicture(src, true)
	if e != nil {
		t.Fatal(e)
	}
	cfg, kind, e := image.DecodeConfig(bytes.NewReader(b))
	if e != nil || kind != "jpeg" || cfg.Width != 1920 || checkPicture(b) != nil {
		t.Fatal("downscale failed", cfg, kind, e)
	}
	if _, err := packDIB(b); err != nil {
		t.Fatal(err)
	}
	t.Logf("synthetic PNG %d bytes -> JPEG %dx%d %d bytes", len(src), cfg.Width, cfg.Height, len(b))
}

type imageBoard struct {
	mock
	pic           []byte
	reads, writes int
}

func (b *imageBoard) readPicture(seq uint32) ([]byte, error) {
	b.reads++
	if seq == b.seq {
		return nil, nil
	}
	return b.pic, nil
}
func (b *imageBoard) publishPicture(data []byte, seq uint32) (uint32, error) {
	b.writes++
	if b.race || seq != b.seq {
		return 0, errChanged
	}
	b.pic = data
	b.seq++
	return b.seq, nil
}
func (b *imageBoard) progress(int, int, bool) {}
func TestImageStream(t *testing.T) {
	for _, mode := range []string{"legacy", "normal", "race", "probe", "short"} {
		t.Run(mode, func(t *testing.T) {
			a, b := net.Pipe()
			defer a.Close()
			_ = a.SetDeadline(time.Now().Add(5 * time.Second))
			win := &imageBoard{mock: mock{seq: 4, race: mode == "race"}}
			var board clipboard = win
			if mode == "legacy" {
				board = &win.mock
			}
			done := make(chan struct{})
			go func() {
				defer close(done)
				defer b.Close()
				var s serverState
				_ = s.serve(b, board, 4, func(string, bool, error) {})
			}()
			var caps bool
			if keep, err := startLink(a, &caps); err != nil || !keep || caps != (mode != "legacy") {
				t.Fatal("negotiation", caps, err)
			}
			payload := testPNG(t, 80, 51)
			q := request{Op: "enter", Session: sid, Image: payload, Images: caps}
			if mode == "probe" {
				q.Op = "probe"
			}
			if mode == "short" {
				if err := writeMessage(a, message{Op: "image-enter", Session: sid, Picture: len(payload)}); err != nil {
					t.Fatal(err)
				}
				if _, err := readMessage(a); err != nil {
					t.Fatal(err)
				}
				a.Write(payload[:10])
			} else {
				result, e := exchange(a, q)
				switch mode {
				case "legacy":
					if e == nil {
						t.Fatal("unexpected image on legacy peer")
					}
					if _, e := exchange(a, enter("hello")); e != nil {
						t.Fatal(e)
					}
				case "race":
					if !errors.Is(e, errChanged) {
						t.Fatal(e)
					}
				case "probe":
					if e != nil || result.Benchmark == "" {
						t.Fatal(e)
					}
				case "normal":
					if e != nil {
						t.Fatal(e)
					}
					if _, e := exchange(a, back()); e != nil {
						t.Fatal(e)
					}
				}
			}
			a.Close()
			<-done
			if (mode == "short" || mode == "probe" || mode == "legacy") && (win.reads != 0 || win.writes != 0) {
				t.Fatal("unexpected clipboard operation")
			}
			if mode == "normal" && (!bytes.Equal(win.pic, payload) || win.reads != 0 || win.writes != 1) {
				t.Fatal("unexpected clipboard state")
			}
		})
	}
}
