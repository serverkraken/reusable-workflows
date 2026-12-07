// Package gorender exposes the in-process render service behind the
// ports.TemplateRenderer interface.
//
// Why this exists: drift used to render by shelling out to
// scripts/onboard-render.sh (through an adapter since removed).
// That Bash engine emits SIX files;
// the Go renderer emits SEVEN — it also writes `.github/workflows/e2e.yml`.
// Combined with staleFiles skipping any lock entry the renderer did not
// produce, E2E drift was structurally invisible: the comparison never looked
// at that file, and drift reported `clean` regardless of what the adopter had
// on disk.
//
// The onboarding workflow already defaults to the Go path (`use_go_cli: true`),
// so rendering through it here makes drift compare against what adopters
// actually receive rather than against a narrower Bash approximation.
package gorender

import (
	"context"

	renderapp "github.com/serverkraken/reusable-workflows/internal/app/render"
	"github.com/serverkraken/reusable-workflows/internal/ports"
)

// Adapter satisfies ports.TemplateRenderer using the in-process render service.
type Adapter struct {
	Templates ports.TemplateExecutor
}

// Render writes the full plan into targetPath.
//
// renderedAgainst is the catalog tag the adopter's lock recorded. Most
// templates only need the pin, but the package caller pins the FULL tag, so
// drift must render with the same value the adopter was onboarded with. Empty
// falls back to the pin, as everywhere else.
func (a Adapter) Render(ctx context.Context, catalogPath, targetPath, profilePath, pinVersion, renderedAgainst string) error {
	return (renderapp.Service{Templates: a.Templates}).Render(ctx, renderapp.Request{
		CatalogPath:     catalogPath,
		TargetPath:      targetPath,
		ProfileJSONPath: profilePath,
		PinVersion:      pinVersion,
		RenderedAgainst: renderedAgainst,
	})
}
