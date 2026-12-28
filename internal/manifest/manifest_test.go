package manifest

import (
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
)

const validManifest = `schema: 1
components:
  - path: .
    language: go
    dockerfiles:
      - path: images/tools/Dockerfile
        image: serverkraken/mailstack/tools
        context: .
  - path: images/postfix
    image: serverkraken/mailstack/postfix
    context: .
    platforms: linux/amd64
    release: true
  - path: charts/mailstack
    type: helm
    unittest: true
workflows:
  e2e:
    script: test/e2e/run.sh
    schedule: "0 3 * * *"
release:
  dispatch_trigger: true
gitops:
  - repo: serverkraken/homelab-mail-nue
    scope: [kubernetes/apps/mailstack/**]
  - repo: serverkraken/homelab-study
    mode: renovate
`

// ciHead ist der Anfang eines Manifests mit `ci`-Block; die Testfaelle
// haengen ihre Zeilen an, Zeile 3 ist also die erste Zeile unter `ci:`.
const ciHead = "schema: 1\nci:\n"

func TestParseValidManifest(t *testing.T) {
	m, err := Parse([]byte(validManifest))
	if err != nil {
		t.Fatal(err)
	}
	if m.Schema != 1 || len(m.Components) != 3 {
		t.Fatalf("m=%+v", m)
	}
	root := m.Components[0]
	if root.Path != "." || root.Language != "go" || len(root.Dockerfiles) != 1 || root.Dockerfiles[0].Context != "." || root.Dockerfiles[0].Line != 6 {
		t.Fatalf("root=%+v", root)
	}
	pf := m.Components[1]
	if pf.Image != "serverkraken/mailstack/postfix" || pf.Context != "." || pf.Platforms != "linux/amd64" || pf.Release == nil || !*pf.Release {
		t.Fatalf("postfix=%+v", pf)
	}
	if c := m.Components[2]; c.Type != "helm" || !c.Unittest {
		t.Fatalf("chart=%+v", c)
	}
	if m.Workflows == nil || m.Workflows.E2E == nil || m.Workflows.E2E.Script != "test/e2e/run.sh" || m.Workflows.E2E.Schedule != "0 3 * * *" {
		t.Fatalf("workflows=%+v", m.Workflows)
	}
	if m.Release == nil || !m.Release.DispatchTrigger {
		t.Fatalf("release=%+v", m.Release)
	}
	if len(m.GitOps) != 2 || m.GitOps[0].Scope[0] != "kubernetes/apps/mailstack/**" || m.GitOps[0].Mode != "renovate" || m.GitOps[1].Mode != "renovate" {
		t.Fatalf("gitops=%+v", m.GitOps)
	}
}

func TestParseManifestRejects(t *testing.T) {
	tests := map[string]struct{ src, want string }{
		"missing schema":      {"components:\n  - path: .\n", "line 1: `schema` is required"},
		"wrong schema":        {"schema: 2\n", "line 1: unsupported schema 2"},
		"unknown top key":     {"schema: 1\nfoo: 1\n", "line 2: unknown key \"foo\""},
		"unknown comp key":    {"schema: 1\ncomponents:\n  - path: .\n    platform: x\n", "line 4: unknown key \"platform\""},
		"empty components":    {"schema: 1\ncomponents: []\n", "line 2: `components` must not be empty"},
		"duplicate path":      {"schema: 1\ncomponents:\n  - path: a\n  - path: a\n", "line 4: duplicate component path \"a\""},
		"path escapes":        {"schema: 1\ncomponents:\n  - path: ../x\n", "line 3: path must stay inside the repository"},
		"absolute dockerfile": {"schema: 1\ncomponents:\n  - path: .\n    dockerfiles:\n      - path: /etc/Dockerfile\n", "line 5: path must stay inside the repository"},
		"bad image":           {"schema: 1\ncomponents:\n  - path: .\n    image: 'Bad Name'\n", "line 4: image must match"},
		"bad language":        {"schema: 1\ncomponents:\n  - path: .\n    language: cobol\n", "line 4: language must be one of"},
		"bad type":            {"schema: 1\ncomponents:\n  - path: .\n    type: kustomize\n", "line 4: type must be one of"},
		"bad release_type":    {"schema: 1\ncomponents:\n  - path: .\n    release_type: maven\n", "line 4: release_type must be one of"},
		"bad bool":            {"schema: 1\ncomponents:\n  - path: .\n    unittest: yes\n", "line 4: expected true or false"},
		"mode push":           {"schema: 1\ngitops:\n  - repo: a/b\n    mode: push\n", "line 4: gitops mode push is not yet supported"},
		"bad mode":            {"schema: 1\ngitops:\n  - repo: a/b\n    mode: manual\n", "line 4: mode must be one of"},
		"bad repo":            {"schema: 1\ngitops:\n  - repo: nope\n", "line 3: repo must be owner/name"},
		"e2e no script":       {"schema: 1\nworkflows:\n  e2e:\n    schedule: \"0 3 * * *\"\n", "line 3: `script` is required"},
		"bad schedule":        {"schema: 1\nworkflows:\n  e2e:\n    script: run.sh\n    schedule: daily\n", "line 5: schedule must be a 5-field cron expression"},
		"scalar where map":    {"schema: 1\nrelease: true\n", "line 2: expected a mapping"},
		"yaml error":          {"schema: 1\n\tx: 1\n", "line 2: tabs"},
		"bad platforms": {"schema: 1\ncomponents:\n  - path: .\n    platforms: linux-amd64\n",
			`line 4: platforms must be a list of distinct linux/amd64 or linux/arm64 entries, got "linux-amd64"`},
		"bad platforms trailing comma": {"schema: 1\ncomponents:\n  - path: .\n    platforms: linux/amd64,\n",
			`line 4: platforms must be a list of distinct linux/amd64 or linux/arm64 entries, got "linux/amd64,"`},
		"bad dockerfile platforms": {"schema: 1\ncomponents:\n  - path: .\n    dockerfiles:\n      - path: Dockerfile\n        platforms: 'linux/amd64 linux/arm64'\n",
			`line 6: platforms must be a list of distinct linux/amd64 or linux/arm64 entries, got "linux/amd64 linux/arm64"`},
		"script escapes repo": {"schema: 1\nworkflows:\n  e2e:\n    script: ../run.sh\n",
			// Die Meldung nennt jetzt das FELD: die Regel gilt fuer path,
			// context, script und values, und wer sie verletzt, soll lesen
			// koennen, welches gemeint ist.
			"line 4: script must stay inside the repository"},
		"script bad charset": {"schema: 1\nworkflows:\n  e2e:\n    script: 'run script.sh'\n",
			`line 4: script must be a repo-relative path matching ^[A-Za-z0-9._/-]+$, got "run script.sh"`},
		"schedule punctuation": {"schema: 1\nworkflows:\n  e2e:\n    script: run.sh\n    schedule: \"0 3 * * mon;tue\"\n",
			"line 5: schedule must be a 5-field cron expression"},
		"schedule too few fields": {"schema: 1\nworkflows:\n  e2e:\n    script: run.sh\n    schedule: \"0 3 * *\"\n",
			"line 5: schedule must be a 5-field cron expression"},
		"duplicate package name": {"schema: 1\ncomponents:\n  - path: images/svc\n  - path: charts/svc\n",
			`line 4: component charts/svc: package name "svc" already used by images/svc`},
		"ci empty block":              {"schema: 1\nci:\n", `line 2: key "ci" has no value`},
		"ci without atoms":            {ciHead + "  mise_task: ci-eigen\n", "line 2: ci.atoms is required when ci is set"},
		"ci unknown key":              {ciHead + "  atoms: []\n  shellcheck_version: 0.12.0\n", `line 4: unknown key "shellcheck_version"`},
		"ci unknown atom":             {ciHead + "  atoms: [lint-node]\n", `line 3: ci.atoms: unknown atom "lint-node" (allowed: lint-go, test-go, lint-python, test-python, lint-rust, test-rust, lint-helm, lint-flutter, test-flutter, lint-shell)`},
		"ci duplicate atom":           {ciHead + "  atoms: [lint-go, lint-go]\n", `line 3: ci.atoms lists "lint-go" twice`},
		"ci atoms scalar":             {ciHead + "  atoms: lint-go\n", "line 3: expected a list"},
		"ci integration duplicate":    {ciHead + "  atoms: []\n  mise_task: extra\n  integration_task: extra\n", "ci.integration_task must be a valid task"},
		"ci integration invalid":      {ciHead + "  atoms: []\n  integration_task: 'not ok'\n", "ci.integration_task must be a valid task"},
		"ci mise_task space":          {ciHead + "  atoms: []\n  mise_task: 'ci eigen'\n", "line 4: ci.mise_task must match"},
		"ci mise_task quote":          {ciHead + "  atoms: []\n  mise_task: a\"b\n", "line 4: ci.mise_task must match"},
		"ci coverage 101":             {ciHead + "  atoms: []\n  coverage_threshold: 101\n", "line 4: ci.coverage_threshold must be between 0 and 100, got 101"},
		"ci coverage negative":        {ciHead + "  atoms: []\n  coverage_threshold: -1\n", "line 4: ci.coverage_threshold must be between 0 and 100, got -1"},
		"ci coverage word":            {ciHead + "  atoms: []\n  coverage_threshold: achtzig\n", `line 4: expected an integer, got "achtzig"`},
		"ci shell_paths empty":        {ciHead + "  atoms: []\n  shell_paths: []\n", "line 4: ci.shell_paths must not be empty when set"},
		"ci shell_path dotdot":        {ciHead + "  atoms: []\n  shell_paths:\n    - \"a/../../x\"\n", "line 5: ci.shell_paths entry must stay inside the repository"},
		"ci shell_path absolute":      {ciHead + "  atoms: []\n  shell_paths:\n    - \"/etc/*.sh\"\n", "line 5: ci.shell_paths entry must stay inside the repository"},
		"ci shell_path colon":         {ciHead + "  atoms: []\n  shell_paths:\n    - \":(glob)*.sh\"\n", "line 5: ci.shell_paths entry must match"},
		"ci shell_path unquoted star": {ciHead + "  atoms: []\n  shell_paths:\n    - *.sh\n", "line 5: anchors, aliases and tags are not supported"},
		"ci atom empty string":        {ciHead + "  atoms: [\"\"]\n", "line 3: expected a non-empty string"},
		"ci mise_task list":           {ciHead + "  atoms: []\n  mise_task: [a]\n", "line 4: expected a non-empty string"},
		"ci shell_paths scalar":       {ciHead + "  atoms: []\n  shell_paths: \"*.sh\"\n", "line 4: expected a list"},
		"ci tools_from_mise word":     {ciHead + "  atoms: []\n  tools_from_mise: ja\n", "line 4: expected true or false"},
		"ci cargo_locked number":      {ciHead + "  atoms: []\n  cargo_locked: 1\n", "line 4: expected true or false"},
		"ci cargo_workspace list":     {ciHead + "  atoms: []\n  cargo_workspace: []\n", "line 4: expected true or false"},
		"ci cargo_args unknown":       {ciHead + "  atoms: []\n  cargo_args: --workspace\n", `line 4: unknown key "cargo_args"`},
		"ci cargo_all_targets list":   {ciHead + "  atoms: []\n  cargo_all_targets: []\n", "line 4: expected true or false"},
	}
	for name, tt := range tests {
		t.Run(name, func(t *testing.T) {
			_, err := Parse([]byte(tt.src))
			if err == nil || !strings.Contains(err.Error(), tt.want) || !strings.HasPrefix(err.Error(), FileName+": ") {
				t.Fatalf("err=%v want contains %q", err, tt.want)
			}
		})
	}
}

