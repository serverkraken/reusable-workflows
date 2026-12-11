package detect

import (
	"os"
	"path/filepath"
	"reflect"
	"sort"
	"testing"

	"github.com/serverkraken/reusable-workflows/internal/domain"
	"github.com/serverkraken/reusable-workflows/internal/manifest"
)

func TestMiseTaskRe(t *testing.T) {
	const legacy = `(?m)^(\[tasks\.ci\]|\[tasks\."ci"\])[ \t\v\f\r]*$`
	if got := miseTaskRe("ci").String(); got != legacy {
		t.Errorf("miseTaskRe(ci) = %s, erwartet %s", got, legacy)
	}
	for _, tc := range []struct {
		name, line string
		want       bool
	}{
		{"ci:eigen", `[tasks."ci:eigen"]`, true},
		{"ci:eigen", `[tasks.ci:eigen]`, false},
		{"ci-eigen", `[tasks.ci-eigen]`, true},
		{"ci-eigen", `[tasks."ci-eigen"]`, true},
		{"ci-eigen", `[tasks.ci-eigenx]`, false},
		{"a.b", `[tasks.aXb]`, false},
	} {
		if got := miseTaskRe(tc.name).MatchString(tc.line); got != tc.want {
			t.Errorf("miseTaskRe(%q) auf %q = %v, erwartet %v", tc.name, tc.line, got, tc.want)
		}
	}
}

func TestComponentAtomsMatchManifest(t *testing.T) {
	var got []string
	for _, atoms := range componentAtoms {
		got = append(got, atoms...)
	}
	got = append(got, "lint-shell")
	want := append([]string{}, manifest.CIAtoms...)
	sort.Strings(got)
	sort.Strings(want)
	if !reflect.DeepEqual(got, want) {
		t.Errorf("componentAtoms + lint-shell = %v, manifest.CIAtoms = %v", got, want)
	}
}

func TestRenderedAtoms(t *testing.T) {
	for _, tc := range []struct {
		name string
		lang string
		ci   *domain.CISpec
		want []string
	}{
		{"rust ohne Block", "rust", nil, []string{"lint-rust", "test-rust"}},
		{"rust leere Freigabe", "rust", &domain.CISpec{Atoms: []string{}}, nil},
		{"rust fremdes Atom", "rust", &domain.CISpec{Atoms: []string{"lint-rust", "lint-go"}}, []string{"lint-rust"}},
		{"node ohne Block", "node", nil, nil},
		{"helm", "helm", &domain.CISpec{Atoms: []string{"lint-helm"}}, []string{"lint-helm"}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			got := renderedAtoms(tc.lang, tc.ci)
			if len(got) == 0 && len(tc.want) == 0 {
				return
			}
			if !reflect.DeepEqual(got, tc.want) {
				t.Errorf("renderedAtoms = %v, erwartet %v", got, tc.want)
			}
		})
	}
}

func TestHasMiseTask(t *testing.T) {
	for _, tc := range []struct {
		name  string
		task  string
		files map[string]string
		link  bool
		want  bool
	}{
		{"Dateitask mit Doppelpunkt", "ci:eigen", map[string]string{"mise.toml": miseTomlPlain, "mise-tasks/ci/eigen": "#!/bin/sh\n"}, false, true},
		{"Tabellenkopf mit Doppelpunkt", "ci:eigen", map[string]string{"mise.toml": "[tasks.\"ci:eigen\"]\n"}, false, true},
		{"ohne mise.toml", "ci:eigen", map[string]string{"mise-tasks/ci/eigen": "#!/bin/sh\n"}, false, false},
		{"Symlink zaehlt nicht", "ci-eigen", map[string]string{"mise.toml": miseTomlPlain}, true, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			repo := miseRepo(t, tc.files)
			if tc.link {
				target := filepath.Join(repo, "ziel")
				if err := os.WriteFile(target, []byte("x"), 0o755); err != nil {
					t.Fatal(err)
				}
				if err := os.MkdirAll(filepath.Join(repo, "mise-tasks"), 0o755); err != nil {
					t.Fatal(err)
				}
				if err := os.Symlink(target, filepath.Join(repo, "mise-tasks", "ci-eigen")); err != nil {
					t.Fatal(err)
				}
			}
			if got := hasMiseTask(repo, tc.task); got != tc.want {
				t.Errorf("hasMiseTask(%q) = %v, erwartet %v", tc.task, got, tc.want)
			}
		})
	}
}
