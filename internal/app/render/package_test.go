package render

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/serverkraken/reusable-workflows/internal/domain"
)

// Diese Tests laufen mit einem gefaelschten Vorlagen-Executor, also ohne
// gomplate, und damit auch dort, wo kein gomplate installiert ist. Was die
// Vorlagen selbst ausgeben (Rechte, Secrets, extra-files, Quoting), pruefen die
// bats-Tests in tests/shell/onboard-package.bats gegen das echte gomplate.

const callerPath = domain.PackageCallerPath

func packageSpec() *domain.PackageSpec {
	return &domain.PackageSpec{
		Game:     "pakettest",
		Signing:  "keyless",
		Manifest: "package.yaml",
		Images: domain.PackageImages{
			Game:    domain.ImageSpec{Dockerfile: "images/game/Containerfile", Context: "images/game"},
			Adapter: domain.ImageSpec{Dockerfile: "images/adapter/Containerfile", Context: "."},
		},
	}
}

func packageProfile(spec *domain.PackageSpec, dockerfiles []domain.Dockerfile) domain.Profile {
	if dockerfiles == nil {
		dockerfiles = []domain.Dockerfile{}
	}
	p := domain.Profile{
		SchemaVersion:  1,
		TargetRepo:     "serverkraken/arena-pakettest",
		DefaultBranch:  "main",
		CurrentVersion: "0.0.0",
		Components: []domain.Component{{
			Path:              ".",
			Languages:         []string{},
			PrimaryLanguage:   "generic",
			ReleasePleaseType: "simple",
			Role:              "library",
			Dockerfiles:       dockerfiles,
		}},
		LegacyCI: []domain.LegacyCI{},
		Topics:   []string{},
		Warnings: []domain.Warning{},
	}
	if spec != nil {
		p.Workflows = &domain.WorkflowsSpec{Package: spec}
	}
	return p
}

type packageRun struct {
	target    string
	templates *fakeTemplates
}

func renderPackage(t *testing.T, p domain.Profile, pin, renderedAgainst string, content map[string]string) (packageRun, error) {
	t.Helper()
	catalog := renderCatalog(t, append(allTemplateFiles(), "skeletons/package.yml.tmpl")...)
	raw, err := json.Marshal(p)
	if err != nil {
		t.Fatal(err)
	}
	target := t.TempDir()
	profilePath := writeProfile(t, t.TempDir(), string(raw))
	templates := &fakeTemplates{content: content}
	err = (Service{Templates: templates}).Render(context.Background(), Request{
		CatalogPath:     catalog,
		TargetPath:      target,
		ProfileJSONPath: profilePath,
		PinVersion:      pin,
		RenderedAgainst: renderedAgainst,
	})
	return packageRun{target: target, templates: templates}, err
}

func callerBody(tag string) string {
	return "name: package\njobs:\n  package:\n    uses: serverkraken/reusable-workflows/.github/workflows/package.yml@" + tag + "\n    secrets: inherit\n"
}

func called(templates *fakeTemplates, base string) bool {
	for _, c := range templates.calls {
		if strings.HasSuffix(c.template, "/"+base) {
			return true
		}
	}
	return false
}

func TestPackageCallerPinsTheFullCatalogTag(t *testing.T) {
	// Kein voller Tag: das SAN der Signatur truege den falschen Ref. Der Fehler
	// kommt, bevor eine einzige Vorlage laeuft.
	for _, bad := range []string{"v5", "v5.0", "5.0.0", "main", "v5.0.0-rc1", "0123456789abcdef0123456789abcdef01234567", "v5.0.0 ", ""} {
		run, err := renderPackage(t, packageProfile(packageSpec(), nil), "v5", bad, nil)
		if err == nil || !strings.Contains(err.Error(), "rendered_against") {
			t.Fatalf("rendered_against=%q: err=%v", bad, err)
		}
		if len(run.templates.calls) != 0 {
			t.Fatalf("rendered_against=%q: Vorlagen liefen trotz Fehler: %v", bad, run.templates.calls)
		}
		if _, statErr := os.Stat(filepath.Join(run.target, callerPath)); statErr == nil {
			t.Fatalf("rendered_against=%q: package.yml trotz Fehler geschrieben", bad)
		}
	}

	run, err := renderPackage(t, packageProfile(packageSpec(), nil), "v5", "v5.0.0", nil)
	if err != nil {
		t.Fatal(err)
	}
	if !called(run.templates, "package.yml.tmpl") {
		t.Fatalf("package.yml.tmpl wurde nicht gerendert: %v", run.templates.calls)
	}
	// Der volle Tag erreicht die Vorlage ueber den Kontext.
	var ctx struct {
		Pin             string `json:"pin"`
		RenderedAgainst string `json:"rendered_against"`
	}
	for i, c := range run.templates.calls {
		if strings.HasSuffix(c.template, "/package.yml.tmpl") {
			if err := json.Unmarshal(run.templates.contexts[i], &ctx); err != nil {
				t.Fatal(err)
			}
		}
	}
	if ctx.Pin != "v5" || ctx.RenderedAgainst != "v5.0.0" {
		t.Fatalf("Kontext: %+v", ctx)
	}

	// Ohne workflows.package gilt die Pruefung nicht: ein Major-Tag rendert wie bisher.
	if _, err := renderPackage(t, packageProfile(nil, nil), "v5", "v5", nil); err != nil {
		t.Fatalf("Profil ohne workflows.package: %v", err)
	}
}