func TestPlatformAliasesAndInvalidLists(t *testing.T) {
	parse := func(p string) (string, error) {
		m, err := Parse([]byte(fmt.Sprintf("schema: 1\ncomponents:\n  - path: .\n    platforms: '%s'\n", p)))
		if err != nil {
			return "", err
		}
		return m.Components[0].Platforms, nil
	}
	if got, err := parse("linux/amd64, linux/arm64/v8"); err != nil || got != "linux/amd64,linux/arm64" {
		t.Fatalf("normalization: %q, %v", got, err)
	}
	for _, p := range []string{"windows/amd64", "linux/arm64/v9", "linux/arm/v7", "linux/amd64,linux/amd", "linux/arm64,linux/arm64/v8"} {
		if _, err := parse(p); err == nil || !strings.Contains(err.Error(), p) {
			t.Fatalf("platforms %q: %v", p, err)
		}
	}
}

func TestParseManifestPlatformsAccepted(t *testing.T) {
	for _, p := range []string{"linux/amd64", "linux/amd64,linux/arm64", "linux/arm64", "linux/arm64,linux/amd64"} {
		src := fmt.Sprintf("schema: 1\ncomponents:\n  - path: .\n    platforms: %s\n", p)
		m, err := Parse([]byte(src))
		if err != nil {
			t.Fatalf("platforms=%s: %v", p, err)
		}
		if m.Components[0].Platforms != p {
			t.Fatalf("platforms=%s got %q", p, m.Components[0].Platforms)
		}
	}
}

// The root component's release-please package name is not derived from its
// basename (include-component-in-tag: false), so `.` never participates in the
// non-root basename uniqueness rule.
func TestParseManifestRootBasenameIsNotAPackageName(t *testing.T) {
	src := "schema: 1\ncomponents:\n  - path: .\n  - path: images/api\n  - path: charts/web\n"
	if _, err := Parse([]byte(src)); err != nil {
		t.Fatal(err)
	}
}

func TestParseManifestScriptAccepted(t *testing.T) {
	src := "schema: 1\nworkflows:\n  e2e:\n    script: ./test/e2e/run.sh\n"
	m, err := Parse([]byte(src))
	if err != nil {
		t.Fatal(err)
	}
	if m.Workflows.E2E.Script != "test/e2e/run.sh" {
		t.Fatalf("script=%q want cleaned test/e2e/run.sh", m.Workflows.E2E.Script)
	}
}

