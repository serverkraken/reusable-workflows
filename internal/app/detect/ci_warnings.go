package detect

import (
	"fmt"
	"path/filepath"
	"slices"
	"strings"

	"github.com/serverkraken/reusable-workflows/internal/domain"
	"github.com/serverkraken/reusable-workflows/internal/manifest"
)

// ciWarnings meldet Widersprueche im Block `ci` des Manifests, die der Lauf
// sonst stumm hinnimmt. Ohne Block ist das Ergebnis nil.
//
// Warnung statt Abbruch: ein Abbruch setzte Drift und Sweep auf `error`
// (Spec 4.8, Frage 5). Die Warnung steht im Onboarding-PR, dort korrigiert der
// Adopter das Manifest.
//
// miseCI ist die Entscheidung von classifyMiseCI; sie wird hereingereicht, nicht
// neu berechnet.
func ciWarnings(repo string, ci *domain.CISpec, components []domain.Component, shell *domain.ShellSignal, shellPathsSet, miseCI bool) []domain.Warning {
	if ci == nil {
		return nil
	}
	var out []domain.Warning
	if ci.MiseTask != "" && !hasMiseTask(repo, ci.MiseTask) {
		out = append(out, missingTaskWarning(repo, ci.MiseTask))
	}
	if ci.MiseTask != "" && !miseCI {
		out = append(out, unusedCIWarning(fmt.Sprintf("ci.mise_task is set, but this is a GitOps repo and no mise-ci job is rendered, so the task never runs; drop mise_task in %s", manifest.FileName)))
	}
	rendered := renderedAtomSet(components, ci, shell)
	for _, a := range ci.Atoms {
		if !rendered[a] {
			out = append(out, unusedCIWarning(fmt.Sprintf("ci.atoms lists %q, but no component renders it, so the atom is dropped from ci.yml; remove it from ci.atoms in %s", a, manifest.FileName)))
		}
	}
	if shellPathsSet && !slices.Contains(ci.Atoms, "lint-shell") {
		out = append(out, unusedCIWarning(fmt.Sprintf("ci.shell_paths is set, but ci.atoms does not list lint-shell, so no shellcheck job is rendered; add lint-shell to ci.atoms or drop shell_paths in %s", manifest.FileName)))
	}
	if ci.CoverageThreshold != nil && !hasRenderedTestAtom(rendered) {
		out = append(out, unusedCIWarning(fmt.Sprintf("ci.coverage_threshold is set, but no test atom is rendered, so nothing enforces it; add a test atom to ci.atoms or drop coverage_threshold in %s", manifest.FileName)))
	}
	if len(rendered) == 0 && !miseCI && ci.MiseTask == "" {
		out = append(out, unusedCIWarning(fmt.Sprintf("ci is set, but no lint or test job and no mise-ci job is rendered, so the PR CI is only secscan; set ci.mise_task or list atoms in ci.atoms in %s", manifest.FileName)))
	}
	return out
}

// renderedAtomSet sammelt die Atome, die ci.yml tatsaechlich rendert: die
// Sprachzweige der Komponenten und lint-shell, wenn das Profil eine Shell hat.
func renderedAtomSet(components []domain.Component, ci *domain.CISpec, shell *domain.ShellSignal) map[string]bool {
	set := map[string]bool{}
	for _, c := range components {
		for _, a := range renderedAtoms(c.PrimaryLanguage, ci) {
			set[a] = true
		}
	}
	if shell != nil && slices.Contains(ci.Atoms, "lint-shell") {
		set["lint-shell"] = true
	}
	return set
}

func hasRenderedTestAtom(rendered map[string]bool) bool {
	for a := range rendered {
		if strings.HasPrefix(a, "test-") {
			return true
		}
	}
	return false
}

// missingTaskWarning meldet eine ci.mise_task ohne Task im Repo. Der Job wird
// trotzdem gerendert und scheitert im ersten Lauf.
func missingTaskWarning(repo, name string) domain.Warning {
	rel := "mise.toml"
	if isRegularFile(filepath.Join(repo, "mise.toml")) {
		rel = miseFileTaskPath(name)
	}
	return domain.Warning{
		Code: "declared_task_missing",
		Path: rel,
		Message: fmt.Sprintf("ci.mise_task names task %q, but the repo does not define it (looked for %s, or a [tasks.%s] table in mise.toml); "+
			"the rendered mise-ci job still runs and fails on its first run; define the task or fix ci.mise_task in %s",
			name, rel, name, manifest.FileName),
	}
}

func unusedCIWarning(message string) domain.Warning {
	return domain.Warning{Code: "ci_declared_unused", Path: manifest.FileName, Message: message}
}