func TestPackageCallerTagMustBelongToThePinnedMajor(t *testing.T) {
	// Pin v5, Tag aus v4: ein Aufrufer auf einen Tag, der den Workflow nicht kennt.
	run, err := renderPackage(t, packageProfile(packageSpec(), nil), "v5", "v4.14.0", nil)
	if err == nil || !strings.Contains(err.Error(), "pinned major v5") {
		t.Fatalf("err=%v", err)
	}
	if len(run.templates.calls) != 0 {
		t.Fatalf("Vorlagen liefen trotz Fehler: %v", run.templates.calls)
	}
	if _, err := renderPackage(t, packageProfile(packageSpec(), nil), "v5", "v5.3.1", nil); err != nil {
		t.Fatalf("passender Major: %v", err)
	}
	// Ist der Pin kein Major-Tag, gilt nur die Formpruefung.
	if _, err := renderPackage(t, packageProfile(packageSpec(), nil), "v5.0.0", "v4.14.0", nil); err != nil {
		t.Fatalf("Pin ohne Major-Form: %v", err)
	}
	if _, err := renderPackage(t, packageProfile(packageSpec(), nil), "latest", "v5.0.0", nil); err != nil {
		t.Fatalf("Pin ohne Major-Form: %v", err)
	}
}

func TestPackageOnlyRepoRendersNoCleanup(t *testing.T) {
	run, err := renderPackage(t, packageProfile(packageSpec(), nil), "v5", "v5.0.0", nil)
	if err != nil {
		t.Fatal(err)
	}
	if called(run.templates, "cleanup.yml.tmpl") {
		t.Fatal("cleanup.yml gerendert, obwohl kein Image uebrig bleibt")
	}
	if _, err := os.Stat(filepath.Join(run.target, ".github/workflows/cleanup.yml")); err == nil {
		t.Fatal("cleanup.yml liegt im Ziel")
	}
	lock := readLock(t, run.target)
	if _, in := lock.Files[".github/workflows/cleanup.yml"]; in {
		t.Fatalf("cleanup.yml im Lock: %v", lock.Files)
	}
	if _, in := lock.Files[callerPath]; !in {
		t.Fatalf("package.yml fehlt im Lock: %v", lock.Files)
	}

	// Bleibt ein Image uebrig (fremdes Dockerfile im Wurzelverzeichnis), raeumt cleanup weiter auf.
	run, err = renderPackage(t, packageProfile(packageSpec(), []domain.Dockerfile{{Path: "Dockerfile", ImageName: "$REPO", ImageNameSource: "derived", ReleaseEligible: true}}), "v5", "v5.0.0", nil)
	if err != nil {
		t.Fatal(err)
	}
	if !called(run.templates, "cleanup.yml.tmpl") {
		t.Fatal("cleanup.yml fehlt trotz Image")
	}
	if _, in := readLock(t, run.target).Files[".github/workflows/cleanup.yml"]; !in {
		t.Fatal("cleanup.yml fehlt im Lock")
	}
}

func TestPackageLockHashesTheMaskedCaller(t *testing.T) {
	body := callerBody("v5.0.0")
	run, err := renderPackage(t, packageProfile(packageSpec(), nil), "v5", "v5.0.0", map[string]string{"package.yml.tmpl": body})
	if err != nil {
		t.Fatal(err)
	}
	lock := readLock(t, run.target)
	if lock.RenderedAgainst != "v5.0.0" {
		t.Fatalf("rendered_against=%q", lock.RenderedAgainst)
	}
	// Der Lock hasht die maskierte Fassung: ein von Renovate gehobener Tag
	// aendert den Hash nicht, jede andere Aenderung schon.
	hash := func(s string) string {
		sum := sha256.Sum256(domain.MaskCatalogTag(callerPath, []byte(s)))
		return "sha256:" + hex.EncodeToString(sum[:])
	}
	if got := lock.Files[callerPath]; got != hash(callerBody("v5.1.0")) {
		t.Fatalf("lock=%s", got)
	}
	if lock.Files[callerPath] == hash(callerBody("v5.0.0")+"# anders\n") {
		t.Fatal("Hash ignoriert eine Aenderung ausserhalb des Tags")
	}
}