func TestLoad(t *testing.T) {
	tmp := t.TempDir()
	if _, _, found, err := Load(tmp); err != nil || found {
		t.Fatalf("found=%v err=%v", found, err)
	}
	if err := os.MkdirAll(filepath.Join(tmp, ".github"), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(tmp, FileName), []byte(validManifest), 0o644); err != nil {
		t.Fatal(err)
	}
	m, sum, found, err := Load(tmp)
	if err != nil || !found || m == nil || len(sum) != 64 {
		t.Fatalf("m=%v sum=%q found=%v err=%v", m, sum, found, err)
	}
	if err := os.WriteFile(filepath.Join(tmp, FileName), []byte("schema: 3\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	if _, _, _, err := Load(tmp); err == nil {
		t.Fatal("expected validation error")
	}
}

func TestParseManifestOptional(t *testing.T) {
	// Test manifest with only schema and no components
	src := `schema: 1
`
	m, err := Parse([]byte(src))
	if err != nil {
		t.Fatal(err)
	}
	if m.Schema != 1 || m.Components != nil || m.Workflows != nil || m.Release != nil || m.GitOps != nil {
		t.Fatalf("m=%+v", m)
	}
}

func TestParseManifestComponentRelease(t *testing.T) {
	src := `schema: 1
components:
  - path: .
    release: false
`
	m, err := Parse([]byte(src))
	if err != nil {
		t.Fatal(err)
	}
	if m.Components[0].Release == nil || *m.Components[0].Release != false {
		t.Fatalf("release=%v", m.Components[0].Release)
	}
}

func TestParseManifestDockerfileRelease(t *testing.T) {
	src := `schema: 1
components:
  - path: .
    dockerfiles:
      - path: Dockerfile
        release: true
`
	m, err := Parse([]byte(src))
	if err != nil {
		t.Fatal(err)
	}
	if m.Components[0].Dockerfiles[0].Release == nil || !*m.Components[0].Dockerfiles[0].Release {
		t.Fatalf("release=%v", m.Components[0].Dockerfiles[0].Release)
	}
}

func TestParseManifestE2E(t *testing.T) {
	src := `schema: 1
workflows:
  e2e:
    script: run.sh
`
	m, err := Parse([]byte(src))
	if err != nil {
		t.Fatal(err)
	}
	if m.Workflows == nil || m.Workflows.E2E == nil || m.Workflows.E2E.Script != "run.sh" || m.Workflows.E2E.Schedule != "" {
		t.Fatalf("e2e=%+v", m.Workflows.E2E)
	}
}

func TestParseManifestRelease(t *testing.T) {
	src := `schema: 1
release:
  dispatch_trigger: true
`
	m, err := Parse([]byte(src))
	if err != nil {
		t.Fatal(err)
	}
	if m.Release == nil || !m.Release.DispatchTrigger {
		t.Fatalf("release=%+v", m.Release)
	}
}

func TestParseManifestReleaseFalse(t *testing.T) {
	src := `schema: 1
release:
  dispatch_trigger: false
`
	m, err := Parse([]byte(src))
	if err != nil {
		t.Fatal(err)
	}
	if m.Release == nil || m.Release.DispatchTrigger {
		t.Fatalf("release=%+v", m.Release)
	}
}

func TestParseManifestGitOpsNoScope(t *testing.T) {
	src := `schema: 1
gitops:
  - repo: org/repo
`
	m, err := Parse([]byte(src))
	if err != nil {
		t.Fatal(err)
	}
	if len(m.GitOps) != 1 || m.GitOps[0].Repo != "org/repo" || m.GitOps[0].Scope != nil || m.GitOps[0].Mode != "renovate" {
		t.Fatalf("gitops=%+v", m.GitOps[0])
	}
}

func TestParseManifestGitOpsExplicitRenovate(t *testing.T) {
	src := `schema: 1
gitops:
  - repo: org/repo
    mode: renovate
`
	m, err := Parse([]byte(src))
	if err != nil {
		t.Fatal(err)
	}
	if len(m.GitOps) != 1 || m.GitOps[0].Mode != "renovate" {
		t.Fatalf("gitops=%+v", m.GitOps[0])
	}
}

func TestParseManifestComponentFull(t *testing.T) {
	src := `schema: 1
components:
  - path: .
    language: python
    type: helm
    image: myapp
    context: build
    platforms: linux/arm64
    release: true
    unittest: true
    dockerfiles:
      - path: Dockerfile.prod
        image: prod-image
        context: .
        platforms: linux/amd64
        release: false
`
	m, err := Parse([]byte(src))
	if err != nil {
		t.Fatal(err)
	}
	c := m.Components[0]
	if c.Path != "." || c.Language != "python" || c.Type != "helm" || c.Image != "myapp" || c.Context != "build" || c.Platforms != "linux/arm64" {
		t.Fatalf("component=%+v", c)
	}
	if c.Release == nil || !*c.Release || !c.Unittest {
		t.Fatalf("flags=%v %v", c.Release, c.Unittest)
	}
	if len(c.Dockerfiles) != 1 {
		t.Fatalf("dockerfiles=%v", c.Dockerfiles)
	}
	d := c.Dockerfiles[0]
	if d.Path != "Dockerfile.prod" || d.Image != "prod-image" || d.Context != "." || d.Platforms != "linux/amd64" {
		t.Fatalf("dockerfile=%+v", d)
	}
	if d.Release == nil || *d.Release {
		t.Fatalf("release=%v", d.Release)
	}
}

func TestParseManifestCleansRelPaths(t *testing.T) {
	src := `schema: 1
components:
  - path: ./foo/../bar
    context: .
`
	m, err := Parse([]byte(src))
	if err != nil {
		t.Fatal(err)
	}
	if m.Components[0].Path != "bar" {
		t.Fatalf("path=%q want bar", m.Components[0].Path)
	}
}

func TestParseManifestLanguageTypes(t *testing.T) {
	langs := []string{"go", "python", "rust", "helm", "flutter", "node", "generic"}
	for _, lang := range langs {
		src := fmt.Sprintf("schema: 1\ncomponents:\n  - path: .\n    language: %s\n", lang)
		m, err := Parse([]byte(src))
		if err != nil {
			t.Fatalf("lang=%s: %v", lang, err)
		}
		if m.Components[0].Language != lang {
			t.Fatalf("lang=%s got %s", lang, m.Components[0].Language)
		}
	}
}

func TestParseManifestReleaseType(t *testing.T) {
	for _, rt := range []string{"simple", "go", "python", "rust", "helm", "node", "dart"} {
		src := fmt.Sprintf("schema: 1\ncomponents:\n  - path: .\n    language: rust\n    release_type: %s\n", rt)
		m, err := Parse([]byte(src))
		if err != nil {
			t.Fatalf("release_type=%s: %v", rt, err)
		}
		if m.Components[0].ReleaseType != rt {
			t.Fatalf("release_type=%s got %q", rt, m.Components[0].ReleaseType)
		}
	}
	m, err := Parse([]byte("schema: 1\ncomponents:\n  - path: .\n    language: rust\n"))
	if err != nil {
		t.Fatal(err)
	}
	if m.Components[0].ReleaseType != "" {
		t.Fatalf("without field got %q", m.Components[0].ReleaseType)
	}
}

func TestParseManifestMultipleGitOps(t *testing.T) {
	src := `schema: 1
gitops:
  - repo: org1/repo1
    scope: [path1/**, path2/**]
  - repo: org2/repo2
    mode: renovate
  - repo: org3/repo3
    scope: [single/path]
    mode: renovate
`
	m, err := Parse([]byte(src))
	if err != nil {
		t.Fatal(err)
	}
	if len(m.GitOps) != 3 {
		t.Fatalf("count=%d", len(m.GitOps))
	}
	if len(m.GitOps[0].Scope) != 2 || m.GitOps[0].Scope[0] != "path1/**" {
		t.Fatalf("scope=%v", m.GitOps[0].Scope)
	}
	if len(m.GitOps[2].Scope) != 1 {
		t.Fatalf("scope=%v", m.GitOps[2].Scope)
	}
}

func TestParseManifestMultipleDockerfiles(t *testing.T) {
	src := `schema: 1
components:
  - path: .
    dockerfiles:
      - path: Dockerfile.dev
        image: dev-image
      - path: Dockerfile.prod
        image: prod-image
        context: build
        platforms: linux/amd64,linux/arm64
`
	m, err := Parse([]byte(src))
	if err != nil {
		t.Fatal(err)
	}
	if len(m.Components[0].Dockerfiles) != 2 {
		t.Fatalf("count=%d", len(m.Components[0].Dockerfiles))
	}
	if m.Components[0].Dockerfiles[1].Image != "prod-image" {
		t.Fatalf("image=%s", m.Components[0].Dockerfiles[1].Image)
	}
}

func TestParseManifestEdgeCases(t *testing.T) {
	// Test component without image (all optional fields)
	src := `schema: 1
components:
  - path: libs/shared
`
	m, err := Parse([]byte(src))
	if err != nil {
		t.Fatal(err)
	}
	c := m.Components[0]
	if c.Path != "libs/shared" || c.Language != "" || c.Image != "" || c.Context != "" || c.Type != "" || c.Platforms != "" {
		t.Fatalf("component=%+v", c)
	}
	if c.Release != nil || c.Unittest {
		t.Fatalf("flags=%v %v", c.Release, c.Unittest)
	}
	if len(c.Dockerfiles) != 0 {
		t.Fatalf("dockerfiles=%v", c.Dockerfiles)
	}
}

func TestParseManifestComponentPathOnlyNoDockerfiles(t *testing.T) {
	src := `schema: 1
components:
  - path: api
  - path: web
    language: node
`
	m, err := Parse([]byte(src))
	if err != nil {
		t.Fatal(err)
	}
	if len(m.Components) != 2 {
		t.Fatalf("count=%d", len(m.Components))
	}
	if m.Components[0].Path != "api" || m.Components[0].Language != "" {
		t.Fatalf("c0=%+v", m.Components[0])
	}
	if m.Components[1].Path != "web" || m.Components[1].Language != "node" {
		t.Fatalf("c1=%+v", m.Components[1])
	}
}

func TestParseManifestInvalidError(t *testing.T) {
	tests := []struct {
		name string
		src  string
	}{
		{"dockerfile not list", "schema: 1\ncomponents:\n  - path: .\n    dockerfiles: single\n"},
		{"scope not list", "schema: 1\ngitops:\n  - repo: a/b\n    scope: single\n"},
		{"workflows not map", "schema: 1\nworkflows: notmap\n"},
		{"gitops not list", "schema: 1\ngitops: single\n"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			_, err := Parse([]byte(tt.src))
			if err == nil {
				t.Fatal("expected error")
			}
			if !strings.HasPrefix(err.Error(), FileName+": ") {
				t.Fatalf("prefix error=%v", err)
			}
		})
	}
}

