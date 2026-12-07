package render

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strings"
	"testing"

	"github.com/serverkraken/reusable-workflows/internal/adapters/gomplate"
	"github.com/serverkraken/reusable-workflows/internal/domain"
)

// Diese Tests rendern die ECHTEN Vorlagen des Katalogs mit gomplate: ob der
// Aufrufer den vollen Tag schreibt und welche Rechte er gewaehrt, steht in der
// Vorlage und nirgends sonst. Ein Fake-Executor koennte beides nicht sehen.

func catalogRoot(t *testing.T) string {
	t.Helper()
	root, err := filepath.Abs(filepath.Join("..", "..", ".."))
	if err != nil {
		t.Fatal(err)
	}
	return root
}

func needGomplate(t *testing.T) {
	t.Helper()
	if _, err := exec.LookPath("gomplate"); err != nil {
		t.Skip("gomplate nicht installiert")
	}
}

func packageSpec(signing string) *domain.PackageSpec {
	spec := &domain.PackageSpec{
		Game:     "pakettest",
		Signing:  signing,
		Manifest: "package.yaml",
		Images: domain.PackageImages{
			Game:    domain.ImageSpec{Dockerfile: "images/game/Containerfile", Context: "images/game"},
			Adapter: domain.ImageSpec{Dockerfile: "images/adapter/Containerfile", Context: "."},
		},
	}
	if signing == "key" {
		spec.KeyFile = ".cosign/cosign.key.sops"
	}
	return spec
}

func packageProfile(spec *domain.PackageSpec, mutate func(*domain.Profile)) domain.Profile {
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
			Dockerfiles:       []domain.Dockerfile{},
		}},
		LegacyCI:  []domain.LegacyCI{},
		Topics:    []string{},
		Warnings:  []domain.Warning{},
		Workflows: &domain.WorkflowsSpec{Package: spec},
	}
	if mutate != nil {
		mutate(&p)
	}
	return p
}

// renderPackage rendert das Profil und liefert das Zielverzeichnis.
func renderPackage(t *testing.T, p domain.Profile, renderedAgainst string) (string, error) {
	t.Helper()
	needGomplate(t)
	target := t.TempDir()
	raw, err := json.Marshal(p)
	if err != nil {
		t.Fatal(err)
	}
	profilePath := filepath.Join(t.TempDir(), "profile.json")
	if err := os.WriteFile(profilePath, raw, 0o644); err != nil {
		t.Fatal(err)
	}
	err = (Service{Templates: gomplate.Adapter{}}).Render(context.Background(), Request{
		CatalogPath:     catalogRoot(t),
		TargetPath:      target,
		ProfileJSONPath: profilePath,
		PinVersion:      "v4",
		RenderedAgainst: renderedAgainst,
	})
	return target, err
}

func readRendered(t *testing.T, target, rel string) string {
	t.Helper()
	b, err := os.ReadFile(filepath.Join(target, filepath.FromSlash(rel)))
	if err != nil {
		t.Fatal(err)
	}
	return string(b)
}

const callerPath = ".github/workflows/package.yml"

func TestPackageCallerPinsTheFullCatalogTag(t *testing.T) {
	needGomplate(t)
	// Kein voller Tag: das SAN der Signatur truege den falschen Ref.
	for _, bad := range []string{"v4", "v4.40", "4.40.0", "main", "v4.40.0-rc1", "0123456789abcdef0123456789abcdef01234567", ""} {
		target, err := renderPackage(t, packageProfile(packageSpec("keyless"), nil), bad)
		if bad == "" {
			// Leer faellt auf den Pin zurueck, und der ist `v4`.
			if err == nil {
				t.Fatalf("rendered_against leer (Pin v4) wurde angenommen")
			}
			continue
		}
		if err == nil || !strings.Contains(err.Error(), "rendered_against") {
			t.Fatalf("rendered_against=%q: err=%v", bad, err)
		}
		if _, statErr := os.Stat(filepath.Join(target, callerPath)); statErr == nil {
			t.Fatalf("rendered_against=%q: package.yml trotz Fehler geschrieben", bad)
		}
	}

	target, err := renderPackage(t, packageProfile(packageSpec("keyless"), nil), "v4.40.0")
	if err != nil {
		t.Fatal(err)
	}
	got := readRendered(t, target, callerPath)
	want := "uses: serverkraken/reusable-workflows/.github/workflows/package.yml@v4.40.0\n"
	if !strings.Contains(got, want) {
		t.Fatalf("package.yml:\n%s", got)
	}
	for _, line := range strings.Split(got, "\n") {
		if strings.Contains(line, "uses:") && !strings.Contains(line, "@v4.40.0") {
			t.Fatalf("uses-Zeile ohne vollen Tag: %q", line)
		}
	}
	// Tags dieser Form, aber ohne Package-Eintrag, rendern weiterhin mit dem Major-Pin (kein Fehler).
	if _, err := renderPackage(t, packageProfile(nil, nil), "v4"); err != nil {
		t.Fatalf("Profil ohne workflows.package: %v", err)
	}
}

