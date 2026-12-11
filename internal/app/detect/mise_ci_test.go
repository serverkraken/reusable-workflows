package detect

import (
	"context"
	"os"
	"path/filepath"
	"reflect"
	"testing"

	"github.com/serverkraken/reusable-workflows/internal/domain"
)

// miseRepo legt ein Repo aus (Pfad -> Inhalt) in einem Temp-Verzeichnis an.
func miseRepo(t *testing.T, files map[string]string) string {
	t.Helper()
	repo := t.TempDir()
	for rel, content := range files {
		p := filepath.Join(repo, rel)
		if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(p, []byte(content), 0o755); err != nil {
			t.Fatal(err)
		}
	}
	return repo
}

func detectMiseCI(t *testing.T, repo string) bool {
	t.Helper()
	res, err := (Service{}).Detect(context.Background(), Request{RepoPath: repo})
	if err != nil {
		t.Fatalf("Detect: %v", err)
	}
	return res.Profile.MiseCI
}

const miseTomlPlain = "[tools]\nshellcheck = \"0.10.0\"\n"

var gitopsFiles = map[string]string{
	"mise.toml":                        "[tasks.ci]\nrun = \"true\"\n",
	".sops.yaml":                       "creation_rules: []\n",
	"makejinja.toml":                   "",
	"kubernetes/apps/app1/kustom.yaml": "",
}

// Spec 4.1: mise.toml im Wurzelverzeichnis plus Task `ci`, kein Sprachprofil,
// kein GitOps -> mise_ci. Die Faelle sind Zwillinge der bats-Tests in
// tests/shell/onboard-detect.bats.
func TestMiseCISignal(t *testing.T) {
	for _, tc := range []struct {
		name  string
		files map[string]string
		want  bool
	}{
		{"Dateitask mise-tasks/ci", map[string]string{"mise.toml": miseTomlPlain, "mise-tasks/ci": "#!/bin/sh\n"}, true},
		{"[tasks.ci]", map[string]string{"mise.toml": miseTomlPlain + "\n[tasks.ci]\nrun = \"true\"\n"}, true},
		{"[tasks.\"ci\"]", map[string]string{"mise.toml": miseTomlPlain + "\n[tasks.\"ci\"]\nrun = \"true\"\n"}, true},
		{"[tasks.ci] mit Leerraum und CRLF", map[string]string{"mise.toml": "[tasks.ci]  \r\nrun = \"true\"\r\n"}, true},
		{"[tasks.ci] ohne Zeilenende am Dateiende", map[string]string{"mise.toml": "[tasks.ci]"}, true},
		{"mise.toml ohne Task ci", map[string]string{"mise.toml": miseTomlPlain + "\n[tasks.build]\nrun = \"true\"\n"}, false},
		{"Task ci ohne mise.toml (nur Dateitask)", map[string]string{"mise-tasks/ci": "#!/bin/sh\n"}, false},
		{"mise-tasks/ci.sh zaehlt nicht", map[string]string{"mise.toml": miseTomlPlain, "mise-tasks/ci.sh": "#!/bin/sh\n"}, false},
		{"[tasks.ci.env] ist keine Task-Tabelle ci", map[string]string{"mise.toml": "[tasks.ci.env]\nX = \"1\"\n"}, false},
		{"[tasks.cibuild] ist nicht ci", map[string]string{"mise.toml": "[tasks.cibuild]\nrun = \"true\"\n"}, false},
		{"eingerueckter Header zaehlt nicht", map[string]string{"mise.toml": " [tasks.ci]\n"}, false},
		{"[tasks]-Tabelle mit ci = ... zaehlt nicht", map[string]string{"mise.toml": "[tasks]\nci = \"echo ci\"\n"}, false},
		{"[tasks.ci] mit Kommentar dahinter zaehlt nicht", map[string]string{"mise.toml": "[tasks.ci] # Pruefung\nrun = \"true\"\n"}, false},
		{".mise.toml zaehlt nicht", map[string]string{".mise.toml": "[tasks.ci]\n"}, false},
		{"Sprachprofil go mit Task ci", map[string]string{"go.mod": "module example.com/x\n\ngo 1.22\n", "mise.toml": "[tasks.ci]\n"}, false},
		{"Sprachprofil node (hat kein Atom) mit Task ci", map[string]string{"package.json": "{}\n", "mise.toml": "[tasks.ci]\n"}, true},
		{"GitOps-Profil mit Task ci", gitopsFiles, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			if got := detectMiseCI(t, miseRepo(t, tc.files)); got != tc.want {
				t.Errorf("mise_ci = %v, erwartet %v", got, tc.want)
			}
		})
	}
}

