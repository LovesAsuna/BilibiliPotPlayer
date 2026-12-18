package main

import (
	"context"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"testing/synctest"
	"time"
)

const testQR = `{"code":0,"data":{"url":"https://account.bilibili.com/h5/account-h5/auth/scan-web?navhide=1&qrcode_key=demo-key","qrcode_key":"demo-key"}}`

func qrClient(t *testing.T, body string, cookies ...string) *http.Client {
	t.Helper()
	client := newClient()
	client.Transport = transport(func(req *http.Request) (*http.Response, error) {
		if req.Method != http.MethodGet || req.Header.Get("Cookie") != "" ||
			(req.URL.String() != passport+"qrcode/generate" && req.URL.String() != passport+"qrcode/poll?qrcode_key=demo-key") {
			t.Fatal("unexpected login endpoint or outgoing credentials")
		}
		h := http.Header{}
		for _, c := range cookies {
			h.Add("Set-Cookie", c+"; Secure; HttpOnly; Path=/")
		}
		return &http.Response{StatusCode: 200, Header: h, Body: io.NopCloser(strings.NewReader(body))}, nil
	})
	return client
}

func TestGenerateQR(t *testing.T) {
	qr, key, err := generateQR(t.Context(), qrClient(t, testQR))
	if err != nil || key != "demo-key" || qr == nil || qr.Image(640).Bounds().Dx() != 640 {
		t.Fatal("could not generate QR image")
	}
	for _, bad := range []string{`{}`, strings.Replace(testQR, "https:", "http:", 1), strings.Replace(testQR, "account.bilibili.com", "example.org", 1), strings.Replace(testQR, "demo-key", "other-key", 1)} {
		if _, _, err := generateQR(t.Context(), qrClient(t, bad)); err != errLogin {
			t.Fatal("accepted untrusted login QR")
		}
	}
}

func TestQRStates(t *testing.T) {
	for _, tc := range []struct {
		body string
		code int
		want error
	}{
		{`{"code":0,"data":{"code":86101}}`, waitingForScan, nil},
		{`{"code":0,"data":{"code":86090}}`, waitingForApproval, nil},
		{`{"code":0,"data":{"code":86038}}`, qrExpired, errExpired},
		{`{"code":-1,"data":{"code":0}}`, 0, errLogin},
		{`{"code":0,"data":{}}`, 0, errLogin},
		{`{"code":0,"data":{"code":0,"refresh_token":"new"}}`, 0, errLogin},
		{`{"code":0,"data":{"code":0,"refresh_token":"new\n"}}`, 0, errLogin},
		{`{"code":0,"data":{"code":1}}`, 1, errLogin},
	} {
		code, login, err := pollQR(t.Context(), qrClient(t, tc.body, "SESSDATA=sample", "bili_jct=sample"), "demo-key")
		if code != tc.code || err != tc.want || login != nil {
			t.Fatalf("unexpected result for code %d", tc.code)
		}
	}
}

func TestQRDeadline(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		ctx, cancel := context.WithTimeout(t.Context(), qrLifetime)
		defer cancel()
		start := time.Now()
		scanned := 0
		client := qrClient(t, `{"code":0,"data":{"code":86090}}`)
		_, err := awaitLogin(ctx, client, "demo-key", func() { scanned++ })
		if err != errExpired || scanned != 1 || time.Since(start) != qrLifetime {
			t.Fatal("scan did not expire correctly")
		}
	})
}

func TestQRWriteBack(t *testing.T) {
	for _, tc := range []struct{ name, token, want string }{
		{"pair", "new-login", "written"}, {"legacy", "new-login", "written"},
		{"no-token", "", "missing-token"}, {"cookie-only", "", "written"}, {"concurrent-edit", "new-login", "changed"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			path := filepath.Join(t.TempDir(), "测试 + 配置.json")
			before := fixture
			if tc.name == "legacy" {
				before = `{"cookie":"", "custom":true}`
			}
			if err := os.WriteFile(path, []byte(before), 0600); err != nil {
				t.Fatal(err)
			}
			snap, err := loadConfig(path)
			if err != nil {
				t.Fatal(err)
			}
			client := qrClient(t, fmt.Sprintf(`{"code":0,"data":{"code":0,"refresh_token":%q,"url":"https://example.invalid/ignore"}}`, tc.token), "SESSDATA=fresh%2Cvalue", "bili_jct=csrf", "DedeUserID=81", "DedeUserID__ckMd5=hash", "sid=new-session", "unknown=ignored")
			_, login, err := pollQR(t.Context(), client, "demo-key")
			if err != nil || login == nil || login.uid != "81" {
				t.Fatal("login not recognized")
			}
			want := before
			if tc.name == "concurrent-edit" {
				want += "\r\n"
				if err := os.WriteFile(path, []byte(want), 0600); err != nil {
					t.Fatal(err)
				}
			}
			if status := login.save(snap, tc.name == "cookie-only"); status != tc.want {
				t.Fatalf("unexpected save result: %s", status)
			}
			if tc.want == "written" {
				newCookie := "SESSDATA=fresh%2Cvalue; bili_jct=csrf; DedeUserID=81; DedeUserID__ckMd5=hash; sid=new-session"
				if tc.name == "legacy" {
					want = `{"cookie":"` + newCookie + `", "refresh_token": "new-login", "custom":true}`
				} else {
					want = strings.Replace(want, `SESSDATA=demo; bili_jct=old-csrf; DedeUserID=42; test_pref={\"view\":1}`, newCookie, 1)
					want = strings.Replace(want, "demo-old", tc.token, 1)
				}
			}
			if got, err := os.ReadFile(path); err != nil || string(got) != want {
				t.Fatal("wrong session or changed unrelated config bytes")
			}
			if list, err := os.ReadDir(filepath.Dir(path)); err != nil || len(list) != 1 {
				t.Fatal("scratch file leaked")
			}
		})
	}
}
