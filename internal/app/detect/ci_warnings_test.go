package detect

import (
	"context"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/serverkraken/reusable-workflows/internal/domain"
)

const ciCargoToml = "[package]\nname = \"demo\"\nversion = \"0.1.0\"\n"

// wantCIWarning beschreibt eine erwartete Warnung in Reihenfolge. Path leer
// heisst: die Warnung traegt keinen Pfad.
type wantCIWarning struct {
	code, path, contains string
}

// ciWarningsOf filtert die Warnungen auf die ci-Codes und auf die fehlende
// mise.toml (declared_file_missing mit Path mise.toml, Spec 4.9).
func ciWarningsOf(ws []domain.Warning) []domain.Warning {
	var out []domain.Warning
	for _, w := range ws {
		if w.Code == "declared_task_missing" || w.Code == "ci_declared_unused" ||
			(w.Code == "declared_file_missing" && w.Path == "mise.toml") {
			out = append(out, w)
		}
	}
	return out
}

func TestCIWarnings(t *testing.T) {
	for _, tc := range []struct {
		name     string
		files    map[string]string
		links    map[string]string // Symlinks rel -> Ziel, nach dem Anlegen des Repos
		ci       string            // Block ci ohne Kopfzeile; leer heisst: kein Block
		wantMise bool
		want     []wantCIWarning
	}{
		{
			name:     "Task fehlt in mise.toml",
			files:    map[string]string{"Cargo.toml": ciCargoToml, "mise.toml": miseTomlPlain},
			ci:       "  atoms: []\n  mise_task: ci-eigen\n",
			wantMise: true,
			want:     []wantCIWarning{{"declared_task_missing", "mise-tasks/ci-eigen", "ci-eigen"}},
		},
		{
			name:     "mise.toml fehlt",
			files:    map[string]string{"Cargo.toml": ciCargoToml},
			ci:       "  atoms: []\n  mise_task: ci-eigen\n",
			wantMise: true,
			want:     []wantCIWarning{{"declared_task_missing", "mise.toml", "ci-eigen"}},
		},
		{
			name:     "Task mit Doppelpunkt fehlt",
			files:    map[string]string{"Cargo.toml": ciCargoToml, "mise.toml": miseTomlPlain},
			ci:       "  atoms: []\n  mise_task: ci:eigen\n",
			wantMise: true,
			want:     []wantCIWarning{{"declared_task_missing", "mise-tasks/ci/eigen", "ci:eigen"}},
		},
		{
			name: "Task vorhanden als Dateitask",
			files: map[string]string{
				"Cargo.toml":          ciCargoToml,
				"mise.toml":           miseTomlPlain,
				"mise-tasks/ci-eigen": "#!/bin/sh\n",
			},
			ci:       "  atoms: []\n  mise_task: ci-eigen\n",
			wantMise: true,
		},
		{
			name:  "Atom ohne Sprache",
			files: map[string]string{"Cargo.toml": ciCargoToml},
			ci:    "  atoms: [lint-go]\n",
			want: []wantCIWarning{
				{"ci_declared_unused", ".github/onboard.yml", "lint-go"},
				{"ci_declared_unused", ".github/onboard.yml", "only secscan"},
			},
		},
		{
			name:  "lint-shell ohne Shell",
			files: map[string]string{"Cargo.toml": ciCargoToml},
			ci:    "  atoms: [lint-shell]\n",
			want: []wantCIWarning{
				{"ci_declared_unused", ".github/onboard.yml", "lint-shell"},
				{"ci_declared_unused", ".github/onboard.yml", "only secscan"},
			},
		},
		{
			name:  "lint-shell mit Shell-Skript",
			files: map[string]string{"Cargo.toml": ciCargoToml, "scripts/run.sh": "#!/bin/sh\n"},
			ci:    "  atoms: [lint-shell]\n",
		},
		{
			name:  "shell_paths ohne lint-shell",
			files: map[string]string{"Cargo.toml": ciCargoToml},
			ci:    "  atoms: []\n  shell_paths: [\"mise-tasks/*\"]\n",
			want: []wantCIWarning{
				{"ci_declared_unused", ".github/onboard.yml", "shell_paths"},
				{"ci_declared_unused", ".github/onboard.yml", "only secscan"},
			},
		},
		{
			name:  "Schwelle ohne Test-Atom",
			files: map[string]string{"Cargo.toml": ciCargoToml},
			ci:    "  atoms: [lint-rust]\n  coverage_threshold: 85\n",
			want:  []wantCIWarning{{"ci_declared_unused", ".github/onboard.yml", "coverage_threshold"}},
		},
		{
			name:  "shell_paths mit lint-shell",
			files: map[string]string{"Cargo.toml": ciCargoToml},
			ci:    "  atoms: [lint-shell]\n  shell_paths: [\"mise-tasks/*\"]\n",
		},
		{
			name:  "leere Freigabe ohne Task ci: nur secscan",
			files: map[string]string{"Cargo.toml": ciCargoToml},
			ci:    "  atoms: []\n",
			want:  []wantCIWarning{{"ci_declared_unused", ".github/onboard.yml", "only secscan"}},
		},
		{
			name:     "leere Freigabe mit Task ci: mise-ci traegt die CI",
			files:    map[string]string{"Cargo.toml": ciCargoToml, "mise.toml": "[tasks.ci]\nrun = \"true\"\n"},
			ci:       "  atoms: []\n",
			wantMise: true,
		},
		{
			name: "mise_task im GitOps-Profil erreicht keinen Job",
			files: func() map[string]string {
				f := map[string]string{"mise-tasks/ci-eigen": "#!/bin/sh\n"}
				for k, v := range gitopsFiles {
					f[k] = v
				}
				return f
			}(),
			ci:   "  atoms: []\n  mise_task: ci-eigen\n",
			want: []wantCIWarning{{"ci_declared_unused", ".github/onboard.yml", "GitOps"}},
		},
		{
			name: "stimmig",
			files: map[string]string{
				"Cargo.toml":          ciCargoToml,
				"mise.toml":           miseTomlPlain,
				"mise-tasks/ci-eigen": "#!/bin/sh\n",
			},
			ci:       "  atoms: [lint-rust, test-rust]\n  mise_task: ci-eigen\n  coverage_threshold: 85\n",
			wantMise: true,
		},
		{
			name:  "cargo_locked ohne Rust-Atom",
			files: map[string]string{"go.mod": "module x\ngo 1.22\n"},
			ci:    "  atoms: [lint-go]\n  cargo_locked: true\n",
			want:  []wantCIWarning{{"ci_declared_unused", ".github/onboard.yml", "cargo_locked"}},
		},
		{
			name:  "cargo_workspace ohne Rust-Atom",
			files: map[string]string{"Cargo.toml": ciCargoToml},
			ci:    "  atoms: []\n  cargo_workspace: true\n",
			want: []wantCIWarning{
				{"ci_declared_unused", ".github/onboard.yml", "cargo_workspace"},
				{"ci_declared_unused", ".github/onboard.yml", "only secscan"},
			},
		},
		{
			name:  "cargo_all_targets nur mit test-rust",
			files: map[string]string{"Cargo.toml": ciCargoToml},
			ci:    "  atoms: [test-rust]\n  cargo_all_targets: true\n",
			want:  []wantCIWarning{{"ci_declared_unused", ".github/onboard.yml", "cargo_all_targets"}},
		},
		{
			name:  "cargo_all_targets mit lint-rust",
			files: map[string]string{"Cargo.toml": ciCargoToml},
			ci:    "  atoms: [lint-rust]\n  cargo_all_targets: true\n",
		},
		{
			name:  "tools_from_mise ohne Verbraucher",
			files: map[string]string{"Cargo.toml": ciCargoToml, "mise.toml": miseTomlPlain},
			ci:    "  atoms: [lint-rust]\n  tools_from_mise: true\n",
			want:  []wantCIWarning{{"ci_declared_unused", ".github/onboard.yml", "tools_from_mise"}},
		},
		{
			name: "tools_from_mise mit lint-shell als einzigem Verbraucher",
			files: map[string]string{
				"Cargo.toml":       ciCargoToml,
				"mise.toml":        miseTomlPlain,
				"tools/hooks/x.sh": "#!/bin/sh\n",
			},
			ci: "  atoms: [lint-shell]\n  tools_from_mise: true\n",
		},
		{
			name:  "cargo_workspace nur mit test-rust",
			files: map[string]string{"Cargo.toml": ciCargoToml},
			ci:    "  atoms: [test-rust]\n  cargo_workspace: true\n",
		},
		{
			name:  "tools_from_mise ohne mise.toml",
			files: map[string]string{"Cargo.toml": ciCargoToml},
			ci:    "  atoms: [test-rust]\n  tools_from_mise: true\n",
			want:  []wantCIWarning{{"declared_file_missing", "mise.toml", "tools_from_mise"}},
		},
		{
			name:  "mise.toml als Symlink",
			files: map[string]string{"Cargo.toml": ciCargoToml, "real.toml": miseTomlPlain},
			links: map[string]string{"mise.toml": "real.toml"},
			ci:    "  atoms: [test-rust]\n  tools_from_mise: true\n",
			want:  []wantCIWarning{{"declared_file_missing", "mise.toml", "tools_from_mise"}},
		},
		{
			name: "stimmig mit Cargo- und Mise-Schaltern",
			files: map[string]string{
				"Cargo.toml":       ciCargoToml,
				"mise.toml":        miseTomlPlain,
				"tools/hooks/x.sh": "#!/bin/sh\n",
			},
			ci: "  atoms: [lint-rust, test-rust]\n  tools_from_mise: true\n  cargo_workspace: true\n  cargo_locked: true\n  cargo_all_targets: true\n",
		},
		{
			name:  "ohne Block",
			files: map[string]string{"Cargo.toml": ciCargoToml},
		},
	} {
		t.Run(tc.name, func(t *testing.T) {
			files := map[string]string{}
			for k, v := range tc.files {
				files[k] = v
			}
			if tc.ci != "" {
				files[".github/onboard.yml"] = "schema: 1\nci:\n" + tc.ci
			}
			repo := miseRepo(t, files)
			for rel, target := range tc.links {
				if err := os.Symlink(target, filepath.Join(repo, rel)); err != nil {
					t.Fatalf("Symlink %s anlegen: %v", rel, err)
				}
			}
			res, err := (Service{}).Detect(context.Background(), Request{RepoPath: repo})
			if err != nil {
				t.Fatalf("Detect: %v", err)
			}
			if res.Profile.MiseCI != tc.wantMise {
				t.Errorf("mise_ci = %v, erwartet %v", res.Profile.MiseCI, tc.wantMise)
			}
			got := ciWarningsOf(res.Profile.Warnings)
			if len(got) != len(tc.want) {
				t.Fatalf("ci-Warnungen = %d, erwartet %d: %+v", len(got), len(tc.want), got)
			}
			for i, w := range tc.want {
				g := got[i]
				if g.Code != w.code || g.Path != w.path || !strings.Contains(g.Message, w.contains) {
					t.Errorf("Warnung %d = {%s %q %q}, erwartet {%s %q ...%q...}", i, g.Code, g.Path, g.Message, w.code, w.path, w.contains)
				}
			}
		})
	}
}

