// CF_UNICODETEXT uses a trailing UTF-16 NUL and CRLF line endings.
// Kept platform independent so the actual conversion can be tested on either OS.
package main

import (
	"encoding/binary"
	"errors"
	"strings"
	"unicode/utf16"
	"unicode/utf8"
)

const maxWideBytes = 4*maxText + 2

var errWide = errors.New("Windows 剪贴板的文字格式无效")

// Count UTF-16 units before allocating. In particular, a clipboard full of
// line feeds needs no intermediate CRLF string, rune slice or UTF-16 slice.
func windowsText(s string) ([]byte, error) {
	if err := validateText(s); err != nil {
		return nil, err
	}
	units := 1 // terminating NUL
	for i, r := range s {
		units += utf16.RuneLen(r)
		if r == '\n' && (i == 0 || s[i-1] != '\r') {
			units++
		}
	}
	b := make([]byte, 2*units)
	pos := 0
	put := func(c uint16) {
		binary.LittleEndian.PutUint16(b[pos:], c)
		pos += 2
	}
	for i, r := range s {
		if r == '\n' && (i == 0 || s[i-1] != '\r') {
			put('\r')
		}
		if r > 0xffff {
			high, low := utf16.EncodeRune(r)
			put(uint16(high))
			put(uint16(low))
		} else {
			put(uint16(r))
		}
	}
	return b, nil
}

func plainText(buf []byte) (string, error) {
	if len(buf) < 2 {
		return "", errWide
	}
	buf = buf[:min(len(buf), maxWideBytes)]
	var result strings.Builder
	result.Grow(min(maxText, len(buf)/2-1))
	for i := 0; i+1 < len(buf); i += 2 {
		c := binary.LittleEndian.Uint16(buf[i:])
		if c == 0 {
			return result.String(), nil
		}
		if c == '\r' && i+3 < len(buf) && binary.LittleEndian.Uint16(buf[i+2:]) == '\n' {
			continue
		}
		r := rune(c)
		if utf16.IsSurrogate(r) {
			if i+3 >= len(buf) {
				return "", errWide
			}
			r = utf16.DecodeRune(r, rune(binary.LittleEndian.Uint16(buf[i+2:])))
			if r == utf8.RuneError {
				return "", errWide
			}
			i += 2
		}
		if result.Len()+utf8.RuneLen(r) > maxText {
			return "", errTooLarge
		}
		result.WriteRune(r)
	}
	if len(buf) == maxWideBytes {
		return "", errTooLarge
	}
	return "", errWide
}

// Skip file drops, virtual files, bitmaps and clipboard-manager privacy markers
// before asking Windows for the Unicode rendering of a clipboard item.
func skipText(registered func(string) uintptr, available func(uintptr) bool, dataPrefix func(uintptr, int) ([]byte, error)) bool {
	for _, kind := range []uintptr{2, 8, 14, 17} { // bitmap, DIB, EMF, DIBV5
		if available(kind) {
			return true
		}
	}
	for _, name := range []string{"PNG", "image/png"} {
		if kind := registered(name); kind == 0 || available(kind) {
			return true
		}
	}
	return skipPrivate(registered, available, dataPrefix)
}
func skipPrivate(registered func(string) uintptr, available func(uintptr) bool, dataPrefix func(uintptr, int) ([]byte, error)) bool {
	if available(15) {
		return true
	}
	for _, name := range []string{"ExcludeClipboardContentFromMonitorProcessing", "Clipboard Viewer Ignore", "FileGroupDescriptorW", "FileGroupDescriptor", "FileNameW", "FileName"} {
		if kind := registered(name); kind == 0 || available(kind) {
			return true
		}
	}
	for _, name := range []string{"CanIncludeInClipboardHistory", "CanUploadToCloudClipboard"} {
		kind := registered(name)
		if kind == 0 {
			return true
		}
		if available(kind) {
			b, e := dataPrefix(kind, 4)
			if e != nil || len(b) != 4 || binary.LittleEndian.Uint32(b) != 1 {
				return true
			}
		}
	}
	return false
}
