package detect

import (
	"os"

	"github.com/serverkraken/reusable-workflows/internal/domain"
)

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
// Mit einem Manifest-Block `ci` (Spec 2026-12-11, 4.3) gilt: die Task heisst
// ci.mise_task (Standard `ci`), und Bedingung 4 fragt nach den Atomen, die
// ci.yml tatsaechlich rendert (renderedAtoms). Eine gesetzte ci.mise_task
// schaltet die Bedingungen 1, 2 und 4 ab: die eigene Task laeuft neben den
// Atomen, ihr Fehlen meldet eine Warnung, es verhindert den Job nicht.
//
// Der Rueckgabewert landet als `mise_ci` im Profil und fehlt dort, solange er
// false ist, damit das Profil bestehender Adopter byte-identisch bleibt.
func classifyMiseCI(repo string, gitops *domain.GitOpsSignal, components []domain.Component, ci *domain.CISpec) bool {
	if gitops != nil {
		return false
	}
	if ci != nil && ci.MiseTask != "" {
		return true
	}
	for _, c := range components {
		if ci == nil && hasAtomSet(c.PrimaryLanguage) {
			return false
		}
		if ci != nil && len(renderedAtoms(c.PrimaryLanguage, ci)) > 0 {
			return false
		}
	}
	return hasMiseTask(repo, "ci")
}

// isRegularFile ist wahr nur fuer eine regulaere Datei. Symlinks zaehlen nicht
// (Lstat folgt ihnen nicht) — wie bei den Signalen iac/shell, siehe
// collectDirsWithSuffix, und im Bash-Zwilling `[[ -f && ! -L ]]`.
func isRegularFile(path string) bool {
	fi, err := os.Lstat(path)
	return err == nil && fi.Mode().IsRegular()
}