func TestImageLabRequiresOneReleaseAndKeptSource(t *testing.T) {
	dir := t.TempDir()
	write := func(name, contents string) {
		t.Helper()
		full := filepath.Join(dir, name)
		if err := os.MkdirAll(filepath.Dir(full), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(full, []byte(contents), 0o600); err != nil {
			t.Fatal(err)
		}
	}
	write(".github/onboard.yml", "schema: 1\nworkflows:\n  keep:\n    - checks.yml\nci:\n  atoms: []\n  image_lab: true\n")
	write("package.json", `{"name":"lab","version":"1.0.0"}`)
	detect := func() (Result, error) {
		return (Service{}).Detect(context.Background(), Request{RepoPath: dir})
	}
	if _, err := detect(); err == nil || !strings.Contains(err.Error(), "single release Dockerfile") {
		t.Fatalf("no release image: %v", err)
	}
	write("Dockerfile", "FROM scratch\n")
	if _, err := detect(); err == nil || !strings.Contains(err.Error(), "checks.yml") {
		t.Fatalf("missing workflow: %v", err)
	}
	write(".github/workflows/checks.yml", "on: workflow_call\n")
	if result, err := detect(); err != nil || !result.Profile.CI.ImageLab {
		t.Fatalf("real workflow: %v", err)
	}
}
