package drift

import (
	"context"
	"encoding/json"
	"path/filepath"
	"reflect"
	"strings"
	"testing"

	"github.com/serverkraken/reusable-workflows/internal/domain"
)

const packageCaller = ".github/workflows/package.yml"

func callerAt(tag, permissions string) string {
	return "name: package\njobs:\n  package:\n    uses: serverkraken/reusable-workflows/.github/workflows/package.yml@" + tag +
		"\n    permissions:\n" + permissions + "    secrets: inherit\n"
}

const callerPermissions = "      contents: read\n      packages: write\n      id-token: write\n"

// packageRepo legt einen Adopter an, dessen Lock `rendered_against` nennt und
// dessen package.yml im Lock maskiert gehasht ist (so schreibt es der Renderer).
func packageRepo(t *testing.T, renderedAgainst, onDisk string) string {
	t.Helper()
	repo := t.TempDir()
	files := map[string]string{}
	for p, c := range renderedFixtureFiles() {
		writeFile(t, filepath.Join(repo, filepath.FromSlash(p)), c)
		files[p] = "sha256:" + hashString(c)
	}
	writeFile(t, filepath.Join(repo, packageCaller), onDisk)
	files[packageCaller] = "sha256:" + hashString(string(domain.MaskCatalogTag(packageCaller, []byte(callerAt(renderedAgainst, callerPermissions)))))
	lock := domain.OnboardLock{SchemaVersion: 1, CatalogVersion: "v4", RenderedAgainst: renderedAgainst, Files: files}
	raw, err := json.Marshal(lock)
	if err != nil {
		t.Fatal(err)
	}
	writeFile(t, filepath.Join(repo, lockPath), string(raw))
	return repo
}

func driftPackage(t *testing.T, repo, rendered string) (domain.DriftResult, *fakeRenderer) {
	t.Helper()
	files := renderedFixtureFiles()
	files[packageCaller] = rendered
	renderer := &fakeRenderer{files: files}
	res, err := (Service{Detector: &fakeDetector{profile: []byte(`{"schema_version":1}`)}, Renderer: renderer}).Drift(
		context.Background(), Request{TargetPath: repo, CatalogPath: t.TempDir(), CurrentVersion: "v4"})
	if err != nil {
		t.Fatal(err)
	}
	return res, renderer
}

func TestDriftIgnoresTheCatalogTagInPackageCaller(t *testing.T) {
	// Renovate hat die Zeile auf den naechsten vollen Tag gehoben.
	repo := packageRepo(t, "v4.40.0", callerAt("v4.41.0", callerPermissions))
	res, renderer := driftPackage(t, repo, callerAt("v4.40.0", callerPermissions))
	if res.Status != domain.DriftClean || len(res.Modified) != 0 || res.RenderError != "" {
		t.Fatalf("res=%+v", res)
	}
	// Drift rendert mit dem Tag aus dem Lock, nicht mit dem Major-Pin: sonst
	// scheiterte das Rendern am Pflicht-Tag des Aufrufers.
	if renderer.pin != "v4" || renderer.against != "v4.40.0" {
		t.Fatalf("pin=%q against=%q", renderer.pin, renderer.against)
	}
}

func TestDriftStillSeesOtherChangesInPackageCaller(t *testing.T) {
	// Dieselbe Datei, Tag gehoben UND Rechte geaendert: die Maske trifft nur den Tag.
	changed := callerAt("v4.41.0", callerPermissions+"      actions: write\n")
	repo := packageRepo(t, "v4.40.0", changed)
	res, _ := driftPackage(t, repo, callerAt("v4.40.0", callerPermissions))
	if res.Status != domain.DriftModified || !reflect.DeepEqual(res.Modified, []string{packageCaller}) {
		t.Fatalf("res=%+v", res)
	}

	// Auch ein Tag, der kein voller Tag mehr ist, bleibt sichtbar.
	repo = packageRepo(t, "v4.40.0", callerAt("v4", callerPermissions))
	res, _ = driftPackage(t, repo, callerAt("v4.40.0", callerPermissions))
	if res.Status != domain.DriftModified {
		t.Fatalf("Major-Tag unbemerkt: %+v", res)
	}
}

func TestDriftPackageCallerStaleAgainstTheCatalogTemplate(t *testing.T) {
	// Der Adopter ist lock-sauber (nur der Tag wich ab), der Katalog rendert die
	// Vorlage aber inzwischen anders: stale-lock, nicht clean.
	repo := packageRepo(t, "v4.40.0", callerAt("v4.41.0", callerPermissions))
	res, _ := driftPackage(t, repo, callerAt("v4.40.0", callerPermissions+"      attestations: write\n"))
	if res.Status != domain.DriftStaleLock || !reflect.DeepEqual(res.Modified, []string{packageCaller}) {
		t.Fatalf("res=%+v", res)
	}
}

func TestDriftMasksNoOtherFile(t *testing.T) {
	// release.yml traegt dieselbe Zeile, wird aber nicht maskiert.
	line := "uses: serverkraken/reusable-workflows/.github/workflows/package.yml@v4.40.0\n"
	repo := packageRepo(t, "v4.40.0", callerAt("v4.40.0", callerPermissions))
	writeFile(t, filepath.Join(repo, ".github/workflows/ci.yml"), strings.Replace(line, "v4.40.0", "v4.41.0", 1))
	lockFile := filepath.Join(repo, lockPath)
	lock, err := readLock(lockFile)
	if err != nil {
		t.Fatal(err)
	}
	lock.Files[".github/workflows/ci.yml"] = "sha256:" + hashString(line)
	raw, _ := json.Marshal(lock)
	writeFile(t, lockFile, string(raw))
	res, _ := driftPackage(t, repo, callerAt("v4.40.0", callerPermissions))
	if res.Status != domain.DriftModified || !reflect.DeepEqual(res.Modified, []string{".github/workflows/ci.yml"}) {
		t.Fatalf("res=%+v", res)
	}
}
