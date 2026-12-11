package detect

import (
	"os"
	"path/filepath"
	"regexp"
	"strings"

	"github.com/serverkraken/reusable-workflows/internal/domain"
)

// componentAtoms bildet die Sprachzweige in ci.yml.tmpl ab (Abschnitt der
// Komponenten-Jobs): welche Lint-/Test-Atome rendert das Template je
// primary_language. Wer dort einen Zweig aendert, aendert hier.
//
// Keine Dublette von atomSetLanguageRe in service.go: dort steht `gitops` fuer
// den kube-Satz, hier fehlt es bewusst, weil ci.atoms nur Lint-/Test-Atome der
// Sprachen freigibt und Bedingung 3 von classifyMiseCI (kein GitOps-Profil)
// vorher greift.
var componentAtoms = map[string][]string{
	"go":      {"lint-go", "test-go"},
	"python":  {"lint-python", "test-python"},
	"rust":    {"lint-rust", "test-rust"},
	"helm":    {"lint-helm"},
	"flutter": {"lint-flutter", "test-flutter"},
}

// renderedAtoms liefert die Atome, die ci.yml fuer die Sprache rendert: ohne
// ci-Block alle der Sprache, sonst die Schnittmenge mit ci.Atoms.
func renderedAtoms(lang string, ci *domain.CISpec) []string {
	all := componentAtoms[lang]
	if ci == nil {
		return all
	}
	var out []string
	for _, a := range all {
		for _, allowed := range ci.Atoms {
			if a == allowed {
				out = append(out, a)
				break
			}
		}
	}
	return out
}

// miseTaskRe erkennt die Tabellenkoepfe `[tasks.<name>]` (nur ohne `:` im
// Namen, sonst waere der Schluessel in TOML nicht bare) und `[tasks."<name>"]`
// in mise.toml. Bewusst kein TOML-Parser: nur ein Zeilenmuster, in beiden
// Engines gleich (Zwilling: classify_mise_ci_signal in
// scripts/lib/onboard-detect-lib.sh). Die Leerraumklasse ist ausgeschrieben,
// damit `grep -E` und RE2 dieselben Zeichen meinen; `\s` laesse \v aus.
func miseTaskRe(name string) *regexp.Regexp {
	q := regexp.QuoteMeta(name)
	heads := `\[tasks\."` + q + `"\]`
	if !strings.Contains(name, ":") {
		heads = `\[tasks\.` + q + `\]|` + heads
	}
	return regexp.MustCompile(`(?m)^(` + heads + `)[ \t\v\f\r]*$`)
}

// miseFileTaskPath ist der Pfad der Dateitask zu einem Task-Namen relativ zum
// Repo: `:` im Namen wird zum Verzeichnistrenner.
func miseFileTaskPath(name string) string {
	return filepath.Join("mise-tasks", strings.ReplaceAll(name, ":", "/"))
}

// hasMiseTask sagt, ob das Repo die Task kennt: mise.toml ist regulaere Datei
// und entweder liegt die Dateitask vor oder ein Tabellenkopf in mise.toml.
func hasMiseTask(repo, name string) bool {
	miseToml := filepath.Join(repo, "mise.toml")
	if !isRegularFile(miseToml) {
		return false
	}
	if isRegularFile(filepath.Join(repo, miseFileTaskPath(name))) {
		return true
	}
	data, err := os.ReadFile(miseToml)
	if err != nil {
		return false
	}
	return miseTaskRe(name).Match(data)
}
