package main

import (
	"bytes"
	"context"
	"crypto/rand"
	"crypto/rsa"
	"crypto/sha256"
	"crypto/x509"
	"encoding/hex"
	"encoding/json"
	"encoding/pem"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"time"
)

const passport = "https://passport.bilibili.com/x/passport-login/web/"
const web = "https://www.bilibili.com"

// Public key and protocol documented in bilibili-API-collect/docs/login/cookie_refresh.md.
const correspondKey = `-----BEGIN PUBLIC KEY-----
MIGfMA0GCSqGSIb3DQEBAQUAA4GNADCBiQKBgQDLgd2OAkcGVtoE3ThUREbio0Eg
Uc/prcajMKXvkCKFCWhJYJcLkcM2DKKcSeFpD/j6Boy538YXnR6VhcuUJOhH2x71
nzPjfdTcqMz7djHum0qSZA0AyCBDABUqCrfNgCiJ00Ra7GmRj+YCK1NJEuewlb40
JNrRuoEUXpabUzGB8QIDAQAB
-----END PUBLIC KEY-----`

var refreshCSRF = regexp.MustCompile(`(?i)<div\b[^>]*\bid\s*=\s*["']1-name["'][^>]*>\s*([a-z0-9_-]{1,256})\s*</div\s*>`)
var tokenPattern = regexp.MustCompile(`^[A-Za-z0-9_-]{1,512}$`)

func correspondPath(timestamp int64) (string, error) {
	block, _ := pem.Decode([]byte(correspondKey))
	key, err := x509.ParsePKIXPublicKey(block.Bytes)
	if err != nil {
		return "", err
	}
	ciphertext, err := rsa.EncryptOAEP(sha256.New(), rand.Reader, key.(*rsa.PublicKey), []byte(fmt.Sprintf("refresh_%d", timestamp)), nil)
	return hex.EncodeToString(ciphertext), err
}

type reply struct {
	Code *int `json:"code"`
	Data struct {
		Refresh      *bool  `json:"refresh"`
		Timestamp    int64  `json:"timestamp"`
		Status       *int   `json:"status"`
		RefreshToken string `json:"refresh_token"`
	} `json:"data"`
}

func newClient() *http.Client {
	return &http.Client{
		Timeout:       5 * time.Second,
		CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
	}
}

func request(ctx context.Context, client *http.Client, endpoint, cookie string, form url.Values) ([]byte, []*http.Cookie, error) {
	method := http.MethodGet
	var body io.Reader
	if form != nil {
		method, body = http.MethodPost, strings.NewReader(form.Encode())
	}
	req, err := http.NewRequestWithContext(ctx, method, endpoint, body)
	if err != nil {
		return nil, nil, err
	}
	req.Header.Set("Cookie", cookie)
	req.Header.Set("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36")
	req.Header.Set("Referer", web+"/")
	if form != nil {
		req.Header.Set("Origin", web)
		req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	}
	res, err := client.Do(req)
	if err != nil {
		return nil, nil, err
	}
	defer res.Body.Close()
	const maxBody = 512 << 10
	data, err := io.ReadAll(io.LimitReader(res.Body, maxBody+1))
	if err != nil || res.StatusCode != http.StatusOK || len(data) > maxBody {
		return nil, nil, fmt.Errorf("unexpected Bilibili response")
	}
	return data, res.Cookies(), nil
}

func loginCookieValues(line string) (map[string]string, error) {
	values := make(map[string]string, 3)
	for _, segment := range strings.Split(line, ";") {
		segment = strings.TrimSpace(segment)
		name, _, _ := strings.Cut(segment, "=")
		switch strings.TrimSpace(name) {
		case "SESSDATA", "bili_jct", "DedeUserID":
			cookies, err := http.ParseCookie(segment)
			if err != nil || len(cookies) != 1 {
				return nil, errConfig
			}
			c := cookies[0]
			if _, duplicate := values[c.Name]; duplicate {
				return nil, errConfig
			}
			values[c.Name] = c.Value
		}
	}
	// Browser-specific optional cookies may contain literal quotes; forward them unchanged.
	return values, nil
}

// Do not reuse old SESSDATA or CSRF values if a successful reply omits either Set-Cookie.
func mergeCookies(old string, user string, cookies []*http.Cookie) (string, string, bool) {
	updates := make(map[string]string)
	for _, c := range cookies {
		switch c.Name {
		case "SESSDATA", "bili_jct", "DedeUserID", "DedeUserID__ckMd5", "sid":
			if c.Value != "" && c.MaxAge >= 0 && c.Valid() == nil {
				updates[c.Name] = c.Value
			}
		}
	}
	csrf := updates["bili_jct"]
	if updates["SESSDATA"] == "" || csrf == "" || (user != "" && updates["DedeUserID"] != "" && updates["DedeUserID"] != user) {
		return "", "", false
	}
	var parts []string
	for _, segment := range strings.Split(old, ";") {
		segment = strings.TrimSpace(segment)
		name, _, ok := strings.Cut(segment, "=")
		if _, replaced := updates[strings.TrimSpace(name)]; ok && !replaced {
			parts = append(parts, segment)
		}
	}
	for _, name := range []string{"SESSDATA", "bili_jct", "DedeUserID", "DedeUserID__ckMd5", "sid"} {
		if value := updates[name]; value != "" {
			parts = append(parts, (&http.Cookie{Name: name, Value: value}).String())
		}
	}
	return strings.Join(parts, "; "), csrf, true
}

