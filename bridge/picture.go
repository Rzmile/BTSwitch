package main

import (
	"bytes"
	"encoding/binary"
	"image"
	"image/color"
	"image/jpeg"
	"image/png"
)

var le = binary.LittleEndian

// Accept packed 24/32 bit Windows bitmaps only. Read rows in place, including
// DWORD padding. Reject unsupported masks, compressed or truncated inputs.
func unpackDIB(b []byte) (*image.NRGBA, error) {
	if len(b) < 40 {
		return nil, errPicture
	}
	off := int(le.Uint32(b))
	switch off {
	case 40, 52, 56, 108, 124:
	default:
		return nil, errPicture
	}
	w, h := int(int32(le.Uint32(b[4:]))), int(int32(le.Uint32(b[8:])))
	top := h < 0
	if top {
		h = -h
	}
	bits, comp := le.Uint16(b[14:]), le.Uint32(b[16:])
	if !validSource(w, h) || le.Uint16(b[12:]) != 1 || (bits != 24 && bits != 32) || le.Uint32(b[32:]) != 0 || off > len(b) {
		return nil, errPicture
	}
	alpha := false
	if comp == 3 {
		if off == 40 {
			off += 12
		}
		if bits != 32 || len(b) < 52 || le.Uint32(b[40:]) != 0xff0000 || le.Uint32(b[44:]) != 0xff00 || le.Uint32(b[48:]) != 0xff {
			return nil, errPicture
		}
		alpha = off >= 56 && le.Uint32(b[52:]) == 0xff000000
	} else if comp != 0 {
		return nil, errPicture
	}
	step := int(bits / 8)
	stride := (w*step + 3) &^ 3
	if len(b)-off < stride*h {
		return nil, errPicture
	}
	// The snapshot is private. Reuse its 32-bit rows instead of allocating
	// a second full bitmap (another 32 MiB for a 4K screen).
	if step == 4 {
		rows := b[off : off+stride*h]
		if !top {
			tmp := make([]byte, stride)
			for y := 0; y < h/2; y++ {
				a, z := rows[y*stride:(y+1)*stride], rows[(h-1-y)*stride:(h-y)*stride]
				copy(tmp, a)
				copy(a, z)
				copy(z, tmp)
			}
		}
		for j := 0; j < len(rows); j += 4 {
			rows[j], rows[j+2] = rows[j+2], rows[j]
			if !alpha {
				rows[j+3] = 255
			}
		}
		return &image.NRGBA{Pix: rows, Stride: stride, Rect: image.Rect(0, 0, w, h)}, nil
	}
	dst := image.NewNRGBA(image.Rect(0, 0, w, h))
	for y := 0; y < h; y++ {
		row := h - y - 1
		if top {
			row = y
		}
		src := b[off+row*stride:]
		line := dst.Pix[y*dst.Stride:]
		for x := 0; x < w; x++ {
			i, j := x*step, x*4
			line[j], line[j+1], line[j+2], line[j+3] = src[i+2], src[i+1], src[i], 255
		}
	}
	return dst, nil
}
func validSource(w, h int) bool { return w > 0 && h > 0 && w <= 8192 && h <= 8192 && w*h <= 16<<20 }

// CF_DIB fallback for applications without PNG support. Flatten transparent
// areas on white, and also publish the original PNG for alpha-aware apps.
func packDIB(b []byte) ([]byte, error) {
	if checkPicture(b) != nil {
		return nil, errPicture
	}
	src, _, err := image.Decode(bytes.NewReader(b))
	if err != nil {
		return nil, errPicture
	}
	w, h := src.Bounds().Dx(), src.Bounds().Dy()
	stride := (3*w + 3) &^ 3
	d := make([]byte, 40+stride*h)
	le.PutUint32(d, 40)
	le.PutUint32(d[4:], uint32(w))
	le.PutUint32(d[8:], uint32(h))
	le.PutUint16(d[12:], 1)
	le.PutUint16(d[14:], 24)
	le.PutUint32(d[20:], uint32(stride*h))
	for y := 0; y < h; y++ {
		row := d[40+(h-1-y)*stride:]
		for x := 0; x < w; x++ {
			r, g, b, a := pixel(src, x, y)
			white := uint32(65535) - a
			row[x*3], row[x*3+1], row[x*3+2] = byte((b+white)>>8), byte((g+white)>>8), byte((r+white)>>8)
		}
	}
	return d, nil
}
func pixel(src image.Image, x, y int) (uint32, uint32, uint32, uint32) {
	switch v := src.(type) {
	case *image.RGBA:
		return v.RGBAAt(x, y).RGBA()
	case *image.NRGBA:
		return v.NRGBAAt(x, y).RGBA()
	case *image.YCbCr:
		return v.YCbCrAt(x, y).RGBA()
	}
	return src.At(x, y).RGBA()
}

type cappedPNG struct {
	bytes.Buffer
	limit int
}

func (p *cappedPNG) Write(b []byte) (int, error) {
	if len(b) > p.limit-p.Len() {
		return 0, errPicture
	}
	return p.Buffer.Write(b)
}
func encodePicture(raw []byte, isPNG bool) ([]byte, error) {
	var src image.Image
	var err error
	if isPNG {
		cfg, e := png.DecodeConfig(bytes.NewReader(raw))
		if e != nil || !validSource(cfg.Width, cfg.Height) {
			return nil, errPicture
		}
		src, err = png.Decode(bytes.NewReader(raw))
	} else {
		src, err = unpackDIB(raw)
	}
	if err != nil {
		return nil, errPicture
	}
	w, h := src.Bounds().Dx(), src.Bounds().Dy()
	opaque := false
	if v, ok := src.(interface{ Opaque() bool }); ok {
		opaque = v.Opaque()
	}
	if validPixels(w, h) {
		p := cappedPNG{limit: maxPicture}
		// Stop encoding once this opaque image would fall back to JPEG.
		if opaque {
			p.limit = 700 << 10
		}
		encoder := png.Encoder{CompressionLevel: png.BestSpeed}
		err = encoder.Encode(&p, src)
		if err == nil {
			return p.Bytes(), nil
		}
	}
	if !opaque {
		return nil, errPicture
	}
	if size := max(w, h); size > 1920 {
		dx, dy := max(1, w*1920/size), max(1, h*1920/size)
		small := image.NewRGBA(image.Rect(0, 0, dx, dy))
		for y := 0; y < dy; y++ {
			for x := 0; x < dx; x++ {
				r, g, b, _ := pixel(src, x*w/dx, y*h/dy)
				small.SetRGBA(x, y, color.RGBA{byte(r >> 8), byte(g >> 8), byte(b >> 8), 255})
			}
		}
		src = small
	} else if pixels, ok := src.(*image.NRGBA); ok {
		// All alpha bytes are 255 here. RGBA and NRGBA have identical
		// storage in this case, and jpeg.Encode can read RGBA directly
		// instead of allocating a color interface for each pixel.
		src = &image.RGBA{Pix: pixels.Pix, Stride: pixels.Stride, Rect: pixels.Rect}
	}
	var out bytes.Buffer
	if jpeg.Encode(&out, src, &jpeg.Options{Quality: 80}) != nil || out.Len() > maxPicture {
		return nil, errPicture
	}
	return out.Bytes(), nil
}
