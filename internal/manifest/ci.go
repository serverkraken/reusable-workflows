package manifest

import (
	"fmt"
	"regexp"
	"strings"
)

// CI ist der optionale Block `ci` im Adopter-Manifest (Spec 4.1–4.4). Er legt
// fest, welche CI-Atome der Katalog fuer das Repo neben den Stufen-Workflows
// rendert und mit welchen Freigaben. Ohne Block ist der Zeiger nil.
type CI struct {
	// Atoms ist Pflicht, sobald der Block da ist, und nie nil. Eine leere
	// Liste ist eine gueltige Aussage: kein Atom ist freigegeben.
	Atoms []string
	// MiseTask nennt die mise-Task, die das Atom aufruft. Leer heisst: nicht
	// gesetzt.
	MiseTask string
	// IntegrationTask is separate from the mandatory checks of every revision.
	IntegrationTask string
	// ImageLab delegates a single local image to the kept checks workflow.
	ImageLab   bool
	ImageScope string
	// CoverageThreshold ist nil, solange der Schluessel fehlt. Null ist eine
	// gueltige Schwelle und darf nicht mit "fehlt" verwechselt werden.
	CoverageThreshold *int
	// ShellPaths ist nil, solange der Schluessel fehlt, und sonst nie leer.
	ShellPaths []string
	// ToolsFromMise holt die Werkzeuge der Atome aus mise.toml (test-rust,
	// lint-shell). Fehlen und false sind gleich.
	ToolsFromMise bool
	// CargoWorkspace setzt --workspace fuer alle Rust-Komponenten (lint-rust,
	// test-rust). Gilt repo-weit (Spec 4.9). Fehlen und false sind gleich.
	CargoWorkspace bool
	// CargoLocked setzt --locked fuer alle Rust-Komponenten (lint-rust,
	// test-rust). Gilt repo-weit (Spec 4.9). Fehlen und false sind gleich.
	CargoLocked bool
	// CargoAllTargets setzt --all-targets fuer lint-rust. Gilt repo-weit
	// (Spec 4.9). Fehlen und false sind gleich.
	CargoAllTargets          bool
	CargoIncludeDependencies bool
}

// CIAtoms sind die Atome, die `ci.atoms` annehmen darf.
var CIAtoms = []string{
	"lint-go", "test-go", "lint-python", "test-python", "lint-rust", "test-rust",
	"lint-helm", "lint-flutter", "test-flutter", "lint-shell",
}

// miseTaskPattern ist dasselbe Muster, das `mise-run.yml` erzwingt
// (docs/operations.md, § 13 zu mise-run.yml). Ein Task-Name, der dort scheitert, wuerde erst im
// gerenderten Workflow auffallen.
const miseTaskPattern = `^[A-Za-z0-9:_][A-Za-z0-9:_-]*$`

// shellPathPattern erlaubt kein `:`, weil Git dessen Pathspec-Magie
// (`:(glob)`) auswertet (lint-shell.yml:197-205). Kein Anfuehrungszeichen und
// kein Leerraum, weil der Wert in `paths: |-` landet.
const shellPathPattern = `^[A-Za-z0-9._/*-]+$`

var (
	miseTaskRe  = regexp.MustCompile(miseTaskPattern)
	shellPathRe = regexp.MustCompile(shellPathPattern)
)

