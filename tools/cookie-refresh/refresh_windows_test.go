package main

import (
	"context"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

const fixture = "\xef\xbb\xbf{\r\n  // user preferences\r\n  \"danmaku\": {\"displayArea\": 0.25},\r\n  \"refresh_token\": /* opt-in */ \"demo-old\",\r\n  \"cookie\": \"SESSDATA=demo; bili_jct=old-csrf; DedeUserID=42; test_pref={\\\"view\\\":1}\",\r\n  \"description\": \"https://example.invalid/*literal*/\"\r\n}\r\n"

type transport func(*http.Request) (*http.Response, error)

func (f transport) RoundTrip(r *http.Request) (*http.Response, error) { return f(r) }

func TestRefreshConfig(t *testing.T) {
	for _, tc := range []struct {
		name, want string
		calls      int
	}{
		{"success", "written", 4},
		{"disabled", "disabled", 0},
		{"unchanged", "unchanged", 1},
		{"redirect", "network-error", 1},
		{"expired", "login-needed", 1},
		{"missing-session", "network-error", 3},
		{"mismatched-account", "network-error", 3},
		{"changed-file", "config-error", 3},
		{"write-failed", "config-error", 3},
		{"confirm-failed", "written-unconfirmed", 4},
	} {
		t.Run(tc.name, func(t *testing.T) {
			path := filepath.Join(t.TempDir(), "account config.json")
			input := fixture
			if tc.name == "disabled" {
				input = strings.Replace(input, `"demo-old"`, `""`, 1)
			}
			if err := os.WriteFile(path, []byte(input), 0600); err != nil {
				t.Fatal(err)
			}
			wantFile := input
			if tc.name == "success" || tc.name == "confirm-failed" {
				wantFile = strings.ReplaceAll(input, "demo-old", "demo-new")
				wantFile = strings.Replace(wantFile, "SESSDATA=demo; bili_jct=old-csrf; DedeUserID=42; test_pref={\\\"view\\\":1}", "test_pref={\\\"view\\\":1}; SESSDATA=renewed; bili_jct=new-csrf; DedeUserID=42", 1)
			}
			assertFile := func() {
				t.Helper()
				got, err := os.ReadFile(path)
				if err != nil || string(got) != wantFile {
					t.Fatalf("unexpected config contents (read error: %v)", err)
				}
			}
			calls := 0
			client := newClient()
			client.Transport = transport(func(req *http.Request) (*http.Response, error) {
				calls++
				res := &http.Response{StatusCode: 200, Header: make(http.Header)}
				body := ""
				if req.URL.Scheme != "https" || req.URL.RawQuery != "" || req.Header.Get("Cookie") == "" {
					t.Fatal("unexpected request destination/headers")
				}
				switch calls {
				case 1:
					if req.URL.String() != passport+"cookie/info" || req.Method != http.MethodGet {
						t.Fatal("did not start with cookie status")
					}
					switch tc.name {
					case "redirect":
						res.StatusCode = 302
						res.Header.Set("Location", "https://example.invalid/")
					case "expired":
						body = `{"code":-101}`
					default:
						body = fmt.Sprintf(`{"code":0,"data":{"refresh":%t,"timestamp":1795923000000}}`, tc.name != "unchanged")
					}
				case 2:
					prefix := web + "/correspond/1/"
					if key, ok := strings.CutPrefix(req.URL.String(), prefix); !ok || len(key) != 256 || !strings.Contains(req.Header.Get("Cookie"), "old-csrf") {
						t.Fatal("invalid correspond request")
					}
					body = `<html><div id="1-name">live_csrf</div></html>`
				case 3:
					if req.URL.String() != passport+"cookie/refresh" || req.Method != http.MethodPost || req.ParseForm() != nil || req.PostForm.Get("refresh_token") != "demo-old" || req.PostForm.Get("csrf") != "old-csrf" || req.PostForm.Get("refresh_csrf") != "live_csrf" {
						t.Fatal("invalid refresh request")
					}
					if tc.name != "missing-session" {
						res.Header.Add("Set-Cookie", "SESSDATA=renewed; Path=/; HttpOnly; Secure")
					}
					res.Header.Add("Set-Cookie", "bili_jct=new-csrf; Path=/")
					if tc.name == "mismatched-account" {
						res.Header.Add("Set-Cookie", "DedeUserID=17; Path=/")
					} else {
						res.Header.Add("Set-Cookie", "DedeUserID=42; Path=/")
					}
					if tc.name == "changed-file" {
						wantFile = strings.Replace(input, "0.25", "0.50", 1)
						if err := os.WriteFile(path, []byte(wantFile), 0600); err != nil {
							t.Fatal(err)
						}
					}
					body = `{"code":0,"data":{"status":0,"refresh_token":"demo-new"}}`
				case 4:
					assertFile() // the old session must not be invalidated before the new one is on disk
					if req.URL.String() != passport+"confirm/refresh" || !strings.Contains(req.Header.Get("Cookie"), "SESSDATA=renewed") || req.ParseForm() != nil || req.PostForm.Get("refresh_token") != "demo-old" || req.PostForm.Get("csrf") != "new-csrf" {
						t.Fatal("invalid confirmation")
					}
					body = `{"code":0}`
					if tc.name == "confirm-failed" {
						body = `{"code":-400}`
					}
				default:
					t.Fatal("unexpected extra request")
				}
				res.Body = io.NopCloser(strings.NewReader(body))
				return res, nil
			})
			replace := replaceFile
			if tc.name == "write-failed" {
				replace = func(string, string) error { return os.ErrPermission }
			}
			if got := refreshConfig(context.Background(), client, path, protectScratch, replace); got != tc.want || calls != tc.calls {
				t.Fatalf("status %q, %d calls; want %q, %d calls", got, calls, tc.want, tc.calls)
			}
			assertFile()
			if entries, err := os.ReadDir(filepath.Dir(path)); err != nil || len(entries) != 1 {
				t.Fatalf("scratch file not cleaned up (read error: %v)", err)
			}
		})
	}
}

func TestConfigInput(t *testing.T) {
	for _, raw := range []string{`{"cookie":"one","cookie":"two"}`, `{"refresh_token":true}`, `{"cookie":"one"} {}`, `{"cookie":"one"} /*`} {
		if _, err := credentialFields([]byte(raw)); err == nil {
			t.Fatal("invalid or ambiguous config accepted")
		}
	}
	path := filepath.Join(t.TempDir(), "测试 config.json")
	if err := os.WriteFile(path, []byte(`{"cookie":"","refresh_token":""}`), 0600); err != nil {
		t.Fatal(err)
	}
	if got := run(url.QueryEscape(path)); got != "disabled" {
		t.Fatalf("got %q for a config without a token", got)
	}
}