func TestPackageCallerKeylessGrantsIdTokenAndInheritsSecrets(t *testing.T) {
	target, err := renderPackage(t, packageProfile(packageSpec("keyless"), nil), "v4.40.0")
	if err != nil {
		t.Fatal(err)
	}
	got := readRendered(t, target, callerPath)
	for _, want := range []string{
		"name: package\n",
		"tags: ['v*.*.*']",
		"group: package-${{ github.ref }}",
		"cancel-in-progress: false",
		"      contents: read\n",
		"      packages: write\n",
		"      pull-requests: write\n",
		"      id-token: write\n",
		"    secrets: inherit\n",
		`      game: "pakettest"`,
		`      signing: "keyless"`,
		`      manifest: "package.yaml"`,
		`      game_dockerfile: "images/game/Containerfile"`,
		`      game_context: "images/game"`,
		`      adapter_dockerfile: "images/adapter/Containerfile"`,
		`      adapter_context: "."`,
		"SAN der Signatur",
	} {
		if !strings.Contains(got, want) {
			t.Errorf("fehlt %q", want)
		}
	}
	for _, unwanted := range []string{"key_file", "sops_age_key", "platforms:", "adapter_build_secret_repos"} {
		if strings.Contains(got, unwanted) {
			t.Errorf("unerwartet %q:\n%s", unwanted, got)
		}
	}
}

func TestPrivatePackageCallerGrantsNoIdToken(t *testing.T) {
	spec := packageSpec("key")
	spec.Platforms = "linux/amd64"
	spec.AdapterBuildSecretRepos = "arena"
	target, err := renderPackage(t, packageProfile(spec, nil), "v4.40.0")
	if err != nil {
		t.Fatal(err)
	}
	got := readRendered(t, target, callerPath)
	if strings.Contains(got, "id-token") {
		t.Fatalf("Schluesselmodus gewaehrt id-token (startup_failure im privaten Repo):\n%s", got)
	}
	for _, want := range []string{
		"      contents: read\n",
		"      packages: write\n",
		"      pull-requests: write\n",
		`      signing: "key"`,
		`      key_file: ".cosign/cosign.key.sops"`,
		`      platforms: "linux/amd64"`,
		`      adapter_build_secret_repos: "arena"`,
		"      release_please_app_client_id: ${{ secrets.RELEASE_PLEASE_APP_CLIENT_ID }}\n",
		"      release_please_app_private_key: ${{ secrets.RELEASE_PLEASE_APP_PRIVATE_KEY }}\n",
		"      sops_age_key: ${{ secrets.SOPS_AGE_KEY }}\n",
	} {
		if !strings.Contains(got, want) {
			t.Errorf("fehlt %q", want)
		}
	}
	if strings.Contains(got, "secrets: inherit") {
		t.Errorf("Schluesselmodus reicht alle Secrets durch")
	}
}

func TestPackageCallerQuotesManifestValues(t *testing.T) {
	spec := packageSpec("keyless")
	spec.Game = "true"
	spec.Images.Game.Context = "false"
	target, err := renderPackage(t, packageProfile(spec, nil), "v4.40.0")
	if err != nil {
		t.Fatal(err)
	}
	got := readRendered(t, target, callerPath)
	if !strings.Contains(got, `game: "true"`) || !strings.Contains(got, `game_context: "false"`) {
		t.Fatalf("Werte nicht als String gequotet:\n%s", got)
	}
}

