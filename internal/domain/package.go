package domain

import "regexp"

// PackageCallerPath ist der Aufrufer, den workflows.package rendert. Der
// Dateiname ist fest: das SAN der Signatur nennt `package.yml` (Kern-ADR-0123).
const PackageCallerPath = ".github/workflows/package.yml"

// catalogTagLine trifft genau die `uses:`-Zeile des Katalog-Workflows
// package.yml mit vollem Tag, nichts sonst: weder einen anderen Workflow noch
// ein fremdes Repo noch einen Major-Tag oder eine SHA.
var catalogTagLine = regexp.MustCompile(
	`(?m)^([ \t]*uses:[ \t]*serverkraken/reusable-workflows/\.github/workflows/package\.yml)@v\d+\.\d+\.\d+([ \t]*)$`)

// MaskCatalogTag ersetzt in der Datei package.yml den Katalog-Tag durch
// `vX.Y.Z`, damit der Drift-Vergleich ihn ignoriert (Entscheidung 9): Renovate
// hebt die Zeile auf den naechsten vollen Tag, und das ist kein Drift. Jede
// andere Datei und jede andere Zeile bleibt unveraendert, jede andere Aenderung
// also sichtbar.
//
// Eine Funktion fuer beide Seiten: der Renderer hasht damit den Lock-Eintrag,
// der Drift die Datei des Adopters und die frisch gerenderte Datei.
func MaskCatalogTag(rel string, content []byte) []byte {
	if rel != PackageCallerPath {
		return content
	}
	return catalogTagLine.ReplaceAll(content, []byte("${1}@vX.Y.Z${2}"))
}
