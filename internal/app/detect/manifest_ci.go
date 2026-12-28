package detect

import (
	"github.com/serverkraken/reusable-workflows/internal/domain"
	"github.com/serverkraken/reusable-workflows/internal/manifest"
)

// manifestRootReleaseType liefert den im Manifest fuer die Wurzelkomponente
// deklarierten release_type, sonst "".
//
// Nur die Wurzel, dieselbe Begruendung wie bei manifestRootLanguage: die
// Legacy-Ausgabe (`release_type=`) hat genau einen Wert fuer das ganze Repo.
func manifestRootReleaseType(man *manifest.Manifest, manifestComponents bool) string {
	if !manifestComponents || man == nil {
		return ""
	}
	for _, c := range man.Components {
		if c.Path == "." && c.ReleaseType != "" {
			return c.ReleaseType
		}
	}
	return ""
}

// ciSpecFrom uebersetzt den Block `ci` des Manifests ins Profil. Ohne Manifest
// oder ohne Block ist das Ergebnis nil, dann bleibt der Schluessel `ci` im
// Profil weg. Atoms wird kopiert und bleibt auch bei leerer Freigabe ein
// nicht-nil Slice, damit das Profil `"atoms":[]` statt `null` emittiert.
func ciSpecFrom(man *manifest.Manifest, hasManifest bool) *domain.CISpec {
	if !hasManifest || man == nil || man.CI == nil {
		return nil
	}
	spec := &domain.CISpec{
		Atoms:                    append([]string{}, man.CI.Atoms...),
		ImageScope:               man.CI.ImageScope,
		ImageLab:                 man.CI.ImageLab,
		IntegrationTask:          man.CI.IntegrationTask,
		MiseTask:                 man.CI.MiseTask,
		ToolsFromMise:            man.CI.ToolsFromMise,
		CargoWorkspace:           man.CI.CargoWorkspace,
		CargoLocked:              man.CI.CargoLocked,
		CargoIncludeDependencies: man.CI.CargoIncludeDependencies,
		CargoAllTargets:          man.CI.CargoAllTargets,
	}
	if th := man.CI.CoverageThreshold; th != nil {
		v := *th
		spec.CoverageThreshold = &v
	}
	return spec
}
