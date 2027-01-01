// CF_UNICODETEXT uses a trailing UTF-16 NUL and CRLF line endings.
// Kept platform independent so the actual conversion can be tested on either OS.
package main

import (
	"encoding/binary"
	"errors"
	"strings"
	"unicode/utf16"
)

const maxWideBytes = 4*maxText + 2

var errWide = errors.New("Windows 剪贴板的文字格式无效")

func windowsText(s string) ([]byte, error) {
	if e := validateText(s); e != nil {
		return nil, e
	}
	s = strings.ReplaceAll(strings.ReplaceAll(s, "\r\n", "\n"), "\n", "\r\n")
	units := utf16.Encode([]rune(s))
	buf := make([]byte, 2*(len(units)+1))
	for i, c := range units {
		binary.LittleEndian.PutUint16(buf[2*i:], c)
	}
	return buf, nil
}
func plainText(buf []byte) (string, error) {
	if len(buf) > maxWideBytes {
		buf = buf[:maxWideBytes]
	}
	units := make([]uint16, 0, len(buf)/2)
	for i := 0; i+1 < len(buf); i += 2 {
		c := binary.LittleEndian.Uint16(buf[i:])
		if c == 0 {
			s := strings.ReplaceAll(string(utf16.Decode(units)), "\r\n", "\n")
			if len(s) > maxText {
				return "", errTooLarge
			}
			return s, nil
		}
		if c >= 0xd800 && c <= 0xdbff {
			if i+3 >= len(buf) {
				return "", errWide
			}
			next := binary.LittleEndian.Uint16(buf[i+2:])
			if next < 0xdc00 || next > 0xdfff {
				return "", errWide
			}
			units = append(units, c, next)
			i += 2
		} else if c >= 0xdc00 && c <= 0xdfff {
			return "", errWide
		} else {
			units = append(units, c)
		}
	}
	if len(buf) == maxWideBytes {
		return "", errTooLarge
	}
	return "", errWide
}

// Skip file drops, virtual files, bitmaps and clipboard-manager privacy markers
// before asking Windows for the Unicode rendering of a clipboard item.
func skipText(registered func(string) uintptr, available func(uintptr) bool, dataPrefix func(uintptr, int) ([]byte, error)) bool {
	for _, kind := range []uintptr{2, 8, 14, 15, 17} { // bitmap, DIB, EMF, HDROP, DIBV5
		if available(kind) {
			return true
		}
	}
	for _, name := range []string{"ExcludeClipboardContentFromMonitorProcessing", "Clipboard Viewer Ignore", "FileGroupDescriptorW", "FileGroupDescriptor", "FileNameW", "FileName", "PNG", "image/png"} {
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
