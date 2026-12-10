package detect

import (
	"os"
	"path/filepath"
	"regexp"

	"github.com/serverkraken/reusable-workflows/internal/domain"
)

// miseTaskCIRe erkennt die Tabellenkoepfe `[tasks.ci]` und `[tasks."ci"]` in
// mise.toml. Bewusst kein TOML-Parser: nur ein Zeilenmuster, in beiden Engines
// gleich (Zwilling: classify_mise_ci_signal in scripts/lib/onboard-detect-lib.sh).
// Die Leerraumklasse ist ausgeschrieben, damit `grep -E` und RE2 dieselben
// Zeichen meinen; `\s` laesse \v aus.
var miseTaskCIRe = regexp.MustCompile(`(?m)^(\[tasks\.ci\]|\[tasks\."ci"\])[ \t\v\f\r]*$`)

// classifyMiseCI sagt, ob der Onboarding-PR einen Job fuer `mise run ci`
// bekommt. Alle vier Bedingungen muessen gelten
// (docs/superpowers/specs/2026-12-10-onboard-mise-ci-job-design.md, 4.1):
//
//  1. mise.toml liegt im Wurzelverzeichnis (regulaere Datei),
//  2. es gibt eine Task `ci`: Datei mise-tasks/ci oder ein Tabellenkopf in mise.toml,
//  3. das Profil ist kein GitOps-Profil,
//  4. keine Komponente hat ein Lint-/Test-Atom — dieselbe Frage, die auch die
//     Warnung no_lint_test_atom beantwortet (hasAtomSet).
//
// Der Rueckgabewert landet als `mise_ci` im Profil und fehlt dort, solange er
// false ist, damit das Profil bestehender Adopter byte-identisch bleibt.
func classifyMiseCI(repo string, gitops *domain.GitOpsSignal, components []domain.Component) bool {
	if gitops != nil {
		return false
	}
	for _, c := range components {
		if hasAtomSet(c.PrimaryLanguage) {
			return false
		}
	}
	miseToml := filepath.Join(repo, "mise.toml")
	if !isRegularFile(miseToml) {
		return false
	}
	if isRegularFile(filepath.Join(repo, "mise-tasks", "ci")) {
		return true
	}
	data, err := os.ReadFile(miseToml)
	if err != nil {
		return false
	}
	return miseTaskCIRe.Match(data)
}

// isRegularFile ist wahr nur fuer eine regulaere Datei. Symlinks zaehlen nicht
// (Lstat folgt ihnen nicht) — wie bei den Signalen iac/shell, siehe
// collectDirsWithSuffix, und im Bash-Zwilling `[[ -f && ! -L ]]`.
func isRegularFile(path string) bool {
	fi, err := os.Lstat(path)
	return err == nil && fi.Mode().IsRegular()
}
