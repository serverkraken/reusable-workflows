package detect

import (
	"slices"
	"testing"

	"github.com/serverkraken/reusable-workflows/internal/domain"
	"github.com/serverkraken/reusable-workflows/internal/manifest"
	"github.com/serverkraken/reusable-workflows/internal/ports"
)

func TestChartAndComponentTagsDoNotSeedEachOther(t *testing.T) {
	repo := t.TempDir()
	writeFiles(t, repo, map[string]string{
		manifest.FileName: `schema: 1
components:
  - path: charts/web
    type: helm
release:
  chart_pins:
    values: charts/web/values.yaml
`,
		"charts/web/Chart.yaml":  "apiVersion: v2\nname: web\nversion: 1.2.3\n",
		"charts/web/values.yaml": "images: {}\n",
	})
	svc := Service{GitHub: ports.StaticGitHubMetadata{Version: "web-v9.9.9", Tags: []string{"web-v9.9.9"}}}
	res, err := svc.Detect(t.Context(), Request{RepoPath: repo, TargetRepo: "acme/ui"})
	if err != nil {
		t.Fatal(err)
	}
	p := res.Profile
	if p.CurrentVersion != "0.0.0" || len(p.Components) != 1 || p.Components[0].Version != "1.2.3" ||
		!slices.Equal(p.Components[0].Languages, []string{"helm"}) {
		t.Fatalf("current %q, components %+v", p.CurrentVersion, p.Components)
	}
	if p.Release == nil || p.Release.ChartPins == nil || p.Release.ChartPins.Values != "charts/web/values.yaml" ||
		p.Release.ChartPins.Key != "images.{name}.tag" {
		t.Fatalf("chart pin configuration lost: %+v", p.Release)
	}
}

func TestSharedBuildContextUsesTheComponentDefault(t *testing.T) {
	images := []domain.Dockerfile{{}, {Context: "api"}}
	if got, agree := sharedContext("api", images); !agree || got != "api" {
		t.Fatalf("default context must resolve to api, got %q (%t)", got, agree)
	}
	images[1].Context = "."
	if got, agree := sharedContext("api", images); agree {
		t.Fatalf("repository root and api collapsed into %q", got)
	}
}

func TestWorkspaceUsesOnlyDeclaredDirectoriesInsideCheckout(t *testing.T) {
	repo := t.TempDir()
	writeFiles(t, repo, map[string]string{
		"go.work":    "go 1.25\nuse (\n  ./api\n\n  \"./worker\"\n)\nuse ./tools\nuse ..\nuse ./notes\n",
		"api/go.mod": "", "worker/go.mod": "", "tools/go.mod": "", "notes": "",
	})
	if got := explicitMonorepoPaths(repo); !slices.Equal(got, []string{"api", "worker", "tools"}) {
		t.Fatalf("go.work selected %v", got)
	}
}

func TestOrdinaryRustPackageDoesNotHidePNPMWorkspace(t *testing.T) {
	repo := t.TempDir()
	writeFiles(t, repo, map[string]string{
		"Cargo.toml":            "[package]\nname = 'tool'\n",
		"pnpm-workspace.yaml":   "packages: [\n  'apps/*',\n  'libs/*'\n]\n",
		"apps/web/package.json": "", "libs/ui/package.json": "",
	})
	if got := explicitMonorepoPaths(repo); !slices.Equal(got, []string{"apps/web", "libs/ui"}) {
		t.Fatalf("pnpm workspace selected %v", got)
	}
	// A truncated sequence must never read past the final line.
	if got := expandPNPM(repo, "packages: ["); len(got) != 0 {
		t.Fatalf("empty workspace selected %v", got)
	}
}

func TestFallbackDiscoveryExcludesRootAndDeepFixtures(t *testing.T) {
	repo := t.TempDir()
	writeFiles(t, repo, map[string]string{
		"go.mod": "", "Dockerfile": "",
		"api/go.mod": "", "api/Containerfile": "",
		"apps/web/admin/pyproject.toml": "", "apps/web/admin/Dockerfile": "",
		"apps/web/admin/fixture/go.mod": "", "apps/web/admin/fixture/Dockerfile": "",
	})
	want := []string{"api", "apps/web/admin"}
	for name, discover := range map[string]func(string, *fsErrors) []string{
		"markers": fallbackMarkerPaths, "dockerfiles": fallbackDockerfilePaths,
	} {
		if got := discover(repo, nil); !slices.Equal(got, want) {
			t.Errorf("%s selected %v, want %v", name, got, want)
		}
	}
}

func TestNestedReleasePathsAreRepositoryRelative(t *testing.T) {
	repo := t.TempDir()
	const chart = "apps/ui/deploy/helm/prod/site/Chart.yaml"
	const config = "apps/ui/.goreleaser.yaml"
	writeFiles(t, repo, map[string]string{
		config: "", chart: "", "apps/ui/Chart.yaml": "", "apps/ui/chart/Chart.yaml": "",
		"apps/ui/a/b/c/d/e/Chart.yaml": "", "apps/ui/a/b/values.yaml": "",
	})
	got := releaseSignals(repo, "apps/ui")
	if got.GoReleaserConfig == nil || *got.GoReleaserConfig != config || got.ChartYAML == nil || *got.ChartYAML != chart {
		t.Fatalf("release paths must resolve to %q and %q, got %+v", config, chart, got)
	}
}

func TestPartialGitOpsSignalsDoNotTriggerClusterChecks(t *testing.T) {
	repo := t.TempDir()
	writeFiles(t, repo, map[string]string{"makejinja.toml": "", "kubernetes/apps/values.yaml": ""})
	if detectGitOpsKubernetes(repo) {
		t.Fatal("enabled GitOps without .sops.yaml")
	}
	writeFiles(t, repo, map[string]string{".sops.yaml": ""})
	if !detectGitOpsKubernetes(repo) {
		t.Fatal("complete GitOps checkout missed")
	}
}

func TestLanguageAndReleaseTypeOnlyComeFromEnabledRoot(t *testing.T) {
	m := &manifest.Manifest{Components: []manifest.Component{
		{Path: "api", Language: "python", ReleaseType: "python"},
		{Path: ".", Language: "go", ReleaseType: "simple"},
	}}
	if manifestRootLanguage(m, true) != "go" || manifestRootReleaseType(m, true) != "simple" {
		t.Fatal("a nested component overrode the root")
	}
	if manifestRootLanguage(m, false) != "" || manifestRootReleaseType(m, false) != "" {
		t.Fatal("disabled manifest components affected detection")
	}
}

func TestCLISignalsRequireEntryPoints(t *testing.T) {
	repo := t.TempDir()
	writeFiles(t, repo, map[string]string{"cmd/tools/helper.go": "", "cmd/main.go/README": ""})
	if hasMainUnderCmd(repo, nil) {
		t.Fatal("a helper or directory was mistaken for a Go entry point")
	}
	for _, section := range []string{"project.scripts", "tool.poetry.scripts"} {
		writeFiles(t, repo, map[string]string{"pyproject.toml": "[" + section + "]\ntool = 'app:main'\n"})
		if !hasPythonScripts(repo) {
			t.Errorf("missing Python entry point for %s", section)
		}
	}
}