// Symlinks sind keine regulaeren Dateien — wie bei iac/shell, in beiden
// Engines. Ein Link auf eine echte Datei im Repo oder ins Leere zaehlt nicht.
func TestMiseCIIgnoresSymlinksAndDirectories(t *testing.T) {
	t.Run("mise.toml als Symlink", func(t *testing.T) {
		repo := miseRepo(t, map[string]string{"real.toml": "[tasks.ci]\n"})
		if err := os.Symlink("real.toml", filepath.Join(repo, "mise.toml")); err != nil {
			t.Fatal(err)
		}
		if detectMiseCI(t, repo) {
			t.Error("ein Symlink mise.toml darf nicht zaehlen")
		}
	})
	t.Run("mise-tasks/ci als Symlink", func(t *testing.T) {
		repo := miseRepo(t, map[string]string{"mise.toml": miseTomlPlain, "tasks/real": "#!/bin/sh\n"})
		if err := os.MkdirAll(filepath.Join(repo, "mise-tasks"), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.Symlink("../tasks/real", filepath.Join(repo, "mise-tasks", "ci")); err != nil {
			t.Fatal(err)
		}
		if detectMiseCI(t, repo) {
			t.Error("ein Symlink mise-tasks/ci darf nicht zaehlen")
		}
	})
	t.Run("mise-tasks/ci als Verzeichnis", func(t *testing.T) {
		repo := miseRepo(t, map[string]string{"mise.toml": miseTomlPlain, "mise-tasks/ci/x": "x"})
		if detectMiseCI(t, repo) {
			t.Error("ein Verzeichnis mise-tasks/ci darf nicht zaehlen")
		}
	})
	t.Run("mise.toml als Verzeichnis", func(t *testing.T) {
		repo := miseRepo(t, map[string]string{"mise.toml/x": "[tasks.ci]\n"})
		if detectMiseCI(t, repo) {
			t.Error("ein Verzeichnis mise.toml darf nicht zaehlen")
		}
	})
}

// Der wahrscheinlichste echte Adopter: Task ci UND Shell-Skripte. Beide
// Signale muessen nebeneinander stehen, und es bleibt ein Repo ohne Sprache.
func TestMiseCIWithShellFixture(t *testing.T) {
	p := detectFixture(t, "mise-ci-with-shell").Profile
	if !p.MiseCI {
		t.Error("erwartet mise_ci=true")
	}
	if p.Shell == nil {
		t.Fatal("erwartet ein shell-Signal, bekam nil")
	}
	if got, want := p.Shell.Paths, []string{"scripts/**/*.sh"}; !reflect.DeepEqual(got, want) {
		t.Errorf("shell.paths = %v, erwartet %v", got, want)
	}
	if p.Components[0].PrimaryLanguage != "generic" {
		t.Errorf("primary_language = %q, erwartet generic", p.Components[0].PrimaryLanguage)
	}
}

func TestMiseCIFixtures(t *testing.T) {
	for _, name := range []string{"mise-ci-file-task", "mise-ci-toml-task"} {
		t.Run(name, func(t *testing.T) {
			p := detectFixture(t, name).Profile
			if !p.MiseCI {
				t.Error("erwartet mise_ci=true")
			}
			if p.Components[0].PrimaryLanguage != "generic" {
				t.Errorf("primary_language = %q, erwartet generic", p.Components[0].PrimaryLanguage)
			}
		})
	}
}

// Rueckwaertskompatibilitaet: ohne Signal darf der Schluessel im Profil nicht
// stehen (omitempty), sonst aendert sich das Profil jedes Adopters.
func TestNoMiseCIWhenAbsent(t *testing.T) {
	if detectFixture(t, "go-repo").Profile.MiseCI {
		t.Error("go-repo darf kein mise_ci tragen")
	}
}

// Eine nicht lesbare mise.toml ist kein Fehler der Erkennung, sondern "keine
// Task ci": die Bash-Engine (`grep ... 2>/dev/null`) verhaelt sich genauso.
func TestMiseCIUnreadableTomlIsNoTask(t *testing.T) {
	if os.Geteuid() == 0 {
		t.Skip("root liest auch Dateien ohne Leserechte")
	}
	repo := miseRepo(t, map[string]string{"mise.toml": "[tasks.ci]\n"})
	toml := filepath.Join(repo, "mise.toml")
	if err := os.Chmod(toml, 0o000); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = os.Chmod(toml, 0o644) })
	if detectMiseCI(t, repo) {
		t.Error("eine nicht lesbare mise.toml darf nicht als Task ci zaehlen")
	}
}