func TestPackageManifestIsAReleasePleaseExtraFile(t *testing.T) {
	spec := packageSpec("keyless")
	spec.Manifest = "meta/package.yaml"
	target, err := renderPackage(t, packageProfile(spec, nil), "v4.40.0")
	if err != nil {
		t.Fatal(err)
	}
	var cfg struct {
		Packages map[string]struct {
			ReleaseType string `json:"release-type"`
			ExtraFiles  []struct {
				Type string `json:"type"`
				Path string `json:"path"`
			} `json:"extra-files"`
		} `json:"packages"`
	}
	if err := json.Unmarshal([]byte(readRendered(t, target, "release-please-config.json")), &cfg); err != nil {
		t.Fatal(err)
	}
	root := cfg.Packages["."]
	if root.ReleaseType != "simple" || len(root.ExtraFiles) != 1 ||
		root.ExtraFiles[0].Type != "generic" || root.ExtraFiles[0].Path != "meta/package.yaml" {
		t.Fatalf("root=%+v", root)
	}

	// Zusammen mit app_version: beide Eintraege, kein zweiter Schluessel.
	target, err = renderPackage(t, packageProfile(packageSpec("keyless"), func(p *domain.Profile) {
		p.Components[0].AppVersion = true
		p.Components[0].ReleaseSignals.ChartYAML = strPtr("Chart.yaml")
	}), "v4.40.0")
	if err != nil {
		t.Fatal(err)
	}
	raw := readRendered(t, target, "release-please-config.json")
	if strings.Count(raw, `"extra-files"`) != 1 {
		t.Fatalf("extra-files doppelt:\n%s", raw)
	}
	if err := json.Unmarshal([]byte(raw), &cfg); err != nil {
		t.Fatalf("ungueltiges JSON: %v\n%s", err, raw)
	}
	if got := cfg.Packages["."].ExtraFiles; len(got) != 2 {
		t.Fatalf("extra-files=%+v", got)
	}
}

func strPtr(s string) *string { return &s }

func TestPackageOnlyRepoRendersNoCleanup(t *testing.T) {
	target, err := renderPackage(t, packageProfile(packageSpec("keyless"), nil), "v4.40.0")
	if err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(filepath.Join(target, ".github/workflows/cleanup.yml")); err == nil {
		t.Fatal("cleanup.yml gerendert, obwohl kein Image uebrig bleibt")
	}
	var lock domain.OnboardLock
	if err := json.Unmarshal([]byte(readRendered(t, target, ".github/onboard.lock.json")), &lock); err != nil {
		t.Fatal(err)
	}
	if _, in := lock.Files[".github/workflows/cleanup.yml"]; in {
		t.Fatalf("cleanup.yml im Lock: %v", lock.Files)
	}
	if _, in := lock.Files[callerPath]; !in {
		t.Fatalf("package.yml fehlt im Lock: %v", lock.Files)
	}

	// Bleibt ein Image uebrig (fremdes Dockerfile im Wurzelverzeichnis), raeumt cleanup weiter auf.
	target, err = renderPackage(t, packageProfile(packageSpec("keyless"), func(p *domain.Profile) {
		p.Components[0].Dockerfiles = []domain.Dockerfile{{Path: "Dockerfile", ImageName: "$REPO", ImageNameSource: "derived", ReleaseEligible: true}}
	}), "v4.40.0")
	if err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(filepath.Join(target, ".github/workflows/cleanup.yml")); err != nil {
		t.Fatalf("cleanup.yml fehlt trotz Image: %v", err)
	}
}

func TestPackageLockHashesTheMaskedCaller(t *testing.T) {
	target, err := renderPackage(t, packageProfile(packageSpec("keyless"), nil), "v4.40.0")
	if err != nil {
		t.Fatal(err)
	}
	var lock domain.OnboardLock
	if err := json.Unmarshal([]byte(readRendered(t, target, ".github/onboard.lock.json")), &lock); err != nil {
		t.Fatal(err)
	}
	if lock.RenderedAgainst != "v4.40.0" {
		t.Fatalf("rendered_against=%q", lock.RenderedAgainst)
	}
	body := readRendered(t, target, callerPath)
	if !regexp.MustCompile(`package\.yml@v4\.40\.0`).MatchString(body) {
		t.Fatal("Aufrufer traegt den Tag nicht")
	}
	// Der Lock hasht die maskierte Fassung: ein von Renovate gehobener Tag
	// aendert den Hash nicht.
	raised := strings.Replace(body, "@v4.40.0", "@v4.41.0", 1)
	if got := "sha256:" + hashBytes(domain.MaskCatalogTag(callerPath, []byte(raised))); lock.Files[callerPath] != got {
		t.Fatalf("lock=%s masked=%s", lock.Files[callerPath], got)
	}
}

func hashBytes(b []byte) string {
	sum := sha256.Sum256(b)
	return hex.EncodeToString(sum[:])
}
