package manifest

import (
	"fmt"
	"path"
	"regexp"
)

// Package ist `workflows.package`: ein Arena-Spiel-Repo, dessen zwei Images und
// dessen Paket-Manifest der Katalog-Workflow package.yml baut und signiert.
type Package struct {
	Game, Signing, Manifest, Platforms, KeyFile, AdapterBuildSecretRepos string
	Images                                                               PackageImages
	Line                                                                 int
}

// PackageImages kennt genau zwei Rollen. Weitere Images (Mods) sind in V10c
// nicht erlaubt; ein neuer Schluessel unter `images` wird abgewiesen.
type PackageImages struct{ Game, Adapter ImageSpec }

// ImageSpec ist Dockerfile und Build-Kontext eines Paket-Images.
type ImageSpec struct {
	Dockerfile, Context string
	Line                int
}

var (
	signingModes = []string{"keyless", "key"}
	// GamePattern ist der Spielname im Paket: er steht in `identity.game` und
	// im Namen des OCI-Artefakts. DNS-Label mit Buchstaben am Anfang, hoechstens
	// 63 Zeichen; der Schritt `resolve` in package.yml prueft dieselbe Regel.
	GamePattern = `^[a-z]([-a-z0-9]{0,61}[a-z0-9])?$`
	gameRe      = regexp.MustCompile(GamePattern)
	// Wie docker-build `build_secret_repos` es prueft: blanke Repo-Namen, durch
	// Komma getrennt, ohne Leerzeichen und ohne `owner/`.
	secretReposPattern = `^[A-Za-z0-9_.-]+(,[A-Za-z0-9_.-]+)*$`
	secretReposRe      = regexp.MustCompile(secretReposPattern)
)

// DefaultPackageManifest ist der Name des Paket-Manifests, wenn `manifest` fehlt.
const DefaultPackageManifest = "package.yaml"

func decodePackage(n *Node) (*Package, error) {
	if err := allowKeys(n, "game", "signing", "manifest", "platforms", "images", "key_file", "adapter_build_secret_repos"); err != nil {
		return nil, err
	}
	p := &Package{Line: n.Line}
	var err error
	if p.Game, err = requiredString(n, "game"); err != nil {
		return nil, err
	}
	if !gameRe.MatchString(p.Game) {
		return nil, fmt.Errorf("line %d: game must match %s, got %q", n.Map["game"].Line, GamePattern, p.Game)
	}
	if p.Signing, err = requiredString(n, "signing"); err != nil {
		return nil, err
	}
	if !contains(signingModes, p.Signing) {
		return nil, fmt.Errorf("line %d: signing must be one of %v, got %q", n.Map["signing"].Line, signingModes, p.Signing)
	}
	if p.Manifest, err = optionalRelPath(n, "manifest"); err != nil {
		return nil, err
	}
	if p.Manifest == "" {
		p.Manifest = DefaultPackageManifest
	}
	if p.Platforms, err = optionalPlatforms(n, "platforms"); err != nil {
		return nil, err
	}
	if p.KeyFile, err = optionalRelPath(n, "key_file"); err != nil {
		return nil, err
	}
	switch {
	case p.Signing == "key" && p.KeyFile == "":
		return nil, fmt.Errorf("line %d: key_file is required when signing is key", n.Line)
	case p.Signing != "key" && p.KeyFile != "":
		return nil, fmt.Errorf("line %d: key_file is only allowed when signing is key", n.Map["key_file"].Line)
	}
	if p.AdapterBuildSecretRepos, err = optionalString(n, "adapter_build_secret_repos"); err != nil {
		return nil, err
	}
	if p.AdapterBuildSecretRepos != "" && !secretReposRe.MatchString(p.AdapterBuildSecretRepos) {
		return nil, fmt.Errorf("line %d: adapter_build_secret_repos must match %s, got %q",
			n.Map["adapter_build_secret_repos"].Line, secretReposPattern, p.AdapterBuildSecretRepos)
	}

	images, ok := n.Map["images"]
	if !ok {
		return nil, fmt.Errorf("line %d: `images` is required", n.Line)
	}
	if err := allowKeys(images, "game", "adapter"); err != nil {
		return nil, err
	}
	if p.Images.Game, err = decodePackageImage(images, "game"); err != nil {
		return nil, err
	}
	if p.Images.Adapter, err = decodePackageImage(images, "adapter"); err != nil {
		return nil, err
	}
	return p, nil
}

func decodePackageImage(images *Node, role string) (ImageSpec, error) {
	n, ok := images.Map[role]
	if !ok {
		return ImageSpec{}, fmt.Errorf("line %d: `%s` is required", images.Line, role)
	}
	if err := allowKeys(n, "dockerfile", "context"); err != nil {
		return ImageSpec{}, err
	}
	spec := ImageSpec{Line: n.Line}
	df, err := requiredString(n, "dockerfile")
	if err != nil {
		return spec, err
	}
	if spec.Dockerfile, err = cleanRelPath(df, n.Map["dockerfile"].Line, "dockerfile"); err != nil {
		return spec, err
	}
	if spec.Context, err = optionalRelPath(n, "context"); err != nil {
		return spec, err
	}
	if spec.Context == "" {
		spec.Context = path.Dir(spec.Dockerfile)
	}
	return spec, nil
}

// checkPackageComponents haelt die Regeln fest, die workflows.package an die
// Komponenten stellt: Das Repo ist EINE Wurzelkomponente, und ein Dockerfile
// des Pakets darf nicht zugleich ein Image der Komponentenkette sein, sonst
// baute es release.yml ein zweites Mal ohne die Paket-Signatur.
func checkPackageComponents(p *Package, components []Component) error {
	if len(components) > 1 {
		return fmt.Errorf("line %d: workflows.package allows one component (the repository root), got %d", p.Line, len(components))
	}
	for _, c := range components {
		if c.Path != "." {
			return fmt.Errorf("line %d: workflows.package needs the component to be the repository root (path: .), got %q", c.Line, c.Path)
		}
		for _, d := range c.Dockerfiles {
			for _, pkg := range []ImageSpec{p.Images.Game, p.Images.Adapter} {
				if d.Path == pkg.Dockerfile {
					return fmt.Errorf("line %d: %s is a package image (workflows.package) and cannot also be a component image", d.Line, d.Path)
				}
			}
		}
	}
	return nil
}
