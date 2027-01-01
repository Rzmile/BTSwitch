package main

import (
	"crypto/tls"
	"net"
	"testing"
	"time"
)

func TestProvisionAndReconnect(t *testing.T) {
	for _, mode := range []string{"decline", "new", "known", "legacy"} {
		t.Run(mode, func(t *testing.T) {
			mac, win := net.Pipe()
			defer mac.Close()
			mac.SetDeadline(time.Now().Add(3 * time.Second))
			win.SetDeadline(time.Now().Add(3 * time.Second))
			saved := newKey()
			key := saved
			done := make(chan error, 1)
			go func() {
				defer win.Close()
				raw, issued, err := readHello(win, func() bool { return mode == "new" })
				if err != nil {
					done <- err
					return
				}
				if (issued != "") != (mode == "new") {
					done <- errProtocol
					return
				}
				code := saved
				if issued != "" {
					code = issued
				}
				cfg, _ := secureConfig(code, true)
				c := tls.Server(raw, cfg)
				cb := &mock{seq: 1}
				var st serverState
				if mode == "legacy" {
					_, err = st.handle(c, cb, 1)
				} else {
					err = st.serve(c, cb, 1, func(op string, sent bool, err error) {
						if op == "text-enter" && sent {
							cb.copy("回传")
						}
					})
				}
				if cb.readCount > 1 || cb.publishCount > 1 {
					t.Error("replayed")
				}
				done <- err
			}()
			if mode == "new" || mode == "decline" {
				got, err := enrollClient(mac)
				if mode == "decline" {
					if err == nil || got != "" || <-done == nil {
						t.Fatal("declined peer enrolled")
					}
					return
				}
				if err != nil || got == saved {
					t.Fatalf("invalid provisioning: %v", err)
				}
				key = got
			}
			cfg, _ := secureConfig(key, false)
			c := tls.Client(mac, cfg)
			live, err := startLink(c)
			if err != nil || live == (mode == "legacy") {
				t.Fatalf("negotiation: %v %v", live, err)
			}
			if live {
				if _, err = exchange(c, enter("test")); err != nil {
					t.Fatal(err)
				}
				r, err := exchange(c, back())
				if err != nil || r.Text != "回传" {
					t.Fatalf("round trip: %v", err)
				}
			}
			mac.Close()
			<-done
		})
	}
}
