package main

import (
	"fmt"
	"strings"
)

func (w winClip) progress(n, total int, send bool) {
	if w.display == nil {
		return
	}
	label := "接收"
	if send {
		label = "发送"
	}
	p := 100 * n / total
	w.display(fmt.Sprintf("%s图片 [%s%s] %d%%", label, strings.Repeat("=", p/10), strings.Repeat(" ", 10-p/10), p))
}
func (w winClip) readPicture(base uint32) ([]byte, error) {
	if base == 0 || w.sequence() == base {
		return nil, nil
	}
	var raw []byte
	var isPNG bool
	var snapshot uint32
	err := withClipboard(func() error {
		snapshot = w.sequence()
		if snapshot == 0 || snapshot == base || skipPrivate(registered, available, dataPrefix) {
			return nil
		}
		for _, kind := range []uintptr{registered("PNG"), registered("image/png"), 8, 17} {
			if kind == 0 || !available(kind) {
				continue
			}
			isPNG = kind != 8 && kind != 17
			limit := (64 << 20) + 124
			if isPNG {
				limit = 16 << 20
			}
			b, e := dataPrefix(kind, limit+1)
			if e != nil {
				return e
			}
			if len(b) > limit {
				return errPicture
			}
			raw = b
			break
		}
		return nil
	})
	if err != nil || len(raw) == 0 {
		return nil, err
	}
	pic, err := encodePicture(raw, isPNG)
	if w.sequence() != snapshot {
		return nil, errChanged
	}
	return pic, err
}
func (w winClip) publishPicture(b []byte, base uint32) (uint32, error) {
	dib, err := packDIB(b)
	if err != nil {
		return 0, err
	}
	if b[0] == 0x89 {
		return w.publishFormats(base, clipFormat{registered("PNG"), b}, clipFormat{8, dib})
	}
	return w.publishFormats(base, clipFormat{8, dib})
}
