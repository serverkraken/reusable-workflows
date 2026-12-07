package detect

import (
	"path/filepath"

	"github.com/serverkraken/reusable-workflows/internal/domain"
	"github.com/serverkraken/reusable-workflows/internal/manifest"
)

// withoutPackageImages nimmt die Dockerfiles des Pakets aus der
// Komponentenerkennung heraus und setzt den Release-Typ auf `simple`: das
// Repo ist ein Spiel-Repo, dessen Images package.yml baut und signiert, nicht
// release.yml. Sonst baute die Komponentenkette sie ein zweites Mal.
func withoutPackageImages(components []domain.Component, pkg *manifest.Package) []domain.Component {
	owned := map[string]bool{
		filepath.ToSlash(pkg.Images.Game.Dockerfile):    true,
		filepath.ToSlash(pkg.Images.Adapter.Dockerfile): true,
	}
	for i := range components {
		c := &components[i]
		kept := make([]domain.Dockerfile, 0, len(c.Dockerfiles))
		for _, d := range c.Dockerfiles {
			rel := d.Path
			if c.Path != "." {
				rel = filepath.ToSlash(filepath.Join(c.Path, d.Path))
			}
			if !owned[rel] {
				kept = append(kept, d)
			}
		}
		c.Dockerfiles = kept
		c.ReleasePleaseType = "simple"
	}
	return components
}

func packageSpec(p *manifest.Package) *domain.PackageSpec {
	return &domain.PackageSpec{
		Game:                    p.Game,
		Signing:                 p.Signing,
		Manifest:                p.Manifest,
		Platforms:               p.Platforms,
		KeyFile:                 p.KeyFile,
		AdapterBuildSecretRepos: p.AdapterBuildSecretRepos,
		Images: domain.PackageImages{
			Game:    domain.ImageSpec{Dockerfile: p.Images.Game.Dockerfile, Context: p.Images.Game.Context},
			Adapter: domain.ImageSpec{Dockerfile: p.Images.Adapter.Dockerfile, Context: p.Images.Adapter.Context},
		},
	}
}
