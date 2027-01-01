package main

import (
	"os"
	"runtime"
	"strings"
	"testing"
)

func BenchmarkClipboardCodec(b *testing.B) {
	for _, entry := range []struct{ label, value string }{
		{"1KiB", strings.Repeat("a", 1024)},
		{"Chinese", strings.Repeat("示例🙂\n", maxText/11)},
		{"Newlines", strings.Repeat("\n", maxText)},
	} {
		b.Run(entry.label, func(b *testing.B) {
			b.ReportAllocs()
			for i := 0; i < b.N; i++ {
				v, e := windowsText(entry.value)
				if e != nil {
					b.Fatal(e)
				}
				s, e := plainText(v)
				if e != nil || s != entry.value {
					b.Fatal("round trip", e)
				}
			}
		})
	}
}

// A fresh link per switch and one long-lived desktop clipboard. Force collection
// only in this test to distinguish retained data from short-lived allocations.
func TestSessionLifetime(t *testing.T) {
	if testing.Short() || os.Getenv("BTS_MEMORY_TEST") != "1" {
		t.Skip("opt in with BTS_MEMORY_TEST=1")
	}
	p := newPair()
	small, full := strings.Repeat("a", 1024), strings.Repeat("\n", maxText)
	snapshot := func(n int) (uint64, int) {
		runtime.GC()
		var m runtime.MemStats
		runtime.ReadMemStats(&m)
		g := runtime.NumGoroutine()
		t.Logf("%d exchanges, heap after GC %d KiB, goroutines %d", n, m.HeapAlloc>>10, g)
		return m.HeapAlloc, g
	}
	var start uint64
	var g int
	for i := 1; i <= 2500; i++ {
		val := small
		if i%5 == 0 {
			val = full
		}
		p.must(t, enter(val))
		p.win.copy(small)
		if r := p.must(t, back()); r.Text != small || p.st.session != "" || p.st.baseline != 0 {
			t.Fatal("session retained or reply missing")
		}
		if i == 50 {
			start, g = snapshot(2 * i)
		}
		if i%500 == 0 {
			use, goroutines := snapshot(2 * i)
			if use > start+(2<<20) || goroutines > g+2 {
				t.Fatal("unexpected retained memory or goroutines")
			}
		}
	}
	runtime.KeepAlive(p)
}

func TestNewlineAndSurrogateBoundaries(t *testing.T) {
	for _, v := range []struct{ source, expected string }{
		{"\r", "\r"}, {"\r\n", "\n"}, {"\n\r", "\n\r"}, {"\r\r\n", "\r\n"},
		{"😃\n\uFFFD\r\n", "\U0001F603\n\uFFFD\n"},
		{strings.Repeat("🐈", maxText/4), strings.Repeat("🐈", maxText/4)},
	} {
		b, e := windowsText(v.source)
		if e != nil {
			t.Fatal(e)
		}
		s, e := plainText(b)
		if e != nil || s != v.expected {
			t.Fatal("unexpected text after conversion", e)
		}
	}
}
