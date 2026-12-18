package main

import (
	"bytes"
	"encoding/json"
	"errors"
	"io"
	"os"
	"path/filepath"
	"unicode/utf8"
)

// PotPlayer reads up to 10000 bytes from the same config.
const maxConfig = 10000

var errConfig = errors.New("invalid or changed Bilibili configuration")

type field struct {
	start, end int
	value      string
}

// Mask JSON comments without shifting offsets, so write-back only replaces the two values.
func maskComments(raw []byte) []byte {
	clean := bytes.Clone(raw)
	if bytes.HasPrefix(clean, []byte("\xef\xbb\xbf")) {
		copy(clean, "   ")
	}
	for i := 0; i < len(clean); i++ {
		if clean[i] == '"' {
			for i++; i < len(clean) && clean[i] != '"'; i++ {
				if clean[i] == '\\' {
					i++
				}
			}
			continue
		}
		if clean[i] != '/' || i+1 >= len(clean) {
			continue
		}
		end := i
		switch clean[i+1] {
		case '/':
			for end = i + 2; end < len(clean) && clean[end] != '\n' && clean[end] != '\r'; end++ {
			}
		case '*':
			if n := bytes.Index(clean[i+2:], []byte("*/")); n >= 0 {
				end = i + 4 + n
			}
		}
		if end > i {
			for j := i; j < end; j++ {
				clean[j] = ' '
			}
			i = end - 1
		}
	}
	return clean
}

func credentialFields(raw []byte) (map[string]field, error) {
	clean := maskComments(raw)
	d := json.NewDecoder(bytes.NewReader(clean))
	if tok, err := d.Token(); err != nil || tok != json.Delim('{') || !utf8.Valid(raw) {
		return nil, errConfig
	}
	fields := make(map[string]field, 2)
	for d.More() {
		tok, err := d.Token()
		if err != nil {
			return nil, errConfig
		}
		key, ok := tok.(string)
		if !ok {
			return nil, errConfig
		}
		var value json.RawMessage
		if err := d.Decode(&value); err != nil {
			return nil, errConfig
		}
		if key != "cookie" && key != "refresh_token" {
			continue
		}
		end := int(d.InputOffset())
		start := end - len(value)
		var s string
		if _, duplicate := fields[key]; duplicate || start < 0 || len(value) == 0 || value[0] != '"' || json.Unmarshal(value, &s) != nil {
			return nil, errConfig
		}
		fields[key] = field{start, end, s}
	}
	if tok, err := d.Token(); err != nil || tok != json.Delim('}') {
		return nil, errConfig
	}
	if _, err := d.Token(); err != io.EOF {
		return nil, errConfig
	}
	return fields, nil
}

func readConfig(path string) ([]byte, os.FileInfo, error) {
	info, err := os.Lstat(path)
	if err != nil || !info.Mode().IsRegular() || info.Size() > maxConfig {
		return nil, nil, errConfig
	}
	f, err := os.Open(path)
	if err != nil {
		return nil, nil, errConfig
	}
	defer f.Close()
	opened, err := f.Stat()
	if err != nil || !os.SameFile(info, opened) {
		return nil, nil, errConfig
	}
	raw, err := io.ReadAll(io.LimitReader(f, maxConfig+1))
	if err != nil || len(raw) > maxConfig {
		return nil, nil, errConfig
	}
	return raw, opened, nil
}

func replaceValues(raw []byte, cookieField, tokenField field, cookie, token string) []byte {
	first, _ := json.Marshal(cookie)
	second, _ := json.Marshal(token)
	if tokenField.end == 0 { // Older plugin templates have only a cookie field.
		return bytes.Join([][]byte{raw[:cookieField.start], first, []byte(`, "refresh_token": `), second, raw[cookieField.end:]}, nil)
	}
	if cookieField.start > tokenField.start {
		cookieField, tokenField, first, second = tokenField, cookieField, second, first
	}
	return bytes.Join([][]byte{raw[:cookieField.start], first, raw[cookieField.end:tokenField.start], second, raw[tokenField.end:]}, nil)
}

// A scan may take minutes. Never overwrite edits or a concurrent renewal made since it began.
type configSnapshot struct {
	path          string
	raw           []byte
	info          os.FileInfo
	cookie, token field
}

func loadConfig(path string) (*configSnapshot, error) {
	raw, info, err := readConfig(path)
	if err != nil {
		return nil, errConfig
	}
	fields, err := credentialFields(raw)
	if err != nil || fields["cookie"].end == 0 {
		return nil, errConfig
	}
	return &configSnapshot{path, raw, info, fields["cookie"], fields["refresh_token"]}, nil
}

func (s *configSnapshot) unchanged() bool {
	raw, info, err := readConfig(s.path)
	return err == nil && os.SameFile(info, s.info) && bytes.Equal(raw, s.raw)
}

func discard(file *os.File) {
	file.Close()
	os.Remove(file.Name())
}

func (s *configSnapshot) prepare(protect func(string, string) error) (*os.File, error) {
	file, err := os.CreateTemp(filepath.Dir(s.path), ".bilibili-config-*")
	if err != nil {
		return nil, errConfig
	}
	if protect(s.path, file.Name()) != nil || !s.unchanged() {
		discard(file)
		return nil, errConfig
	}
	return file, nil
}

func (s *configSnapshot) save(file *os.File, cookie, token string, replace func(string, string) error) error {
	updated := replaceValues(s.raw, s.cookie, s.token, cookie, token)
	if len(updated) > maxConfig || file.Chmod(s.info.Mode().Perm()) != nil {
		return errConfig
	}
	if _, err := file.Write(updated); err != nil || file.Sync() != nil || file.Close() != nil {
		return errConfig
	}
	if !s.unchanged() || replace(s.path, file.Name()) != nil {
		return errConfig
	}
	return nil
}