func TestParseManifestDockerfileMissingPath(t *testing.T) {
	src := `schema: 1
components:
  - path: .
    dockerfiles:
      - image: myimage
`
	_, err := Parse([]byte(src))
	if err == nil || !strings.Contains(err.Error(), "`path` is required") {
		t.Fatalf("err=%v", err)
	}
}

func TestParseManifestComponentMissingPath(t *testing.T) {
	src := `schema: 1
components:
  - language: go
`
	_, err := Parse([]byte(src))
	if err == nil || !strings.Contains(err.Error(), "`path` is required") {
		t.Fatalf("err=%v", err)
	}
}

func TestParseManifestGitOpsMissingRepo(t *testing.T) {
	src := `schema: 1
gitops:
  - scope: [path]
`
	_, err := Parse([]byte(src))
	if err == nil || !strings.Contains(err.Error(), "`repo` is required") {
		t.Fatalf("err=%v", err)
	}
}

func TestParseManifestComponentPathNestedDir(t *testing.T) {
	src := `schema: 1
components:
  - path: internal/lib/core
    language: rust
`
	m, err := Parse([]byte(src))
	if err != nil {
		t.Fatal(err)
	}
	if m.Components[0].Path != "internal/lib/core" {
		t.Fatalf("path=%q", m.Components[0].Path)
	}
}

func TestParseManifestSchemaNotInt(t *testing.T) {
	src := `schema: notanint
`
	_, err := Parse([]byte(src))
	if err == nil || !strings.Contains(err.Error(), "expected an integer") {
		t.Fatalf("err=%v", err)
	}
}

func TestParseManifestComponentString(t *testing.T) {
	src := `schema: 1
components: notalist
`
	_, err := Parse([]byte(src))
	if err == nil || !strings.Contains(err.Error(), "expected a list") {
		t.Fatalf("err=%v", err)
	}
}

func TestParseManifestReleaseBadges(t *testing.T) {
	m, err := Parse([]byte("schema: 1\nrelease:\n  badges: true\n"))
	if err != nil {
		t.Fatal(err)
	}
	if m.Release == nil || !m.Release.Badges || m.Release.DispatchTrigger {
		t.Fatalf("release=%+v", m.Release)
	}
	if _, err := Parse([]byte("schema: 1\nrelease:\n  badges: yes\n")); err == nil || !strings.Contains(err.Error(), "line 3: expected true or false") {
		t.Fatalf("err=%v", err)
	}
}

// Scan options exist because an image that vendors third-party manifests
// cannot pass the atom's default scanner set: wartung's ansible image ships
// the kubernetes ansible collection, whose example manifests produce 41
// unfixable HIGH misconfig findings.
func TestParseManifestScanOptions(t *testing.T) {
	src := `schema: 1
components:
  - path: ansible
    image: acme/ansible
    context: .
    scanners: vuln,secret
    upload_sarif: false
  - path: worker
    dockerfiles:
      - path: Dockerfile
        image: acme/worker
        scanners: vuln,secret,misconfig,license
        upload_sarif: true
`
	m, err := Parse([]byte(src))
	if err != nil {
		t.Fatal(err)
	}
	c := m.Components[0]
	if c.Scanners != "vuln,secret" {
		t.Fatalf("component scanners=%q", c.Scanners)
	}
	if c.UploadSARIF == nil || *c.UploadSARIF {
		t.Fatalf("component upload_sarif=%v", c.UploadSARIF)
	}
	d := m.Components[1].Dockerfiles[0]
	if d.Scanners != "vuln,secret,misconfig,license" {
		t.Fatalf("dockerfile scanners=%q", d.Scanners)
	}
	if d.UploadSARIF == nil || !*d.UploadSARIF {
		t.Fatalf("dockerfile upload_sarif=%v", d.UploadSARIF)
	}
}

// Unset must stay distinguishable from false: the templates emit the input
// only when the key is present, so an omitted upload_sarif keeps every
// existing adopter's render byte-identical.
func TestParseManifestScanOptionsUnset(t *testing.T) {
	m, err := Parse([]byte("schema: 1\ncomponents:\n  - path: .\n    image: acme/app\n"))
	if err != nil {
		t.Fatal(err)
	}
	if c := m.Components[0]; c.Scanners != "" || c.UploadSARIF != nil {
		t.Fatalf("expected unset, got scanners=%q upload_sarif=%v", c.Scanners, c.UploadSARIF)
	}
}

func TestParseManifestScannersRejected(t *testing.T) {
	cases := map[string]string{
		"unknown scanner": "schema: 1\ncomponents:\n  - path: .\n    scanners: vuln,rootkit\n",
		"duplicate":       "schema: 1\ncomponents:\n  - path: .\n    scanners: vuln,vuln\n",
		"trailing comma":  "schema: 1\ncomponents:\n  - path: .\n    scanners: vuln,\n",
		"spaced":          "schema: 1\ncomponents:\n  - path: .\n    scanners: 'vuln, secret'\n",
	}
	for name, src := range cases {
		t.Run(name, func(t *testing.T) {
			if _, err := Parse([]byte(src)); err == nil {
				t.Fatal("expected an error")
			}
		})
	}
}

// A strict yamllint (`document-start`) forces `---` on every YAML file in the
// tree, manifests included — wartung runs exactly that config. One document
// per manifest, so the marker is skipped rather than interpreted.
func TestParseManifestDocumentStart(t *testing.T) {
	m, err := Parse([]byte("---\nschema: 1\ncomponents:\n- path: .\n  image: acme/app\n"))
	if err != nil {
		t.Fatal(err)
	}
	if len(m.Components) != 1 || m.Components[0].Image != "acme/app" {
		t.Fatalf("components=%+v", m.Components)
	}
}

// Zero-indented block sequences are what yamllint's default indentation rules
// produce; the manifest reader must accept them next to the indented style.
func TestParseManifestZeroIndentedSequence(t *testing.T) {
	src := "---\nschema: 1\ncomponents:\n- path: images/api\n  image: acme/api\ngitops:\n- repo: acme/prod\n  scope:\n  - kubernetes/apps/**\n"
	m, err := Parse([]byte(src))
	if err != nil {
		t.Fatal(err)
	}
	if len(m.GitOps) != 1 || len(m.GitOps[0].Scope) != 1 || m.GitOps[0].Scope[0] != "kubernetes/apps/**" {
		t.Fatalf("gitops=%+v", m.GitOps)
	}
}

// A document separator in the middle is a second document, which this subset
// does not support — it must fail loudly instead of silently dropping data.
func TestParseManifestSecondDocumentRejected(t *testing.T) {
	if _, err := Parse([]byte("schema: 1\ncomponents:\n- path: .\n---\nschema: 1\n")); err == nil {
		t.Fatal("expected an error for a second document")
	}
}