// Die Detektoren liefern aus einem Repo keine Mischung aus Komponenten mit und
// ohne Atom (ein Monorepo findet nur Go-Workspaces und Dockerfile-Verzeichnisse),
// deshalb wird die Klassifikation hier mit einem gebauten Profil geprueft.
func TestClassifyMiseCIComponentCombinations(t *testing.T) {
	repo := miseRepo(t, map[string]string{"mise.toml": "[tasks.ci]\n"})
	comp := func(lang string) domain.Component { return domain.Component{PrimaryLanguage: lang} }
	for _, tc := range []struct {
		name       string
		components []domain.Component
		want       bool
	}{
		{"Monorepo: eine Komponente mit Atom (go), eine ohne (generic)", []domain.Component{comp("generic"), comp("go")}, false},
		{"Monorepo: Atom-Komponente zuerst", []domain.Component{comp("helm"), comp("generic")}, false},
		{"Monorepo: nur Komponenten ohne Atom", []domain.Component{comp("generic"), comp("node")}, true},
		{"ohne Komponenten", nil, true},
		{"ohne Komponenten, leere Liste", []domain.Component{}, true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			if got := classifyMiseCI(repo, nil, tc.components, nil); got != tc.want {
				t.Errorf("classifyMiseCI = %v, erwartet %v", got, tc.want)
			}
		})
	}
	if classifyMiseCI(repo, &domain.GitOpsSignal{}, nil, nil) {
		t.Error("ein GitOps-Signal schliesst mise_ci aus, auch ohne Komponenten")
	}
}

// Ohne mise darf ein Repo mit Shell-Skripten kein mise_ci tragen (Gegenstueck zu
// mise-ci-with-shell).
func TestGenericShellFixtureHasNoMiseCI(t *testing.T) {
	p := detectFixture(t, "generic-shell").Profile
	if p.MiseCI {
		t.Error("generic-shell hat keine mise.toml und darf kein mise_ci tragen")
	}
	if p.Shell == nil {
		t.Error("erwartet ein shell-Signal")
	}
}

// Spec 2026-12-11, 4.3: mit ci-Block zaehlen die tatsaechlich gerenderten Atome
// und die Task kommt aus ci.mise_task.
func TestMiseCIWithCIBlock(t *testing.T) {
	const ciToml = "[tasks.ci]\nrun = \"true\"\n"
	withGitops := map[string]string{}
	for k, v := range gitopsFiles {
		withGitops[k] = v
	}
	withGitops["mise-tasks/ci-eigen"] = "#!/bin/sh\n"
	for _, tc := range []struct {
		name  string
		files map[string]string
		ci    string
		want  bool
	}{
		{"eigene Task neben Rust-Atomen", map[string]string{"Cargo.toml": "", "mise.toml": miseTomlPlain, "mise-tasks/ci-eigen": "#!/bin/sh\n"}, "atoms: [lint-rust, test-rust]\n  mise_task: ci-eigen", true},
		{"Task ci, leere Freigabe", map[string]string{"Cargo.toml": "", "mise.toml": ciToml}, "atoms: []", true},
		{"Task ci, Atom freigegeben", map[string]string{"Cargo.toml": "", "mise.toml": ciToml}, "atoms: [lint-rust]", false},
		{"Go, leere Freigabe", map[string]string{"go.mod": "module example.com/x\n\ngo 1.22\n", "mise.toml": ciToml}, "atoms: []", true},
		{"Go, test-go freigegeben", map[string]string{"go.mod": "module example.com/x\n\ngo 1.22\n", "mise.toml": ciToml}, "atoms: [test-go]", false},
		{"GitOps mit eigener Task", withGitops, "atoms: []\n  mise_task: ci-eigen", false},
		{"eigene Task fehlt", map[string]string{"Cargo.toml": "", "mise.toml": miseTomlPlain}, "atoms: []\n  mise_task: ci-eigen", true},
		{"eigene Task ohne mise.toml", map[string]string{"Cargo.toml": ""}, "atoms: []\n  mise_task: ci-eigen", true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			files := map[string]string{}
			for k, v := range tc.files {
				files[k] = v
			}
			files[".github/onboard.yml"] = "schema: 1\nci:\n  " + tc.ci + "\n"
			if got := detectMiseCI(t, miseRepo(t, files)); got != tc.want {
				t.Errorf("mise_ci = %v, erwartet %v", got, tc.want)
			}
		})
	}
}
