package main

import (
	"context"
	"os"
	"path/filepath"
	"strings"

	"github.com/egoist/mygo"
	"github.com/egoist/mygo/ui"
)

type loginWindow struct {
	win          *mygo.Window
	path         string
	config       *configSnapshot
	cancel       context.CancelFunc
	qr           *ui.Bitmap
	login        *webLogin
	status, hint string
	done         bool
}

func showLogin() {
	exe, err := os.Executable()
	if err != nil {
		return
	}
	s := &loginWindow{path: filepath.Join(filepath.Dir(exe), "Bilibili_Config.json")}
	mygo.App.WhenReady(func() {
		s.win = mygo.NewWindow(mygo.WindowOptions{
			Title: "Bilibili 登录 · PotPlayer", Width: 458, Height: 572,
			DisableResize: true, Content: ui.View(s.view),
		})
		s.win.OnClosed(func() { s.stop() })
		s.start()
	})
	if err := mygo.App.Run(); err != nil {
		mygo.Dialog.Message(mygo.MessageOptions{Title: "Bilibili 登录", Message: "无法打开登录窗口，请检查系统图形环境。", Type: mygo.MessageError})
	}
}

func (s *loginWindow) stop() {
	if s.cancel != nil {
		s.cancel()
		s.cancel = nil
	}
	s.qr, s.login, s.config = nil, nil, nil
}

func (s *loginWindow) start() {
	s.stop()
	s.done = false
	if len(filepath.VolumeName(s.path)) != 2 || !strings.EqualFold(filepath.Ext(s.path), ".json") {
		s.status, s.hint = "请选择本机的 JSON 配置文件", "不支持网络共享目录。"
		return
	}
	config, err := loadConfig(s.path)
	if err != nil {
		s.status, s.hint = "未找到有效的插件配置", "请选择包含 cookie 字段的 Bilibili_Config.json。"
		return
	}
	s.config = config
	s.status, s.hint = "正在获取二维码…", "仅连接 B 站，二维码在本机生成。"
	ctx, cancel := context.WithCancel(context.Background())
	s.cancel = cancel
	// All window state changes run on the UI thread. Discard delayed results from older codes.
	update := func(fn func()) {
		s.win.Update(func() {
			if ctx.Err() == nil {
				fn()
			}
		})
	}
	go func() {
		client := newClient()
		defer client.CloseIdleConnections()
		qr, key, err := generateQR(ctx, client)
		var login *webLogin
		if err == nil {
			bitmap := ui.NewBitmap(qr.Image(640))
			update(func() {
				s.qr = bitmap
				s.status, s.hint = "等待扫码", "请使用哔哩哔哩 App 扫一扫，二维码 3 分钟内有效。"
			})
			poll, stop := context.WithTimeout(ctx, qrLifetime)
			defer stop()
			login, err = awaitLogin(poll, client, key, func() {
				update(func() {
					s.qr = nil
					s.status, s.hint = "已扫码", "请在手机上确认登录。"
				})
			})
		}
		update(func() {
			s.qr = nil
			if err != nil {
				s.status, s.hint = err.Error(), "原配置未修改。"
				return
			}
			s.login = login
			s.status = "已确认登录 · UID " + login.uid
			s.hint = "保存将替换配置中的 Cookie 和刷新令牌，启用自动续期。"
			if login.token == "" {
				s.hint = "B 站没有返回刷新令牌。仅保存 Cookie 会清空旧令牌，并停用自动续期。"
			}
		})
	}()
}

func (s *loginWindow) choose() {
	paths, err := mygo.Dialog.Open(mygo.OpenDialogOptions{
		Parent: s.win, Title: "选择 PotPlayer 的 Bilibili 配置", DefaultPath: s.path,
		Filters: []mygo.FileFilter{{Name: "JSON 配置", Extensions: []string{"json"}}},
	})
	if err == nil && len(paths) == 1 {
		s.path = paths[0]
		s.start()
	}
}

func (s *loginWindow) save(cookieOnly bool) {
	switch s.login.save(s.config, cookieOnly) {
	case "written":
		s.stop()
		s.done = true
		s.status, s.hint = "登录信息已保存", "已写入 Cookie 和刷新令牌，请重启 PotPlayer。"
		if cookieOnly {
			s.hint = "已写入 Cookie，自动续期已关闭。请重启 PotPlayer。"
		}
	case "changed":
		s.stop()
		s.status, s.hint = "配置已被修改", "没有覆盖其他更改，请重新扫码。"
	case "busy":
		s.hint = "配置正在续期，请稍后再保存。"
	default:
		s.hint = "写入失败，原配置未修改。请检查文件夹写入权限。"
	}
}

func (s *loginWindow) view(c *ui.Context) {
	t := c.Theme()
	ui.Column(c).Fill().Padding(24).Gap(14).Background(t.Background).Children(func() {
		ui.Text(c, "哔哩哔哩扫码登录").FontSize(23).Bold()
		ui.Row(c).FillWidth().AlignItems(ui.Center).Gap(12).Children(func() {
			ui.Column(c).Grow(1).Basis(0).Gap(4).Children(func() {
				ui.Text(c, filepath.Base(s.path)).Bold().MaxLines(1)
				ui.Text(c, filepath.Dir(s.path)).FillWidth().FontSize(12).TextColor(t.TextMuted).MaxLines(1).Ellipsis("…").Tooltip(s.path)
			})
			if ui.Button(c.Key("choose"), "选择配置").Clicked() {
				s.choose()
			}
		})
		ui.Column(c).Grow(1).FillWidth().Center().Gap(14).Radius(14).Border(1, t.Border).Background(t.Surface).Children(func() {
			if s.qr != nil {
				ui.Image(c, s.qr).Size(224, 224).Label("哔哩哔哩登录二维码")
			} else {
				ui.Text(c, "bilibili").FontSize(35).Bold().TextColor(ui.RGB(251, 114, 153))
				ui.Text(c, s.status).Bold().FontSize(17).MaxWidth(365).Wrap().TextAlign(ui.Center)
			}
		})
		ui.Column(c).FillWidth().Gap(6).Height(76).Children(func() {
			heading := "登录提示"
			switch {
			case s.qr != nil:
				heading = s.status
			case s.done:
				heading = "下一步"
			case s.login != nil:
				heading = "请核对账号和配置文件"
			}
			ui.Text(c, heading).Bold().FontSize(16)
			ui.Text(c, s.hint).FillWidth().Wrap().TextColor(t.TextMuted)
		})
		ui.Row(c).FillWidth().AlignItems(ui.Center).Gap(10).Children(func() {
			if s.done {
				if ui.PrimaryButton(c.Key("done"), "完成").FillWidth().Height(38).Clicked() {
					s.win.Close()
				}
				return
			}
			if s.login != nil {
				cookieOnly := s.login.token == ""
				label := "保存登录信息"
				if cookieOnly {
					label = "仅保存 Cookie"
				}
				if ui.Button(c.Key("again"), "重新扫码").Height(38).Clicked() {
					s.start()
					return
				}
				if ui.PrimaryButton(c.Key("save"), label).Grow(1).Height(38).Clicked() {
					s.save(cookieOnly)
				}
				return
			}
			if ui.Button(c.Key("cancel"), "取消").Height(38).Clicked() {
				s.win.Close()
				return
			}
			if ui.PrimaryButton(c.Key("retry"), "重新获取二维码").Grow(1).Height(38).Clicked() {
				s.start()
			}
		})
	})
}
