package drift

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"sort"
	"strings"

	"github.com/serverkraken/reusable-workflows/internal/domain"
	"github.com/serverkraken/reusable-workflows/internal/manifest"
	"github.com/serverkraken/reusable-workflows/internal/ports"
)

const (
	lockPath         = ".github/onboard.lock.json"
	manifestPath     = ".release-please-manifest.json"
	renderErrorLimit = 80
)

type Service struct {
	Detector ports.ProfileDetector
	Renderer ports.TemplateRenderer
	Git      ports.GitRemote
	TempDir  func() (string, error)
}

type Request struct {
	TargetPath     string
	CatalogPath    string
	CurrentVersion string
}

func (s Service) Drift(ctx context.Context, req Request) (domain.DriftResult, error) {
	if req.TargetPath == "" || req.CatalogPath == "" || !isDir(req.TargetPath) || !isDir(req.CatalogPath) {
		return domain.DriftResult{}, errors.New("usage: sk-workflows drift <target-path> <catalog-path>")
	}
	lockFile := filepath.Join(req.TargetPath, lockPath)
	if _, err := os.Stat(lockFile); errors.Is(err, os.ErrNotExist) {
		return domain.DriftResult{Status: domain.DriftNoLock}, nil
	} else if err != nil {
		return domain.DriftResult{}, err
	}

	lock, err := readLock(lockFile)
	if err != nil {
		return domain.DriftResult{}, err
	}
	res := domain.DriftResult{
		LockVersion:    lock.CatalogVersion,
		CurrentVersion: req.CurrentVersion,
	}

	behind := req.CurrentVersion != "" && lock.CatalogVersion != req.CurrentVersion
	modified, err := modifiedFiles(req.TargetPath, lock)
	if err != nil {
		return domain.DriftResult{}, err
	}
	res.Modified = modified
	switch {
	case behind && len(modified) > 0:
		res.Status = domain.DriftBehindModified
	case behind:
		res.Status = domain.DriftBehind
	case len(modified) > 0:
		res.Status = domain.DriftModified
	default:
		res.Status = domain.DriftClean
	}

	if res.Status == domain.DriftClean {
		changed, err := manifestChanged(req.TargetPath, lock)
		if err != nil {
			return domain.DriftResult{}, err
		}
		if changed {
			res.Status = domain.DriftStaleLock
			res.Modified = []string{manifest.FileName}
		} else {
			s.renderCompare(ctx, req, lock, &res)
			// A failed comparison is not a passed one. Until 2026-08-25 the
			// status set above simply survived, so a broken detector, a
			// missing template or an unreadable scratch dir all reported
			// `clean` with the reason tucked away in render_error — and the
			// weekly sweep, which greps only `^status=`, dropped that reason
			// entirely. Repos stayed green and unexamined indefinitely.
			if res.RenderError != "" && res.Status == domain.DriftClean {
				res.Status = domain.DriftError
			}
		}
	}
	return res, nil
}

// manifestChanged compares the lock's recorded manifest hash with the working
// tree. A manifest that appeared or disappeared since the last render counts
// as changed; repos that never had one (both sides empty) are unaffected. Any
// read error other than the manifest being absent (permission denied, symlink
// loop, I/O error, ...) is surfaced rather than silently treated as absent.
func manifestChanged(targetPath string, lock domain.OnboardLock) (bool, error) {
	recorded := ""
	if lock.Inputs != nil {
		recorded = lock.Inputs.ManifestSHA256
	}
	current := ""
	raw, err := os.ReadFile(filepath.Join(targetPath, filepath.FromSlash(manifest.FileName)))
	switch {
	case err == nil:
		sum := sha256.Sum256(raw)
		current = "sha256:" + hex.EncodeToString(sum[:])
	case errors.Is(err, os.ErrNotExist):
		// current stays "" -- no manifest present.
	default:
		return false, fmt.Errorf("read %s: %w", manifest.FileName, err)
	}
	return recorded != current, nil
}

