package detect

import (
	"reflect"
	"strings"
	"testing"

	"github.com/serverkraken/reusable-workflows/internal/domain"
	"github.com/serverkraken/reusable-workflows/internal/manifest"
)

func TestIndividualImageOverrides(t *testing.T) {
	on, off := true, false
	original := domain.Dockerfile{
		Path: "Containerfile", Context: "api", BuildArgs: []string{"VERSION"},
		Platforms: "linux/amd64", Scanners: "vuln", Severity: "HIGH",
		UploadSARIF: &on, FailOnFindings: &on, ReleaseEligible: true,
	}
	cases := map[string]struct {
		override imageOverrides
		change   func(*domain.Dockerfile)
	}{
		"args": {imageOverrides{buildArgs: []string{"GIT_SHA"}}, func(d *domain.Dockerfile) {
			d.BuildArgs = []string{"GIT_SHA"}
		}},
		"context": {imageOverrides{context: "."}, func(d *domain.Dockerfile) { d.Context = "." }},
		"platforms": {imageOverrides{platforms: "linux/arm64"}, func(d *domain.Dockerfile) {
			d.Platforms = "linux/arm64"
		}},
		"scanners":   {imageOverrides{scanners: "secret"}, func(d *domain.Dockerfile) { d.Scanners = "secret" }},
		"severity":   {imageOverrides{severity: "CRITICAL"}, func(d *domain.Dockerfile) { d.Severity = "CRITICAL" }},
		"sarif":      {imageOverrides{uploadSARIF: &off}, func(d *domain.Dockerfile) { d.UploadSARIF = &off }},
		"gate":       {imageOverrides{failOnFindings: &off}, func(d *domain.Dockerfile) { d.FailOnFindings = &off }},
		"release":    {imageOverrides{release: &off}, func(d *domain.Dockerfile) { d.ReleaseEligible = false }},
		"absent":     {},
		"empty args": {override: imageOverrides{buildArgs: []string{}}},
	}
	for name, tc := range cases {
		t.Run(name, func(t *testing.T) {
			if tc.override.set() != (tc.change != nil) {
				t.Fatal("incorrect shorthand detection")
			}
			got, want := original, original
			if tc.change != nil {
				tc.change(&want)
			}
			applyDockerfileSpec(&got, tc.override)
			if !reflect.DeepEqual(got, want) {
				t.Fatalf("got %+v, want %+v", got, want)
			}
		})
	}
}

func TestOnlyPythonAcceptsComponentTestSettings(t *testing.T) {
	zero := 0
	for name, spec := range map[string]manifest.Component{
		"source":    {CoverageSource: "src"},
		"threshold": {CoverageThreshold: &zero},
		"timeout":   {TestTimeoutMinutes: 7},
	} {
		t.Run(name, func(t *testing.T) {
			repo := t.TempDir()
			spec.Path, spec.Language = ".", "go"
			read := func() ([]domain.Component, error) {
				return componentsFromManifest(repo, &manifest.Manifest{Components: []manifest.Component{spec}}, &fsErrors{})
			}
			if _, err := read(); err == nil || !strings.Contains(err.Error(), "require Python") {
				t.Fatalf("expected Python-only setting to fail, got %v", err)
			}
			spec.Language = "python"
			got, err := read()
			if err != nil || len(got) != 1 || got[0].CoverageSource != spec.CoverageSource ||
				!reflect.DeepEqual(got[0].CoverageThreshold, spec.CoverageThreshold) ||
				got[0].TestTimeoutMinutes != spec.TestTimeoutMinutes {
				t.Fatalf("Python settings lost: %+v, %v", got, err)
			}
		})
	}
}