// The only output returned to PotPlayer is a fixed status; credentials stay in the config.
func refreshConfig(ctx context.Context, client *http.Client, path string, protect, replace func(string, string) error) string {
	raw, info, err := readConfig(path)
	if err != nil {
		return "config-error"
	}
	fields, err := credentialFields(raw)
	if err != nil {
		return "config-error"
	}
	cookie, token := fields["cookie"], fields["refresh_token"]
	cookie.value, token.value = strings.TrimSpace(cookie.value), strings.TrimSpace(token.value)
	if token.value == "" {
		return "disabled"
	}
	values, err := loginCookieValues(cookie.value)
	if err != nil || !tokenPattern.MatchString(token.value) || values["SESSDATA"] == "" || values["bili_jct"] == "" || strings.ContainsAny(cookie.value, "\r\n") {
		return "login-needed"
	}
	data, _, err := request(ctx, client, passport+"cookie/info", cookie.value, nil)
	var state reply
	if err != nil || json.Unmarshal(data, &state) != nil || state.Code == nil {
		return "network-error"
	}
	if *state.Code == -101 {
		return "login-needed"
	}
	if *state.Code != 0 || state.Data.Refresh == nil {
		return "network-error"
	}
	if !*state.Data.Refresh {
		return "unchanged"
	}
	if state.Data.Timestamp <= 0 {
		return "network-error"
	}
	key, err := correspondPath(state.Data.Timestamp)
	if err != nil {
		return "network-error"
	}
	data, _, err = request(ctx, client, web+"/correspond/1/"+key, cookie.value, nil)
	if err != nil {
		return "network-error"
	}
	csrf := refreshCSRF.FindSubmatch(data)
	if len(csrf) != 2 {
		return "network-error"
	}

	// Check that the target directory is writable before rotating credentials.
	file, err := os.CreateTemp(filepath.Dir(path), ".bilibili-config-*")
	if err != nil {
		return "config-error"
	}
	defer os.Remove(file.Name())
	defer file.Close()
	if protect(path, file.Name()) != nil {
		return "config-error"
	}
	latest, latestInfo, err := readConfig(path)
	if err != nil || !os.SameFile(info, latestInfo) || !bytes.Equal(latest, raw) {
		return "config-error"
	}
	form := url.Values{"csrf": {values["bili_jct"]}, "refresh_csrf": {string(csrf[1])}, "source": {"main_web"}, "refresh_token": {token.value}}
	data, setCookies, err := request(ctx, client, passport+"cookie/refresh", cookie.value, form)
	var refreshed reply
	if err != nil || json.Unmarshal(data, &refreshed) != nil || refreshed.Code == nil {
		return "network-error"
	}
	if *refreshed.Code == -101 || *refreshed.Code == -111 || *refreshed.Code == 86095 {
		return "login-needed"
	}
	newToken := refreshed.Data.RefreshToken
	newCookie, newCSRF, ok := mergeCookies(cookie.value, values["DedeUserID"], setCookies)
	if *refreshed.Code != 0 || refreshed.Data.Status == nil || *refreshed.Data.Status != 0 || !tokenPattern.MatchString(newToken) || newToken == token.value || !ok {
		return "network-error"
	}
	updated := replaceValues(raw, cookie, token, newCookie, newToken)
	if len(updated) > maxConfig || file.Chmod(info.Mode().Perm()) != nil {
		return "config-error"
	}
	if _, err := file.Write(updated); err != nil || file.Sync() != nil || file.Close() != nil {
		return "config-error"
	}
	latest, latestInfo, err = readConfig(path)
	if err != nil || !os.SameFile(info, latestInfo) || !bytes.Equal(latest, raw) || replace(path, file.Name()) != nil {
		return "config-error"
	}

	// Confirm only after persistence: this invalidates the old session, which another client may still use.
	data, _, err = request(ctx, client, passport+"confirm/refresh", newCookie, url.Values{"csrf": {newCSRF}, "refresh_token": {token.value}})
	var confirmed reply
	if err != nil || json.Unmarshal(data, &confirmed) != nil || confirmed.Code == nil || *confirmed.Code != 0 {
		return "written-unconfirmed"
	}
	return "written"
}