func (s Service) renderCompare(ctx context.Context, req Request, lock domain.OnboardLock, res *domain.DriftResult) {
	if s.Detector == nil {
		res.RenderError = renderError("detect-failed", errors.New("profile detector not configured"))
		return
	}
	if s.Renderer == nil {
		res.RenderError = renderError("render-failed", errors.New("template renderer not configured"))
		return
	}
	tempDir := os.MkdirTemp
	if s.TempDir != nil {
		tempDir = func(_ string, _ string) (string, error) { return s.TempDir() }
	}
	scratch, err := tempDir("", "sk-workflows-drift-*")
	if err != nil {
		res.RenderError = renderError("render-failed", err)
		return
	}
	defer func() { _ = os.RemoveAll(scratch) }()

	targetRepo := ""
	if s.Git != nil {
		if origin, err := s.Git.OriginURL(ctx, req.TargetPath); err == nil {
			targetRepo = NormalizeGitHubOrigin(origin)
		}
	}
	profile, err := s.Detector.ProfileJSON(ctx, req.CatalogPath, req.TargetPath, targetRepo)
	if err != nil {
		res.RenderError = renderError("detect-failed", err)
		return
	}
	profilePath := filepath.Join(scratch, "profile.json")
	if err := os.WriteFile(profilePath, profile, 0o600); err != nil {
		res.RenderError = renderError("detect-failed", err)
		return
	}
	renderedPath := filepath.Join(scratch, "rendered")
	pin := req.CurrentVersion
	if pin == "" {
		pin = lock.CatalogVersion
	}
	if err := s.Renderer.Render(ctx, req.CatalogPath, renderedPath, profilePath, pin, lock.RenderedAgainst); err != nil {
		res.RenderError = renderError("render-failed", err)
		return
	}

	stale, err := staleFiles(req.TargetPath, renderedPath, lock)
	if err != nil {
		res.RenderError = renderError("render-failed", err)
		return
	}
	if len(stale) > 0 {
		res.Status = domain.DriftStaleLock
		res.Modified = stale
	}
}

func readLock(path string) (domain.OnboardLock, error) {
	content, err := os.ReadFile(path)
	if err != nil {
		return domain.OnboardLock{}, err
	}
	var lock domain.OnboardLock
	if err := json.Unmarshal(content, &lock); err != nil {
		return domain.OnboardLock{}, err
	}
	if lock.Files == nil {
		lock.Files = map[string]string{}
	}
	for _, rel := range sortedKeys(lock.Files) {
		if err := lockPathInsideTarget(rel); err != nil {
			return domain.OnboardLock{}, err
		}
	}
	return lock, nil
}

// lockPathInsideTarget weist einen Lock zurueck, dessen Dateiliste aus dem
// Repo herausfuehrt.
//
// Gefunden ueber das Suchmuster "Pfad verlaesst den Checkout", nicht ueber die
// Fundliste. Die beiden Vergleichsschleifen joinen die Lock-Schluessel direkt
// an den Zielpfad. Ein Lock mit `"../geheim/secret.txt"` liess drift die Datei
// AUSSERHALB des Repos lesen und im Bericht nennen:
//
//	status=modified
//	modified=../geheim/secret.txt
//
// Damit ist der Drift-Bericht ein Existenz- und Inhalts-Orakel gegen den
// Runner: vorhanden oder nicht, und ob der sha256 einem gewaehlten Wert
// entspricht. Auf einem self-hosted Runner ist das dessen Dateisystem.
//
// Geprueft wird beim LADEN, nicht in den Schleifen - so gilt es auch fuer jede
// kuenftige Nutzung der Dateiliste. Die Pruefung ist rein lexikalisch: die
// Dateien muessen nicht existieren, und ein fehlender Eintrag ist ein legitimes
// Ergebnis ("(missing)").
func lockPathInsideTarget(rel string) error {
	if filepath.IsAbs(rel) || strings.HasPrefix(rel, "/") {
		return fmt.Errorf("lock lists an absolute path %q; every entry must be relative to the repository", rel)
	}
	clean := filepath.Clean(filepath.FromSlash(rel))
	if clean == ".." || strings.HasPrefix(clean, ".."+string(filepath.Separator)) {
		return fmt.Errorf("lock lists %q, which points outside the repository", rel)
	}
	return nil
}

func modifiedFiles(targetPath string, lock domain.OnboardLock) ([]string, error) {
	var out []string
	for _, p := range sortedKeys(lock.Files) {
		if p == manifestPath {
			continue
		}
		full := filepath.Join(targetPath, filepath.FromSlash(p))
		if _, err := os.Stat(full); errors.Is(err, os.ErrNotExist) {
			out = append(out, p+"(missing)")
			continue
		} else if err != nil {
			return nil, err
		}
		actual, err := sha256Masked(p, full)
		if err != nil {
			return nil, err
		}
		if lock.Files[p] != "sha256:"+actual {
			out = append(out, p)
		}
	}
	return out, nil
}