// chart_pins drives the job that moves a chart's own image pins after the
// images were built. Renovate cannot do it: its helm-values manager only
// recognises an `image:` key, so an images.<name>.{repository,tag} layout is
// invisible to it — mailstack ended up bumping its pins by hand.
func TestParseManifestChartPins(t *testing.T) {
	m, err := Parse([]byte("schema: 1\nrelease:\n  chart_pins:\n    values: charts/app/values.yaml\n"))
	if err != nil {
		t.Fatal(err)
	}
	cp := m.Release.ChartPins
	if cp == nil || cp.Values != "charts/app/values.yaml" {
		t.Fatalf("chart_pins=%+v", cp)
	}
	if cp.Key != "images.{name}.tag" {
		t.Fatalf("default key=%q", cp.Key)
	}
}

// Gegenprobe zur Zeichenklasse aus J-22: waere sie zu eng, wuerde sie
// legitime Schluessel abweisen, und der Fix waere schlimmer als der Fund.
// Deshalb explizit die Formen, die Helm-values-Dateien tatsaechlich tragen.
func TestParseManifestChartPinsKeyAcceptsLegitimateForms(t *testing.T) {
	for _, key := range []string{
		"images.{name}.tag",
		"image_pins.{name}.tag",
		"my-chart.images.{name}.tag",
		"{name}.tag",
		"a1.{name}.v2_tag",
	} {
		t.Run(key, func(t *testing.T) {
			src := "schema: 1\nrelease:\n  chart_pins:\n    values: v.yaml\n    key: '" + key + "'\n"
			m, err := Parse([]byte(src))
			if err != nil {
				t.Fatalf("legitimer Schluessel abgewiesen: %v", err)
			}
			if m.Release.ChartPins.Key != key {
				t.Fatalf("key = %q, want %q", m.Release.ChartPins.Key, key)
			}
		})
	}
}

func TestParseManifestChartPinsRejected(t *testing.T) {
	cases := map[string]string{
		"missing values":   "schema: 1\nrelease:\n  chart_pins:\n    key: images.{name}.tag\n",
		"key without name": "schema: 1\nrelease:\n  chart_pins:\n    values: v.yaml\n    key: images.tag\n",
		"escaping path":    "schema: 1\nrelease:\n  chart_pins:\n    values: ../outside.yaml\n",
		"unknown key":      "schema: 1\nrelease:\n  chart_pins:\n    values: v.yaml\n    nope: 1\n",

		// Audit J-22. `values` lief immer durch cleanRelPath; `key` durch
		// nichts ausser der {name}-Pruefung. Beide Formen wurden gemessen
		// angenommen und bis ins gerenderte release.yml durchgereicht.
		//
		// Der Ausdruck ist der ernste Fall: GitHub wertet ihn beim Adopter zur
		// Laufzeit aus, und der Token landet im key_template, das
		// chart-image-bump.py in die values-Datei schreibt.
		"key with quote":      "schema: 1\nrelease:\n  chart_pins:\n    values: v.yaml\n    key: 'images.{name}.tag\"'\n",
		"key with expression": "schema: 1\nrelease:\n  chart_pins:\n    values: v.yaml\n    key: 'images.{name}.tag${{ secrets.GITHUB_TOKEN }}'\n",
		"key with newline":    "schema: 1\nrelease:\n  chart_pins:\n    values: v.yaml\n    key: \"images.{name}.tag\\n      evil: yes\"\n",
	}
	for name, src := range cases {
		t.Run(name, func(t *testing.T) {
			if _, err := Parse([]byte(src)); err == nil {
				t.Fatal("expected an error")
			}
		})
	}
}

// workflows.keep protects a hand-maintained workflow from the legacy scan.
// Without it the scan proposes deleting whatever it did not render, and its
// signatures misfire: wartung's quality.yml was flagged as "replaced by
// test-go.yml" because it contains `go test -race`, though it also runs
// ansible-lint, shellcheck and an Ansible test suite with no catalog atom.
func TestParseManifestWorkflowsKeep(t *testing.T) {
	m, err := Parse([]byte("schema: 1\nworkflows:\n  keep:\n    - quality.yml\n    - nightly.yaml\n"))
	if err != nil {
		t.Fatal(err)
	}
	if len(m.Workflows.Keep) != 2 || m.Workflows.Keep[0] != "quality.yml" {
		t.Fatalf("keep=%v", m.Workflows.Keep)
	}
}

func TestParseManifestWorkflowsKeepRejected(t *testing.T) {
	for name, src := range map[string]string{
		"path":         "schema: 1\nworkflows:\n  keep:\n    - .github/workflows/quality.yml\n",
		"no extension": "schema: 1\nworkflows:\n  keep:\n    - quality\n",
	} {
		t.Run(name, func(t *testing.T) {
			if _, err := Parse([]byte(src)); err == nil {
				t.Fatal("expected an error")
			}
		})
	}
}

// app_version couples a chart's appVersion to its own chart version.
// release-please's helm strategy rewrites only `version:`; mailstack's chart
// reached 1.10.0 while appVersion sat at v1.6.5, and that stale value is what
// app.kubernetes.io/version and the install notes display.
func TestParseManifestAppVersion(t *testing.T) {
	m, err := Parse([]byte("schema: 1\ncomponents:\n  - path: charts/app\n    type: helm\n    app_version: true\n"))
	if err != nil {
		t.Fatal(err)
	}
	if !m.Components[0].AppVersion {
		t.Fatal("app_version not parsed")
	}
	// Opt-in: unset must stay false so no other chart adopter suddenly gets an
	// extra-files entry for a Chart.yaml that carries no marker.
	m2, err := Parse([]byte("schema: 1\ncomponents:\n  - path: charts/app\n    type: helm\n"))
	if err != nil {
		t.Fatal(err)
	}
	if m2.Components[0].AppVersion {
		t.Fatal("app_version must default to false")
	}
}

// severity and fail_on_findings configure the GATE rather than the scan. They
// exist because an image can be worth scanning while its findings must not
// block a release — mailstack's crowdsec-sync ships upstream CrowdSec binaries
// carrying 62 CVEs its own Dockerfile cannot fix.
func TestParseManifestGateOptions(t *testing.T) {
	src := `schema: 1
components:
  - path: ansible
    image: acme/ansible
    context: .
    severity: CRITICAL
    fail_on_findings: false
  - path: worker
    dockerfiles:
      - path: Dockerfile
        image: acme/worker
        severity: HIGH,CRITICAL
        fail_on_findings: true
`
	m, err := Parse([]byte(src))
	if err != nil {
		t.Fatal(err)
	}
	c := m.Components[0]
	if c.Severity != "CRITICAL" {
		t.Fatalf("component severity=%q", c.Severity)
	}
	if c.FailOnFindings == nil || *c.FailOnFindings {
		t.Fatalf("component fail_on_findings=%v", c.FailOnFindings)
	}
	d := m.Components[1].Dockerfiles[0]
	if d.Severity != "HIGH,CRITICAL" {
		t.Fatalf("dockerfile severity=%q", d.Severity)
	}
	if d.FailOnFindings == nil || !*d.FailOnFindings {
		t.Fatalf("dockerfile fail_on_findings=%v", d.FailOnFindings)
	}
}

// Unset stays distinguishable from false, same rule as upload_sarif: the
// templates emit the input only when the key is present, so an adopter that
// takes the atom's defaults keeps rendering byte-identically.
func TestParseManifestGateOptionsUnset(t *testing.T) {
	m, err := Parse([]byte("schema: 1\ncomponents:\n  - path: .\n    image: acme/app\n"))
	if err != nil {
		t.Fatal(err)
	}
	c := m.Components[0]
	if c.Severity != "" {
		t.Fatalf("severity=%q, want empty", c.Severity)
	}
	if c.FailOnFindings != nil {
		t.Fatalf("fail_on_findings=%v, want nil", c.FailOnFindings)
	}
}