// decodeCI liest und prueft den Block `ci`. Jede Verletzung nennt die Zeile
// im Manifest und das Feld, damit der Adopter sie dort findet.
func decodeCI(n *Node) (*CI, error) {
	if err := allowKeys(n, "atoms", "mise_task", "image_lab", "image_scope", "integration_task", "coverage_threshold", "shell_paths", "tools_from_mise", "cargo_workspace", "cargo_locked", "cargo_all_targets", "cargo_include_dependencies"); err != nil {
		return nil, err
	}
	an, ok := n.Map["atoms"]
	if !ok {
		return nil, fmt.Errorf("line %d: ci.atoms is required when ci is set", n.Line)
	}
	seq, err := seqValue(an)
	if err != nil {
		return nil, err
	}
	ci := &CI{Atoms: []string{}}
	seen := map[string]bool{}
	for _, item := range seq {
		atom, err := stringValue(item)
		if err != nil {
			return nil, err
		}
		if !contains(CIAtoms, atom) {
			return nil, fmt.Errorf("line %d: ci.atoms: unknown atom %q (allowed: %s)", item.Line, atom, strings.Join(CIAtoms, ", "))
		}
		if seen[atom] {
			return nil, fmt.Errorf("line %d: ci.atoms lists %q twice", item.Line, atom)
		}
		seen[atom] = true
		ci.Atoms = append(ci.Atoms, atom)
	}

	if ci.MiseTask, err = optionalString(n, "mise_task"); err != nil {
		return nil, err
	}
	if ci.MiseTask != "" && !miseTaskRe.MatchString(ci.MiseTask) {
		return nil, fmt.Errorf("line %d: ci.mise_task must match %s, got %q", n.Map["mise_task"].Line, miseTaskPattern, ci.MiseTask)
	}

	if ci.IntegrationTask, err = optionalString(n, "integration_task"); err != nil {
		return nil, err
	}
	if task := ci.IntegrationTask; task != "" && (!miseTaskRe.MatchString(task) || task == ci.MiseTask || (task == "ci" && ci.MiseTask == "")) {
		return nil, fmt.Errorf("line %d: ci.integration_task must be a valid task distinct from the mandatory mise task", n.Map["integration_task"].Line)
	}

	if cv, ok := n.Map["coverage_threshold"]; ok {
		v, err := intValue(cv)
		if err != nil {
			return nil, err
		}
		if v < 0 || v > 100 {
			return nil, fmt.Errorf("line %d: ci.coverage_threshold must be between 0 and 100, got %d", cv.Line, v)
		}
		ci.CoverageThreshold = &v
	}

	if sn, ok := n.Map["shell_paths"]; ok {
		items, err := seqValue(sn)
		if err != nil {
			return nil, err
		}
		if len(items) == 0 {
			return nil, fmt.Errorf("line %d: ci.shell_paths must not be empty when set", sn.Line)
		}
		for _, item := range items {
			p, err := stringValue(item)
			if err != nil {
				return nil, err
			}
			// Erst der Ort, dann der Zeichensatz: `../x` ist aus erlaubten
			// Zeichen gebaut und trotzdem ausserhalb des Repos.
			if strings.HasPrefix(p, "/") || contains(strings.Split(p, "/"), "..") {
				return nil, fmt.Errorf("line %d: ci.shell_paths entry must stay inside the repository, got %q", item.Line, p)
			}
			if !shellPathRe.MatchString(p) {
				return nil, fmt.Errorf("line %d: ci.shell_paths entry must match %s, got %q", item.Line, shellPathPattern, p)
			}
			ci.ShellPaths = append(ci.ShellPaths, p)
		}
	}

	if ci.ImageLab, err = optionalBool(n, "image_lab"); err != nil {
		return nil, err
	}
	if ci.ImageScope, err = optionalString(n, "image_scope"); err != nil {
		return nil, err
	}
	if mode := ci.ImageScope; mode != "" && (ci.ImageLab || (mode != "observe" && mode != "enforce")) {
		return nil, fmt.Errorf("line %d: ci.image_scope requires observe or enforce and the catalog image-check", n.Line)
	}
	if ci.ImageLab && ci.IntegrationTask != "" {
		return nil, fmt.Errorf("line %d: ci.image_lab already includes integration", n.Line)
	}
	if ci.ToolsFromMise, err = optionalBool(n, "tools_from_mise"); err != nil {
		return nil, err
	}
	if ci.CargoWorkspace, err = optionalBool(n, "cargo_workspace"); err != nil {
		return nil, err
	}
	if ci.CargoLocked, err = optionalBool(n, "cargo_locked"); err != nil {
		return nil, err
	}
	if ci.CargoAllTargets, err = optionalBool(n, "cargo_all_targets"); err != nil {
		return nil, err
	}
	if ci.CargoIncludeDependencies, err = optionalBool(n, "cargo_include_dependencies"); err != nil {
		return nil, err
	}
	return ci, nil
}

var coveragePath = regexp.MustCompile("^[A-Za-z0-9_./-]+$")

func pythonOptions(n *Node, c *Component) error {
	if source, ok := n.Map["coverage_source"]; ok {
		value, err := stringValue(source)
		if err != nil || !coveragePath.MatchString(value) || strings.HasPrefix(value, "/") || strings.Contains(value, "..") || strings.HasPrefix(value, "-") {
			return fmt.Errorf("line %d: invalid coverage_source", source.Line)
		}
		c.CoverageSource = value
	}
	if threshold, ok := n.Map["coverage_threshold"]; ok {
		value, err := intValue(threshold)
		if err != nil || value < 0 || value > 100 {
			return fmt.Errorf("line %d: coverage_threshold must be between 0 and 100", threshold.Line)
		}
		c.CoverageThreshold = &value
	}
	if timeout, ok := n.Map["test_timeout_minutes"]; ok {
		value, err := intValue(timeout)
		if err != nil || value < 1 || value > 360 {
			return fmt.Errorf("line %d: test_timeout_minutes must be between 1 and 360", timeout.Line)
		}
		c.TestTimeoutMinutes = value
	}
	return nil
}
