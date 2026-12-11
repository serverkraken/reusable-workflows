package detect

import "github.com/serverkraken/reusable-workflows/internal/manifest"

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