// A typo must not scan at a threshold nobody asked for. Trivy takes uppercase
// only, so lowercase is rejected rather than silently corrected.
func TestParseManifestSeverityRejectsUnknownValues(t *testing.T) {
	for _, tc := range []struct{ name, value, want string }{
		{"unknown level", "SEVERE", "severity must be"},
		{"lowercase", "critical", "severity must be"},
		{"duplicate", "HIGH,HIGH", "twice"},
		{"stray spaces", "HIGH, CRITICAL", "severity must be"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			src := "schema: 1\ncomponents:\n  - path: .\n    image: acme/app\n    severity: " + tc.value + "\n"
			_, err := Parse([]byte(src))
			if err == nil {
				t.Fatalf("severity %q was accepted", tc.value)
			}
			if !strings.Contains(err.Error(), tc.want) {
				t.Fatalf("error %q does not mention %q", err, tc.want)
			}
		})
	}
}

// Audit A-1: `context` lief durch cleanRelPath, das absolute Pfade und `..`
// abweist — und sonst nichts. Die Zeichenklasse galt nur fuer `script`.
//
// Gemessen, alles angenommen:
//
//	context: "git@github.com:angreifer/repo.git"   unveraendert durchgereicht
//	context: "svc#main"                            unveraendert durchgereicht
//
// Der erste Fall ist der ernste: `git@host:pfad` ist eine gueltige ENTFERNTE
// Build-Quelle fuer buildx. Der Wert landet im `context:` des docker-build-
// Atoms, das damit aus einem fremden Repository baute und das Ergebnis in die
// Registry des Adopters schoebe.
//
// Der ROHE Wert wird geprueft, nicht der bereinigte: filepath.Clean macht aus
// `https://evil/x` ein `https:/evil/x` und damit aus einer erkennbaren URL
// etwas, das wie ein Pfad aussieht.
func TestManifestRejectsNonPathContexts(t *testing.T) {
	for _, c := range []struct{ name, value string }{
		{"ssh-Git-Quelle", "git@github.com:angreifer/repo.git"},
		{"Ref-Trenner", "svc#main"},
		{"https-URL", "https://github.com/x/y.git#main"},
		{"Doppelpunkt", "svc:tag"},
		{"Leerzeichen", "svc extra"},
	} {
		t.Run(c.name, func(t *testing.T) {
			src := "schema: 1\ncomponents:\n  - path: .\n    dockerfiles:\n      - path: svc/Dockerfile\n        context: \"" + c.value + "\"\n"
			if _, err := Parse([]byte(src)); err == nil {
				t.Fatalf("erwartet: %q wird abgewiesen", c.value)
			} else if !strings.Contains(err.Error(), "context must be a repo-relative path") {
				t.Fatalf("nicht die Pfadregel, sondern: %v", err)
			}
		})
	}
}

func TestManifestAcceptsOrdinaryContexts(t *testing.T) {
	// Der gueltige Fall darf nicht mitverboten werden.
	for _, v := range []string{".", "svc", "services/api", "apps/web-ui", "a.b/c_d-e"} {
		src := "schema: 1\ncomponents:\n  - path: .\n    dockerfiles:\n      - path: svc/Dockerfile\n        context: \"" + v + "\"\n"
		if _, err := Parse([]byte(src)); err != nil {
			t.Fatalf("context %q muss durchgehen: %v", v, err)
		}
	}
}

// Audit A-6. cronRe prueft nur Zeichensatz und Feldzahl; `61 25 32 13 8`
// erfuellt beides und lief bis ins gerenderte e2e.yml des Adopters durch. Dort
// faengt es actionlint ("end of range (61) above maximum (59)") — aber eben
// erst dort, ein Repo weiter, mit einer Meldung ueber die Workflow-Datei statt
// ueber die Manifest-Zeile.
//
// Die Liste der GUELTIGEN Ausdruecke ist der wichtigere Teil: ein zu strenger
// Validator waere schlimmer als der Fund, weil er Adopter blockiert, deren
// Zeitplan in Ordnung ist. Deshalb ausdruecklich Namen (MON-FRI, JAN,JUL),
// Listen, Spannen, Schritte und die Sonderrolle von 0 UND 7 als Sonntag.
func TestValidateCron(t *testing.T) {
	good := []string{
		"0 3 * * 0",          // die Vorgabe der e2e-Fixture
		"*/15 * * * *",       // Schritt
		"0 0 1 * *",          // Monatserster
		"30 2 * * MON-FRI",   // Namensspanne
		"0 6 * JAN,JUL *",    // Namensliste
		"0 0 * * 7",          // 7 = Sonntag
		"0 0 * * 0",          // 0 = Sonntag
		"5,20,35,50 * * * *", // Zahlenliste
		"0 9-17 * * 1-5",     // Zahlenspanne
		"0 */6 1-15 * *",     // Spanne plus Schritt
		"0 1-1 * JAN MON/1",
	}
	for _, expr := range good {
		if err := validateCron(expr); err != nil {
			t.Errorf("gueltiger Ausdruck abgewiesen %q: %v", expr, err)
		}
	}

	bad := map[string]string{
		"61 25 32 13 8":   "minute",       // der Fund selbst
		"60 * * * *":      "minute",       // Grenze +1
		"* 24 * * *":      "hour",         // Stunden sind 0-23, nicht 1-24
		"* * 0 * *":       "day-of-month", // Tage beginnen bei 1
		"* * 32 * *":      "day-of-month",
		"* * * 13 *":      "month",
		"* * * * 8":       "day-of-week", // 7 ist Sonntag, 8 gibt es nicht
		"* * * FOO *":     "month",
		"*/0 * * * *":     "step",
		"30-10 * * * *":   "starts above its end",
		"0 3 * * MON-XYZ": "day-of-week",
		"0 3 * * MON-":    "field 5 (day-of-week)",
		"0 3 * * 2-/1":    "field 5 (day-of-week)",
		"/2 3 * * *":      "empty value",
		"-2 3 * * *":      "empty value",
		"bad 3 * * *":     "is not a number",
	}
	for expr, want := range bad {
		err := validateCron(expr)
		if err == nil {
			t.Errorf("ungueltiger Ausdruck akzeptiert: %q", expr)
			continue
		}
		if !strings.Contains(err.Error(), want) {
			t.Errorf("%q -> %v, erwartet einen Hinweis auf %q", expr, err, want)
		}
	}
}

// Die Meldung muss die Manifest-ZEILE nennen, nicht nur den Grund — sonst
// sucht der Adopter in der falschen Datei.
func TestManifestScheduleOutOfRangeNamesTheLine(t *testing.T) {
	src := "schema: 1\ncomponents:\n  - path: .\nworkflows:\n  e2e:\n    script: test/e2e/run.sh\n    schedule: \"61 25 32 13 8\"\n"
	_, err := Parse([]byte(src))
	if err == nil {
		t.Fatal("erwartet einen Fehler")
	}
	if !strings.Contains(err.Error(), "line 7") {
		t.Errorf("Meldung nennt die Zeile nicht: %v", err)
	}
	if !strings.Contains(err.Error(), "minute") {
		t.Errorf("Meldung nennt das Feld nicht: %v", err)
	}
}

// release.prerelease_branch ersetzt den fest in prerelease-on-push.yml.tmpl
// gebackenen Branch `develop` (Audit J-25). GitHub wertet in `on:` keine
// Ausdruecke aus, der Wert muss also beim Rendern feststehen — fuer jeden
// Adopter, der seinen Dev-Branch anders nennt, war der Workflow bis hierher
// tot, ohne dass irgendetwas es gemeldet haette.
func TestParseManifestPrereleaseBranch(t *testing.T) {
	m, err := Parse([]byte("schema: 1\nrelease:\n  prerelease_branch: next\n"))
	if err != nil {
		t.Fatal(err)
	}
	if m.Release == nil || m.Release.PrereleaseBranch != "next" {
		t.Fatalf("prerelease_branch=%+v", m.Release)
	}
}

// Leer bleibt leer: die Vorgabe `develop` setzt das Template. So bleibt im
// Profil sichtbar, was der Adopter WIRKLICH geschrieben hat.
func TestParseManifestPrereleaseBranchStaysEmptyWhenAbsent(t *testing.T) {
	m, err := Parse([]byte("schema: 1\nrelease:\n  dispatch_trigger: true\n"))
	if err != nil {
		t.Fatal(err)
	}
	if m.Release.PrereleaseBranch != "" {
		t.Fatalf("erwartet leer, bekam %q", m.Release.PrereleaseBranch)
	}
}