func staleFiles(targetPath, renderedPath string, lock domain.OnboardLock) ([]string, error) {
	var out []string
	for _, p := range sortedKeys(lock.Files) {
		if p == lockPath || p == manifestPath {
			continue
		}
		rendered := filepath.Join(renderedPath, filepath.FromSlash(p))
		if _, err := os.Stat(rendered); errors.Is(err, os.ErrNotExist) {
			// The lock tracks a file the current catalog no longer emits.
			// Skipping it used to hide two things at once: a workflow the
			// catalog dropped but that keeps firing in the adopter, and — while
			// drift still rendered through the Bash engine — every single
			// e2e.yml, because that engine never wrote one. Report it.
			out = append(out, p)
			continue
		} else if err != nil {
			return nil, err
		}
		same, err := sameMasked(p, filepath.Join(targetPath, filepath.FromSlash(p)), rendered)
		if err != nil {
			return nil, err
		}
		if !same {
			out = append(out, p)
		}
	}
	// Net-new rendered files: paths the current renderer emits that the lock
	// has no entry for (templates added after the adopter onboarded). The
	// lock-keyed loop above can never see them, so scan the rendered tree —
	// it contains exactly the rendered output plus the lock the renderer
	// writes (excluded, as is the by-design mutable manifest).
	extra, err := untrackedRenderedFiles(renderedPath, lock)
	if err != nil {
		return nil, err
	}
	return append(out, extra...), nil
}

func untrackedRenderedFiles(renderedPath string, lock domain.OnboardLock) ([]string, error) {
	if !isDir(renderedPath) {
		// Renderer produced no tree at all — nothing net-new to report.
		return nil, nil
	}
	var out []string
	err := filepath.WalkDir(renderedPath, func(path string, entry fs.DirEntry, walkErr error) error {
		if walkErr != nil {
			return walkErr
		}
		if entry.IsDir() {
			return nil
		}
		rel, err := filepath.Rel(renderedPath, path)
		if err != nil {
			return err
		}
		rel = filepath.ToSlash(rel)
		if rel == lockPath || rel == manifestPath {
			return nil
		}
		if _, tracked := lock.Files[rel]; !tracked {
			out = append(out, rel)
		}
		return nil
	})
	if err != nil {
		return nil, err
	}
	sort.Strings(out)
	return out, nil
}

func sameBytes(a, b string) (bool, error) {
	left, err := os.ReadFile(a)
	if err != nil {
		return false, err
	}
	right, err := os.ReadFile(b)
	if err != nil {
		return false, err
	}
	return string(left) == string(right), nil
}

// sameMasked vergleicht zwei Dateien, fuer package.yml mit maskiertem
// Katalog-Tag (Entscheidung 9: Renovate hebt die Zeile, das ist kein Drift).
func sameMasked(rel, a, b string) (bool, error) {
	left, err := os.ReadFile(a)
	if err != nil {
		return false, err
	}
	right, err := os.ReadFile(b)
	if err != nil {
		return false, err
	}
	return string(domain.MaskCatalogTag(rel, left)) == string(domain.MaskCatalogTag(rel, right)), nil
}

func sha256File(path string) (string, error) {
	content, err := os.ReadFile(path)
	if err != nil {
		return "", err
	}
	sum := sha256.Sum256(content)
	return hex.EncodeToString(sum[:]), nil
}

// sha256Masked hasht die Datei so, wie der Renderer den Lock-Eintrag bildet.
func sha256Masked(rel, path string) (string, error) {
	content, err := os.ReadFile(path)
	if err != nil {
		return "", err
	}
	sum := sha256.Sum256(domain.MaskCatalogTag(rel, content))
	return hex.EncodeToString(sum[:]), nil
}

func sortedKeys(values map[string]string) []string {
	keys := make([]string, 0, len(values))
	for key := range values {
		keys = append(keys, key)
	}
	sort.Strings(keys)
	return keys
}

func renderError(phase string, err error) string {
	msg := strings.Join(strings.Fields(err.Error()), " ")
	if len(msg) > renderErrorLimit {
		msg = msg[:renderErrorLimit]
	}
	return fmt.Sprintf("%s:%s", phase, msg)
}

func isDir(path string) bool {
	info, err := os.Stat(path)
	return err == nil && info.IsDir()
}

func NormalizeGitHubOrigin(origin string) string {
	origin = strings.TrimSpace(origin)
	if origin == "" {
		return ""
	}
	if i := strings.Index(origin, "github.com:"); i >= 0 {
		origin = origin[i+len("github.com:"):]
	} else if i := strings.Index(origin, "github.com/"); i >= 0 {
		origin = origin[i+len("github.com/"):]
	} else {
		return ""
	}
	origin = strings.TrimSuffix(origin, ".git")
	if strings.Contains(origin, "/") {
		return origin
	}
	return ""
}
