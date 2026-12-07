package detect

import (
	"context"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func detectRepo(t *testing.T, repo string) (Result, error) {
	t.Helper()
	return (Service{}).Detect(context.Background(), Request{RepoPath: repo})
}

func TestPackageRepoIsOneRootComponent(t *testing.T) {
	// Zwei Containerfiles in Unterverzeichnissen: ohne workflows.package machte
	// die Erkennung daraus zwei Komponenten mit je einem Image.
	res := detectFixture(t, "arena-package")
	p := res.Profile
	if len(p.Components) != 1 || p.Monorepo {
		t.Fatalf("components=%+v monorepo=%v", p.Components, p.Monorepo)
	}
	c := p.Components[0]
	if c.Path != "." || c.ReleasePleaseType != "simple" {
		t.Fatalf("component=%+v", c)
	}
	if len(c.Dockerfiles) != 0 {
		t.Fatalf("Paket-Dockerfiles gehoeren nicht in die Komponente: %+v", c.Dockerfiles)
	}
	pkg := p.Workflows.Package
	if pkg == nil || pkg.Game != "pakettest" || pkg.Signing != "keyless" || pkg.Manifest != "package.yaml" ||
		pkg.Platforms != "linux/amd64,linux/arm64" ||
		pkg.Images.Game.Dockerfile != "images/game/Containerfile" || pkg.Images.Game.Context != "images/game" ||
		pkg.Images.Adapter.Dockerfile != "images/adapter/Containerfile" || pkg.Images.Adapter.Context != "." {
		t.Fatalf("package=%+v", pkg)
	}
	if res.Legacy.ReleaseType != "simple" {
		t.Fatalf("legacy=%+v", res.Legacy)
	}
}

func TestPackageRepoWithoutPackageStillSplitsByDockerfile(t *testing.T) {
	// Gegenprobe: dieselbe Dateiaufteilung ohne das Manifest ergibt mehrere
	// Komponenten. Sonst bewiese der Test oben nichts.
	repo := t.TempDir()
	writeFiles(t, repo, map[string]string{
		"images/game/Containerfile":    "FROM scratch\n",
		"images/adapter/Containerfile": "FROM scratch\n",
	})
	res, err := detectRepo(t, repo)
	if err != nil {
		t.Fatal(err)
	}
	if len(res.Profile.Components) != 2 {
		t.Fatalf("components=%+v", res.Profile.Components)
	}
}

func TestPackageDockerfileAtTheRootLeavesTheComponentInventory(t *testing.T) {
	repo := t.TempDir()
	writeFiles(t, repo, map[string]string{
		".github/onboard.yml": `schema: 1
components:
  - path: .
    language: go
workflows:
  package:
    game: pakettest
    signing: key
    key_file: .cosign/cosign.key.sops
    images:
      game:
        dockerfile: Containerfile
      adapter:
        dockerfile: adapter/Containerfile
`,
		"go.mod":                  "module example.com/g\n\ngo 1.25\n",
		"Containerfile":           "FROM scratch\n",
		"Dockerfile":              "FROM scratch\n",
		"adapter/Containerfile":   "FROM scratch\n",
		"package.yaml":            "identity: {}\n",
		".cosign/cosign.key.sops": "{}\n",
	})
	res, err := detectRepo(t, repo)
	if err != nil {
		t.Fatal(err)
	}
	c := res.Profile.Components
	if len(c) != 1 || c[0].Path != "." || c[0].ReleasePleaseType != "simple" || c[0].PrimaryLanguage != "go" {
		t.Fatalf("components=%+v", c)
	}
	// Das Paket-Containerfile ist weg, ein fremdes Dockerfile im Wurzelverzeichnis bleibt.
	if len(c[0].Dockerfiles) != 1 || c[0].Dockerfiles[0].Path != "Dockerfile" {
		t.Fatalf("dockerfiles=%+v", c[0].Dockerfiles)
	}
	if got := res.Profile.Workflows.Package.KeyFile; got != ".cosign/cosign.key.sops" {
		t.Fatalf("key_file=%q", got)
	}
}

func TestPackageIsNeverClassifiedAsGitOps(t *testing.T) {
	repo := t.TempDir()
	writeFiles(t, repo, map[string]string{
		".github/onboard.yml": `schema: 1
workflows:
  package:
    game: pakettest
    signing: keyless
    images:
      game:
        dockerfile: g/Containerfile
      adapter:
        dockerfile: a/Containerfile
`,
		"g/Containerfile": "FROM scratch\n",
		"a/Containerfile": "FROM scratch\n",
	})
	if err := os.MkdirAll(filepath.Join(repo, "kubernetes", "apps"), 0o755); err != nil {
		t.Fatal(err)
	}
	writeFiles(t, repo, map[string]string{".sops.yaml": "creation_rules: []\n", "makejinja.toml": "\n"})
	res, err := detectRepo(t, repo)
	if err != nil {
		t.Fatal(err)
	}
	if res.Profile.GitOps != nil || res.Profile.Components[0].Role == "gitops" {
		t.Fatalf("profile=%+v", res.Profile)
	}
}

func TestPackageDetectionRejectsAnInvalidManifest(t *testing.T) {
	repo := t.TempDir()
	writeFiles(t, repo, map[string]string{
		".github/onboard.yml": "schema: 1\nworkflows:\n  package:\n    signing: keyless\n",
	})
	if _, err := detectRepo(t, repo); err == nil || !strings.Contains(err.Error(), "`game` is required") {
		t.Fatalf("err=%v", err)
	}
}

const packageKeyManifest = `schema: 1
workflows:
  package:
    game: pakettest
    signing: key
    key_file: .cosign/cosign.key.sops
    images:
      game:
        dockerfile: images/game/Containerfile
      adapter:
        dockerfile: images/adapter/Containerfile
`

func declaredMissingPaths(t *testing.T, repo string) []string {
	t.Helper()
	res, err := detectRepo(t, repo)
	if err != nil {
		t.Fatal(err)
	}
	var paths []string
	for _, w := range res.Profile.Warnings {
		if w.Code == "declared_file_missing" {
			if !strings.Contains(w.Message, "workflows.package") {
				t.Fatalf("Warnung nennt das Feld nicht: %+v", w)
			}
			paths = append(paths, w.Path)
		}
	}
	return paths
}

// Ein fehlendes Paket-Manifest, Containerfile oder key_file faellt sonst erst im
// Release-Lauf von package.yml auf, im Repo des Adopters.
func TestPackageDeclaredButMissingFilesAreReported(t *testing.T) {
	repo := t.TempDir()
	writeFiles(t, repo, map[string]string{".github/onboard.yml": packageKeyManifest})
	got := strings.Join(declaredMissingPaths(t, repo), " ")
	want := "package.yaml images/game/Containerfile images/adapter/Containerfile .cosign/cosign.key.sops"
	if got != want {
		t.Fatalf("erwartet %q, bekommen %q", want, got)
	}
}

func TestPackageDeclaredFilesThatExistAreSilent(t *testing.T) {
	repo := t.TempDir()
	writeFiles(t, repo, map[string]string{
		".github/onboard.yml":          packageKeyManifest,
		"package.yaml":                 "identity: {}\n",
		"images/game/Containerfile":    "FROM scratch\n",
		"images/adapter/Containerfile": "FROM scratch\n",
		".cosign/cosign.key.sops":      "{}\n",
	})
	if got := declaredMissingPaths(t, repo); len(got) != 0 {
		t.Fatalf("vorhandene Dateien duerfen nicht gemeldet werden: %v", got)
	}
}

func TestPackageKeylessNeedsNoKeyFile(t *testing.T) {
	repo := t.TempDir()
	keyless := strings.Replace(strings.Replace(packageKeyManifest, "signing: key\n", "signing: keyless\n", 1),
		"    key_file: .cosign/cosign.key.sops\n", "", 1)
	writeFiles(t, repo, map[string]string{
		".github/onboard.yml":          keyless,
		"package.yaml":                 "identity: {}\n",
		"images/game/Containerfile":    "FROM scratch\n",
		"images/adapter/Containerfile": "FROM scratch\n",
	})
	if got := declaredMissingPaths(t, repo); len(got) != 0 {
		t.Fatalf("keyless verlangt kein key_file: %v", got)
	}
}
