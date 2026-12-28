package cli

import (
	"bytes"
	"context"
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

func TestPlanWorkingTree(t *testing.T) {
	root := t.TempDir()
	git := func(args ...string) {
		t.Helper()
		cmd := exec.Command("git", args...)
		cmd.Dir = root
		if data, err := cmd.CombinedOutput(); err != nil {
			t.Fatalf("%v: %s", err, data)
		}
	}
	invoke := func(code int, args ...string) string {
		t.Helper()
		var b bytes.Buffer
		if got := Run(context.Background(), append([]string{"plan", "--repo-path", root, "--base", "HEAD"}, args...), &b, &b); got != code {
			t.Fatalf("code %d: %s", got, b.String())
		}
		return b.String()
	}
	write := func(name, value string) {
		t.Helper()
		if err := os.WriteFile(filepath.Join(root, name), []byte(value), 0600); err != nil {
			t.Fatal(err)
		}
	}
	git("init", "-q")
	git("-c", "user.name=test", "-c", "user.email=test@example.com", "commit", "-qm", "start", "--allow-empty")
	if !strings.Contains(invoke(0), "No scope profile") {
		t.Fatal("missing fallback")
	}
	if err := os.Mkdir(filepath.Join(root, ".github"), 0700); err != nil {
		t.Fatal(err)
	}
	write(".github/image-scope.json", `{"schema":1,"targets":{"app":["app"],"other":["other"]},"irrelevant":["README.md"],"shared":["lock"]}`)
	write("app", "old")
	git("add", ".")
	git("-c", "user.name=test", "-c", "user.email=test@example.com", "commit", "-qm", "base")
	write("README.md", "new")
	if !strings.Contains(invoke(0), "skip: all paths explicitly irrelevant") {
		t.Fatal("untracked")
	}
	write("app", "new")
	var result struct {
		Scope   string
		Preview bool
		Reasons map[string]string
	}
	if err := json.Unmarshal([]byte(invoke(0, "--format", "json")), &result); err != nil || result.Scope != "subset" || !result.Preview || result.Reasons["app"] != "build: app" {
		t.Fatalf("unexpected preview %+v: %v", result, err)
	}
	git("mv", "app", "other")
	if !strings.Contains(invoke(0), "other · build: other") {
		t.Fatal("renamed input")
	}
	invoke(2, "--format", "xml")
	invoke(1, "--base", "--help")
	write(".github/image-scope.json", "{}")
	invoke(1)
}
