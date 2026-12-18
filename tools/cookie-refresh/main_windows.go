package main

import (
	"context"
	"crypto/sha256"
	"fmt"
	"net/url"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"syscall"
	"time"
	"unsafe"
)

var (
	kernel32     = syscall.NewLazyDLL("kernel32.dll")
	advapi32     = syscall.NewLazyDLL("advapi32.dll")
	createMutex  = kernel32.NewProc("CreateMutexW")
	releaseMutex = kernel32.NewProc("ReleaseMutex")
	replaceFileW = kernel32.NewProc("ReplaceFileW")
	getFileACL   = advapi32.NewProc("GetFileSecurityW")
	setFileACL   = advapi32.NewProc("SetFileSecurityW")
)

func protectScratch(path, scratch string) error {
	src, err := syscall.UTF16PtrFromString(path)
	if err != nil {
		return err
	}
	dst, err := syscall.UTF16PtrFromString(scratch)
	if err != nil {
		return err
	}
	const dacl = 4
	var size uint32
	getFileACL.Call(uintptr(unsafe.Pointer(src)), dacl, 0, 0, uintptr(unsafe.Pointer(&size)))
	if size == 0 || size > 1<<20 {
		return errConfig
	}
	buf := make([]byte, size)
	ok, _, callErr := getFileACL.Call(uintptr(unsafe.Pointer(src)), dacl, uintptr(unsafe.Pointer(&buf[0])), uintptr(size), uintptr(unsafe.Pointer(&size)))
	if ok == 0 {
		return callErr
	}
	// Apply the existing ACL before the temp file receives any credentials.
	const protectedDACL = 0x80000000
	ok, _, callErr = setFileACL.Call(uintptr(unsafe.Pointer(dst)), dacl|protectedDACL, uintptr(unsafe.Pointer(&buf[0])))
	if ok == 0 {
		return callErr
	}
	return nil
}

func replaceFile(path, scratch string) error {
	dst, err := syscall.UTF16PtrFromString(path)
	if err != nil {
		return err
	}
	src, err := syscall.UTF16PtrFromString(scratch)
	if err != nil {
		return err
	}
	// ReplaceFileW preserves the original Windows ACL.
	ok, _, callErr := replaceFileW.Call(uintptr(unsafe.Pointer(dst)), uintptr(unsafe.Pointer(src)), 0, 0, 0, 0)
	if ok == 0 {
		return callErr
	}
	return nil
}

func run(arg string) string {
	path, err := url.QueryUnescape(arg)
	if err != nil || strings.ContainsRune(path, 0) || strings.HasPrefix(path, `\\`) {
		return "config-error"
	}
	return withConfigLock(path, func(path string) string {
		ctx, cancel := context.WithTimeout(context.Background(), 12*time.Second)
		defer cancel()
		return refreshConfig(ctx, newClient(), path, protectScratch, replaceFile)
	})
}

func withConfigLock(path string, action func(string) string) string {
	path, err := filepath.Abs(path)
	if err != nil || len(filepath.VolumeName(path)) != 2 {
		return "config-error"
	}
	name, _ := syscall.UTF16PtrFromString(fmt.Sprintf(`Local\BilibiliPotPlayerCookie-%x`, sha256.Sum256([]byte(strings.ToLower(path)))))
	runtime.LockOSThread()
	defer runtime.UnlockOSThread()
	mutex, _, _ := createMutex.Call(0, 0, uintptr(unsafe.Pointer(name)))
	if mutex == 0 {
		return "config-error"
	}
	defer syscall.CloseHandle(syscall.Handle(mutex))
	wait, err := syscall.WaitForSingleObject(syscall.Handle(mutex), 0)
	if err != nil || (wait != syscall.WAIT_OBJECT_0 && wait != syscall.WAIT_ABANDONED) {
		return "busy"
	}
	defer releaseMutex.Call(mutex)
	return action(path)
}

func main() {
	// PotPlayer always passes an encoded path and expects only a status on stdout.
	if len(os.Args) == 1 {
		showLogin()
		return
	}
	if len(os.Args) != 2 || os.Args[1] == "" {
		fmt.Fprint(os.Stdout, "config-error")
		return
	}
	fmt.Fprint(os.Stdout, run(os.Args[1]))
}
