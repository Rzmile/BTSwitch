package main

import (
	"bytes"
	"errors"
	"io"
	"net"
	"testing"
	"time"
)

type sampledSender struct {
	net.Conn
	sizes []int
	times []time.Time
}

func (s *sampledSender) Write(b []byte) (int, error) {
	s.sizes = append(s.sizes, len(b))
	s.times = append(s.times, time.Now())
	return s.Conn.Write(b)
}

func TestChangingRoute(t *testing.T) {
	for _, reverse := range []bool{false, true} {
		a, b := net.Pipe()
		s := &sampledSender{Conn: a}
		_ = a.SetDeadline(time.Now().Add(4 * time.Second))
		_ = b.SetDeadline(time.Now().Add(4 * time.Second))
		data := bytes.Repeat([]byte{0x22, 0x0a, 0x70}, flowWindow+1)
		received := make([]byte, len(data))
		index := 0
		selectSlow := func() bool { index++; return index == 2 }
		write, read := pictureFlow{quiet: selectSlow}, pictureFlow{}
		if reverse {
			write = pictureFlow{credits: true}
			read = pictureFlow{credits: true, quiet: selectSlow}
		}
		done := make(chan error, 1)
		go func() { done <- movePicture(b, received, false, nil, read) }()
		if e := movePicture(s, data, true, nil, write); e != nil {
			t.Fatal(e)
		}
		if e := <-done; e != nil || !bytes.Equal(data, received) {
			t.Fatal("corrupt picture", e)
		}
		a.Close()
		b.Close()
		if index != 4 || len(s.sizes) != 13 {
			t.Fatal(index, s.sizes)
		}
		for i, n := range s.sizes {
			want := burst
			if i >= 2 && i < 10 {
				want = quietBurst
			}
			if i == 12 {
				want = 3
			}
			if n != want {
				t.Fatal(i, n, want)
			}
			gap := 19 * time.Millisecond
			if i >= 3 && i <= 10 {
				gap = quietPeriod - time.Millisecond
			}
			if i > 0 && s.times[i].Sub(s.times[i-1]) < gap {
				t.Fatal("catch-up burst")
			}
		}
		t.Logf("reverse=%v writes=%v", reverse, s.sizes)
	}
}

// Simulate a fresh Windows copy of the same PNG after the outgoing paste.
type audioBoard struct{ imageBoard }

func (b *audioBoard) readPicture(_ uint32) ([]byte, error) { return b.pic, nil }

func TestPacedImageSession(t *testing.T) {
	for _, probe := range []bool{false, true} {
		a, b := net.Pipe()
		win := &audioBoard{imageBoard{mock: mock{seq: 4}}}
		_ = a.SetDeadline(time.Now().Add(5 * time.Second))
		var state serverState
		done := make(chan struct{})
		go func() { defer close(done); defer b.Close(); _ = state.serve(b, win, 4, func(string, bool, error) {}) }()
		if keep, e := startLink(a); e != nil || !keep {
			t.Fatal(e)
		}
		data := testPNG(t, 90, 51)
		q := request{Op: "enter", Images: true, Image: data, Session: sid, quiet: func() bool { return true }}
		if probe {
			q.Op = "probe"
		}
		res, e := exchange(a, q)
		if e != nil {
			t.Fatal(e)
		}
		if probe {
			if res.Benchmark == "" {
				t.Fatal("missing benchmark")
			}
		} else {
			r := back()
			r.Images = true
			r.quiet = q.quiet
			if res, e = exchange(a, r); e != nil || !bytes.Equal(res.Image, data) {
				t.Fatal(e)
			}
		}
		if _, e = exchange(a, enter("after picture")); e != nil {
			t.Fatal(e)
		}
		a.Close()
		<-done
		if !probe && !bytes.Equal(data, win.pic) {
			t.Fatal("wrong outgoing bytes")
		}
	}
}
func TestPacedReturn(t *testing.T) {
	for _, modern := range []bool{true, false} {
		a, b := net.Pipe()
		_ = a.SetDeadline(time.Now().Add(4 * time.Second))
		payload := testPNG(t, 85, 65)
		done := make(chan error, 1)
		go func() {
			defer b.Close()
			m, err := readMessage(b)
			if err != nil || !m.Flow || m.Op != "text-return" {
				done <- errProtocol
				return
			}
			done <- sendBackPicture(b, &imageBoard{}, payload, modern)
		}()
		req := back()
		req.Images = true
		req.quiet = func() bool { return true }
		res, e := exchange(a, req)
		if e != nil || !bytes.Equal(payload, res.Image) {
			t.Fatal(e)
		}
		a.Close()
		if e := <-done; e != nil {
			t.Fatal(e)
		}
	}
}
func TestInterruptedWindow(t *testing.T) {
	for _, bad := range []bool{false, true} {
		a, b := net.Pipe()
		_ = a.SetDeadline(time.Now().Add(time.Second))
		go func() {
			defer b.Close()
			if bad {
				_, _ = b.Write([]byte{9})
			}
		}()
		err := movePicture(a, []byte{1}, true, nil, pictureFlow{credits: true})
		a.Close()
		if (bad && !errors.Is(err, errProtocol)) || (!bad && !errors.Is(err, io.EOF)) {
			t.Fatal(err)
		}
	}
}
