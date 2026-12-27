package detect

import (
	"os"
	"path/filepath"
	"reflect"
	"testing"

	"github.com/serverkraken/reusable-workflows/internal/domain"
	"github.com/serverkraken/reusable-workflows/internal/manifest"
)

func TestCGOOnlyInSelectedGoSourcesOrKnownDependencies(t *testing.T) {
	for name, tc := range map[string]struct {
		file, source, mod string
		want              bool
	}{
		"ordinary import": {"source.go", "import \"fmt\"", "", false},
		"direct":          {"source.go", "package abc\nimport \"C\"", "", true},
		"block":           {"source.go", "import (\n\t\"C\"\n)", "", true},
		"documentation":   {"notes.md", "import \"C\"", "", false},
		"dependency":      {"source.go", "package abc", "require github.com/mattn/go-sqlite3 v1.14.0", true},
	} {
		t.Run(name, func(t *testing.T) {
			repo := t.TempDir()
			mustWrite(t, filepath.Join(repo, "other.go"), "import \"C\"")
			component := filepath.Join(repo, "app")
			if err := os.MkdirAll(filepath.Join(component, "src"), 0755); err != nil {
				t.Fatal(err)
			}
			mustWrite(t, filepath.Join(component, "go.mod"), "module example.com/app\n"+tc.mod)
			mustWrite(t, filepath.Join(component, "src", tc.file), tc.source)
			var errs fsErrors
			if got := detectCGO(repo, "app", "go", &errs); got != tc.want || len(errs.seen) != 0 {
				t.Fatalf("cgo=%v, want %v, errors=%v", got, tc.want, errs.seen)
			}
			if detectCGO(repo, "app", "rust", &errs) {
				t.Fatal("non-Go component acquired CGO")
			}
		})
	}
}

func TestPackageExcludesOnlyItsOwnComponentImages(t *testing.T) {
	pkg := &manifest.Package{Images: manifest.PackageImages{
		Game:    manifest.ImageSpec{Dockerfile: "game/Dockerfile"},
		Adapter: manifest.ImageSpec{Dockerfile: "Dockerfile.adapter"},
	}}
	inputs := []domain.Component{
		{Path: ".", Dockerfiles: []domain.Dockerfile{{Path: "Dockerfile"}, {Path: "Dockerfile.adapter"}}},
		{Path: "game", Dockerfiles: []domain.Dockerfile{{Path: "Dockerfile"}, {Path: "Dockerfile.adapter"}}},
		{Path: "api", Dockerfiles: []domain.Dockerfile{{Path: "Dockerfile"}}},
	}
	got := withoutPackageImages(inputs, pkg)
	want := []domain.Component{
		{Path: ".", ReleasePleaseType: "simple", Dockerfiles: []domain.Dockerfile{{Path: "Dockerfile"}}},
		{Path: "game", ReleasePleaseType: "simple", Dockerfiles: []domain.Dockerfile{{Path: "Dockerfile.adapter"}}},
		{Path: "api", ReleasePleaseType: "simple", Dockerfiles: []domain.Dockerfile{{Path: "Dockerfile"}}},
	}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("unexpected component images: %+v", got)
	}
}

func TestDisabledManifestCannotOverrideDetection(t *testing.T) {
	man := &manifest.Manifest{
		Components: []manifest.Component{{Path: "app", ReleaseType: "go"}, {Path: ".", ReleaseType: "simple"}},
		CI:         &manifest.CI{MiseTask: "ci"},
	}
	if manifestRootReleaseType(man, false) != "" || ciSpecFrom(man, false) != nil {
		t.Fatal("disabled manifest affected the profile")
	}
	if manifestRootReleaseType(nil, true) != "" || ciSpecFrom(nil, true) != nil {
		t.Fatal("absent manifest affected the profile")
	}
	if manifestRootReleaseType(man, true) != "simple" || ciSpecFrom(man, true).MiseTask != "ci" {
		t.Fatal("explicit root settings lost")
	}
	man.Components[1].ReleaseType = ""
	if manifestRootReleaseType(man, true) != "" {
		t.Fatal("nested component supplied a root release type")
	}
}