// Gegenprobe zur Zeichenklasse: waere sie zu eng, wuerde sie uebliche
// Branchnamen abweisen, und der Fix waere schlimmer als der Fund.
func TestParseManifestPrereleaseBranchAcceptsLegitimateNames(t *testing.T) {
	for _, br := range []string{
		"develop",
		"dev",
		"next",
		"release/next",
		"feature.x",
		"v2-dev",
		"team/sub/branch",
	} {
		t.Run(br, func(t *testing.T) {
			m, err := Parse([]byte("schema: 1\nrelease:\n  prerelease_branch: '" + br + "'\n"))
			if err != nil {
				t.Fatalf("legitimer Branchname abgewiesen: %v", err)
			}
			if m.Release.PrereleaseBranch != br {
				t.Fatalf("got %q, want %q", m.Release.PrereleaseBranch, br)
			}
		})
	}
}

// Der Wert landet in einer YAML-FLOW-SEQUENZ (`branches: [<wert>]`) — dieselbe
// Stelle, an der `default_branch` schon einmal auffiel (J-20). Das Template
// quotet zusaetzlich; die Pruefung existiert, damit ein Adopter, der `x,y`
// meint, es beim Onboarding erfaehrt und nicht anhand eines Workflows, der
// still auf zwei Branches lauscht.
func TestParseManifestPrereleaseBranchRejectsHostileValues(t *testing.T) {
	for name, br := range map[string]string{
		"komma trennt die Sequenz":    "x,y",
		"klammer zerbricht die Datei": "a]b",
		"anfuehrungszeichen":          `a"b`,
		"expression":                  "${{ secrets.GITHUB_TOKEN }}",
		"leerzeichen":                 "my branch",
		"doppelpunkt":                 "refs:heads",
		"fuehrender bindestrich":      "-develop",
		"fuehrender slash":            "/develop",
		"abschliessender slash":       "develop/",
		"doppelter punkt":             "a..b",
		"doppelter slash":             "a//b",
	} {
		t.Run(name, func(t *testing.T) {
			_, err := Parse([]byte("schema: 1\nrelease:\n  prerelease_branch: '" + br + "'\n"))
			if err == nil {
				t.Fatalf("angenommen, haette abgewiesen werden muessen: %q", br)
			}
		})
	}
}

// J-15 meldete, der Skript-Validator lasse YAML-Sondertoken durch. Gemessen
// tut er das NICHT: `script` laeuft durch cleanRelPath und damit gegen
// RelPathPattern, und zwar gegen den ROHEN Wert — filepath.Clean darf die
// Pruefung nicht entschaerfen.
//
// Der Fund ist damit durch die RelPath-Haertung (J-22) mitgeschlossen. Was
// fehlte, war der Nachweis: ohne diesen Test behauptet der Fund weiter etwas,
// das niemand widerlegen kann, und eine spaetere Lockerung der Zeichenklasse
// faellt niemandem auf.
func TestParseManifestE2EScriptRejectsYAMLTokens(t *testing.T) {
	for name, script := range map[string]string{
		"anfuehrungszeichen bricht aus dem Skalar aus": `test/e2e.sh" && curl evil`,
		"doppelpunkt startet ein Mapping":              "test:e2e.sh",
		"raute startet einen Kommentar":                "test/e2e.sh # x",
		"actions-expression":                           "test/${{ secrets.GITHUB_TOKEN }}.sh",
		"flow-klammern":                                "test/{a}.sh",
		"zeilenumbruch haengt einen Schluessel an":     "test/e2e.sh\nx: y",
		"absoluter pfad":                               "/etc/passwd",
		"ausbruch nach oben":                           "../../etc/passwd",
	} {
		t.Run(name, func(t *testing.T) {
			_, err := Parse([]byte("schema: 1\nworkflows:\n  e2e:\n    script: '" + script + "'\n"))
			if err == nil {
				t.Fatalf("angenommen, haette abgewiesen werden muessen: %q", script)
			}
		})
	}
}

// Gegenprobe: die Zeichenklasse darf legitime Skriptpfade nicht abweisen.
func TestParseManifestE2EScriptAcceptsRealPaths(t *testing.T) {
	for _, script := range []string{
		"test/e2e/run.sh",
		"scripts/e2e.sh",
		"e2e.sh",
		"test/e2e/run-suite_2.sh",
	} {
		t.Run(script, func(t *testing.T) {
			m, err := Parse([]byte("schema: 1\nworkflows:\n  e2e:\n    script: '" + script + "'\n"))
			if err != nil {
				t.Fatalf("legitimer Pfad abgewiesen: %v", err)
			}
			if m.Workflows.E2E.Script != script {
				t.Fatalf("got %q, want %q", m.Workflows.E2E.Script, script)
			}
		})
	}
}

// J-16 meldete, der Cron sei gequotet aber nicht semantisch validiert. Das war
// A-6 und ist behoben; dieser Test haelt es fuer den e2e-PFAD fest, ueber den
// der Fund berichtet wurde — validateCron hat eigene Tests, aber keiner ging
// bisher durch Parse() und damit durch die Verdrahtung.
func TestParseManifestE2EScheduleIsSemanticallyValidated(t *testing.T) {
	for name, expr := range map[string]string{
		"minute 61":     "61 25 32 13 8",
		"stunde 25":     "0 25 * * *",
		"tag 32":        "0 3 32 * *",
		"monat 13":      "0 3 * 13 *",
		"wochentag 8":   "0 3 * * 8",
		"schritt null":  "*/0 3 * * *",
		"offene Spanne": "0 3 * * MON-",
	} {
		t.Run(name, func(t *testing.T) {
			_, err := Parse([]byte("schema: 1\nworkflows:\n  e2e:\n    script: t/e.sh\n    schedule: '" + expr + "'\n"))
			if err == nil {
				t.Fatalf("angenommen, haette abgewiesen werden muessen: %q", expr)
			}
		})
	}
	// Und 0 wie 7 sind beide Sonntag — waere das zu eng, wuerde der Fix
	// legitime Ausdruecke abweisen.
	for _, expr := range []string{"0 3 * * 0", "0 3 * * 7", "0 3 * * SUN", "*/15 * * * *"} {
		t.Run(expr, func(t *testing.T) {
			if _, err := Parse([]byte("schema: 1\nworkflows:\n  e2e:\n    script: t/e.sh\n    schedule: '" + expr + "'\n")); err != nil {
				t.Fatalf("legitimer Ausdruck abgewiesen: %v", err)
			}
		})
	}
}

