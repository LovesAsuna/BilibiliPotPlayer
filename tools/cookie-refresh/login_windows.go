package main

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/url"
	"strconv"
	"time"

	qrcode "github.com/skip2/go-qrcode"
)

// Web login, not the TV API: only the web token belongs to cookie/refresh.
// https://sessionhu.github.io/bilibili-API-collect/docs/login/login_action/QR.html
const (
	waitingForScan     = 86101
	waitingForApproval = 86090
	qrExpired          = 86038
	qrLifetime         = 180 * time.Second
)

var (
	errLogin   = errors.New("B 站登录响应异常，请重新获取二维码")
	errNetwork = errors.New("连接 B 站失败，请检查网络后重试")
	errExpired = errors.New("二维码已过期，请重新获取")
)

type webLogin struct {
	cookie, token, uid string
}

// The QR URL and key are short-lived secrets. Never log the response, URL or raw HTTP error.
func generateQR(ctx context.Context, client *http.Client) (*qrcode.QRCode, string, error) {
	data, _, err := request(ctx, client, passport+"qrcode/generate", "", nil)
	if err != nil {
		return nil, "", errNetwork
	}
	var result struct {
		Code *int `json:"code"`
		Data struct {
			URL string `json:"url"`
			Key string `json:"qrcode_key"`
		} `json:"data"`
	}
	if json.Unmarshal(data, &result) != nil || result.Code == nil || *result.Code != 0 {
		return nil, "", errLogin
	}
	key := result.Data.Key
	u, err := url.Parse(result.Data.URL)
	if err != nil || u.Scheme != "https" || u.User != nil || u.Host != "account.bilibili.com" ||
		u.Path != "/h5/account-h5/auth/scan-web" || !tokenPattern.MatchString(key) || u.Query().Get("qrcode_key") != key {
		return nil, "", errLogin
	}
	qr, err := qrcode.New(result.Data.URL, qrcode.Medium)
	if err != nil {
		return nil, "", errLogin
	}
	return qr, key, nil
}

func pollQR(ctx context.Context, client *http.Client, key string) (int, *webLogin, error) {
	data, cookies, err := request(ctx, client, passport+"qrcode/poll?qrcode_key="+url.QueryEscape(key), "", nil)
	if err != nil {
		return 0, nil, errNetwork
	}
	var result struct {
		Code *int `json:"code"`
		Data struct {
			Code  *int   `json:"code"`
			Token string `json:"refresh_token"`
		} `json:"data"`
	}
	if json.Unmarshal(data, &result) != nil || result.Code == nil || *result.Code != 0 || result.Data.Code == nil {
		return 0, nil, errLogin
	}
	switch code := *result.Data.Code; code {
	case waitingForScan, waitingForApproval:
		return code, nil, nil
	case qrExpired:
		return code, nil, errExpired
	case 0:
		// Use only this login's Set-Cookie headers. Never merge credentials across accounts.
		cookie, _, ok := mergeCookies("", "", cookies)
		values, err := loginCookieValues(cookie)
		uid, parseErr := strconv.ParseUint(values["DedeUserID"], 10, 64)
		token := result.Data.Token
		if !ok || err != nil || parseErr != nil || uid == 0 || (token != "" && !tokenPattern.MatchString(token)) {
			return 0, nil, errLogin
		}
		return 0, &webLogin{cookie, token, values["DedeUserID"]}, nil
	default:
		return code, nil, errLogin
	}
}

func awaitLogin(ctx context.Context, client *http.Client, key string, onScan func()) (*webLogin, error) {
	ticker := time.NewTicker(2 * time.Second)
	defer ticker.Stop()
	scanned := false
	for {
		select {
		case <-ctx.Done():
			return nil, errExpired
		case <-ticker.C:
			code, login, err := pollQR(ctx, client, key)
			if ctx.Err() != nil {
				return nil, errExpired
			}
			if err != nil || login != nil {
				return login, err
			}
			if code == waitingForApproval && !scanned {
				scanned = true
				onScan()
			}
		}
	}
}

// Lock only for the write, never while waiting for the phone.
func (login *webLogin) save(config *configSnapshot, allowCookieOnly bool) string {
	if login.token == "" && !allowCookieOnly {
		return "missing-token"
	}
	return withConfigLock(config.path, func(_ string) string {
		if !config.unchanged() {
			return "changed"
		}
		file, err := config.prepare(protectScratch)
		if err != nil {
			return "config-error"
		}
		defer discard(file)
		if config.save(file, login.cookie, login.token, replaceFile) != nil {
			return "config-error"
		}
		return "written"
	})
}