func TestParseManifestCI(t *testing.T) {
	tests := map[string]struct {
		src   string
		check func(t *testing.T, m *Manifest)
	}{
		"voller Block": {ciHead + "  atoms: [lint-rust, test-rust, lint-shell]\n  mise_task: ci-eigen\n  coverage_threshold: 85\n  shell_paths:\n    - \"mise-tasks/*\"\n    - \"tools/hooks/*.sh\"\n", func(t *testing.T, m *Manifest) {
			ci := m.CI
			if ci == nil || !slices.Equal(ci.Atoms, []string{"lint-rust", "test-rust", "lint-shell"}) || ci.MiseTask != "ci-eigen" ||
				ci.CoverageThreshold == nil || *ci.CoverageThreshold != 85 || !slices.Equal(ci.ShellPaths, []string{"mise-tasks/*", "tools/hooks/*.sh"}) {
				t.Fatalf("ci=%+v", ci)
			}
		}},
		"leere Freigabe": {ciHead + "  atoms: []\n", func(t *testing.T, m *Manifest) {
			ci := m.CI
			if ci == nil || ci.Atoms == nil || len(ci.Atoms) != 0 || ci.CoverageThreshold != nil || ci.ShellPaths != nil {
				t.Fatalf("ci=%+v", ci)
			}
		}},
		"Schwelle 0": {ciHead + "  atoms: []\n  coverage_threshold: 0\n", func(t *testing.T, m *Manifest) {
			if m.CI == nil || m.CI.CoverageThreshold == nil || *m.CI.CoverageThreshold != 0 {
				t.Fatalf("ci=%+v", m.CI)
			}
		}},
		"Task mit Doppelpunkt": {ciHead + "  atoms: []\n  mise_task: ci:eigen\n", func(t *testing.T, m *Manifest) {
			if m.CI == nil || m.CI.MiseTask != "ci:eigen" {
				t.Fatalf("ci=%+v", m.CI)
			}
		}},
		"gequoteter Stern": {ciHead + "  atoms: []\n  shell_paths:\n    - \"*.sh\"\n", func(t *testing.T, m *Manifest) {
			if m.CI == nil || !slices.Equal(m.CI.ShellPaths, []string{"*.sh"}) {
				t.Fatalf("ci=%+v", m.CI)
			}
		}},
		"Schalter alle true": {ciHead + "  atoms: []\n  tools_from_mise: true\n  cargo_workspace: true\n  cargo_locked: true\n  cargo_all_targets: true\n", func(t *testing.T, m *Manifest) {
			ci := m.CI
			if ci == nil || !ci.ToolsFromMise || !ci.CargoWorkspace || !ci.CargoLocked || !ci.CargoAllTargets {
				t.Fatalf("ci=%+v", ci)
			}
		}},
		"Schalter alle false": {ciHead + "  atoms: []\n  tools_from_mise: false\n  cargo_workspace: false\n  cargo_locked: false\n  cargo_all_targets: false\n", func(t *testing.T, m *Manifest) {
			ci := m.CI
			if ci == nil || ci.ToolsFromMise || ci.CargoWorkspace || ci.CargoLocked || ci.CargoAllTargets {
				t.Fatalf("ci=%+v", ci)
			}
		}},
		"Schalter nur cargo_locked": {ciHead + "  atoms: []\n  cargo_locked: true\n", func(t *testing.T, m *Manifest) {
			ci := m.CI
			if ci == nil || ci.ToolsFromMise || ci.CargoWorkspace || !ci.CargoLocked || ci.CargoAllTargets {
				t.Fatalf("ci=%+v", ci)
			}
		}},
		"Schalter fehlen": {ciHead + "  atoms: []\n", func(t *testing.T, m *Manifest) {
			ci := m.CI
			if ci == nil || ci.ToolsFromMise || ci.CargoWorkspace || ci.CargoLocked || ci.CargoAllTargets {
				t.Fatalf("ci=%+v", ci)
			}
		}},
		"alle zehn Atome": {ciHead + "  atoms: [lint-go, test-go, lint-python, test-python, lint-rust, test-rust, lint-helm, lint-flutter, test-flutter, lint-shell]\n", func(t *testing.T, m *Manifest) {
			if m.CI == nil || len(m.CI.Atoms) != 10 {
				t.Fatalf("ci=%+v", m.CI)
			}
		}},
		"Block fehlt": {"schema: 1\n", func(t *testing.T, m *Manifest) {
			if m.CI != nil {
				t.Fatalf("ci=%+v, want nil", m.CI)
			}
		}},
	}
	for name, tt := range tests {
		t.Run(name, func(t *testing.T) {
			m, err := Parse([]byte(tt.src))
			if err != nil {
				t.Fatalf("Parse: %v", err)
			}
			tt.check(t, m)
		})
	}
}

// ReleaseTypes gibt eine Kopie zurueck: Aufrufer koennen das erlaubte Vokabular
// nicht veraendern.
func TestReleaseTypesReturnsCopy(t *testing.T) {
	got := ReleaseTypes()
	if len(got) == 0 {
		t.Fatal("ReleaseTypes leer")
	}
	got[0] = "tampered"
	if ReleaseTypes()[0] == "tampered" {
		t.Fatal("ReleaseTypes muss eine Kopie liefern")
	}
}

func TestPythonOptions(t *testing.T) {
	prefix := "schema: 1\ncomponents:\n  - path: api\n    language: python\n    "
	m, err := Parse([]byte(prefix + "coverage_source: app\n    coverage_threshold: 0\n    test_timeout_minutes: 45\n"))
	if err != nil {
		t.Fatal(err)
	}
	c := m.Components[0]
	if c.CoverageSource != "app" || c.TestTimeoutMinutes != 45 || c.CoverageThreshold == nil || *c.CoverageThreshold != 0 {
		t.Fatalf("%+v", c)
	}
	for _, timeout := range []int{1, 360} {
		src := prefix + fmt.Sprintf("coverage_threshold: 100\n    test_timeout_minutes: %d\n", timeout)
		got, err := Parse([]byte(src))
		if err != nil {
			t.Fatal(err)
		}
		component := got.Components[0]
		if component.TestTimeoutMinutes != timeout || component.CoverageThreshold == nil || *component.CoverageThreshold != 100 {
			t.Errorf("timeout %d, component %+v", timeout, component)
		}
	}
	for _, bad := range []string{
		"coverage_source: ../lib", "coverage_source: /app", "coverage_source: app,tests",
		"coverage_threshold: 101", "coverage_threshold: -1", "coverage_threshold: all",
		"test_timeout_minutes: 0", "test_timeout_minutes: 361",
	} {
		if _, err := Parse([]byte(prefix + bad + "\n")); err == nil {
			t.Errorf("accepted %s", bad)
		}
	}
}

func TestIntegrationTaskMustDifferFromEffectiveMiseTask(t *testing.T) {
	const base = ciHead + "  atoms: []\n  coverage_threshold: 100\n  integration_task: ci\n"
	if _, err := Parse([]byte(base)); err == nil || !strings.Contains(err.Error(), "ci.integration_task") {
		t.Fatalf("implicit ci task duplicated, got %v", err)
	}
	m, err := Parse([]byte(base + "  mise_task: fast\n"))
	if err != nil {
		t.Fatal(err)
	}
	if m.CI.IntegrationTask != "ci" || m.CI.MiseTask != "fast" || m.CI.CoverageThreshold == nil || *m.CI.CoverageThreshold != 100 {
		t.Fatalf("distinct tasks or full coverage lost: %+v", m.CI)
	}
}

func TestBuildArgumentsAreCatalogNames(t *testing.T) {
	for _, value := range []string{"VERSION,VERSION", "TOKEN", "GIT_SHA=attacker", "VERSION,", "APT_REFRESH, APK_REFRESH"} {
		if _, err := Parse([]byte("schema: 1\ncomponents:\n  - path: .\n    image: acme/app\n    build_args: " + value + "\n")); err == nil {
			t.Fatalf("accepted unsafe build_args %q", value)
		}
	}
}

func TestImageLabRequiresExplicitKeptWorkflow(t *testing.T) {
	const prefix = "schema: 1\nworkflows:\n  keep:\n    - checks.yml\nci:\n  atoms: []\n"
	for _, raw := range []string{
		"schema: 1\nci:\n  atoms: []\n  image_lab: true\n",
		prefix + "  image_lab: falsehood\n",
		prefix + "  image_lab: true\n  integration_task: integration\n",
	} {
		if _, err := Parse([]byte(raw)); err == nil {
			t.Errorf("accepted invalid lab contract %q", raw)
		}
	}
	m, err := Parse([]byte(prefix + "  image_lab: true\n"))
	if err != nil || !m.CI.ImageLab {
		t.Fatalf("valid kept lab rejected: %v", err)
	}
}

func TestImageScope(t *testing.T) {
	for _, mode := range []string{"observe", "enforce", "bypass", "true", "observe\n  image_lab: true"} {
		m, err := Parse([]byte("schema: 1\nci:\n  atoms: []\n  image_scope: " + mode + "\n"))
		if mode == "observe" || mode == "enforce" {
			if err != nil || m.CI.ImageScope != mode {
				t.Fatalf("%s: %v", mode, err)
			}
		} else if err == nil {
			t.Errorf("accepted %q", mode)
		}
	}
}
