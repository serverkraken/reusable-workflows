package manifest

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

const packageBase = `schema: 1
workflows:
  package:
    game: pakettest
    signing: keyless
    images:
      game:
        dockerfile: images/game/Containerfile
        context: images/game
      adapter:
        dockerfile: images/adapter/Containerfile
        context: .
`

func parsePackage(t *testing.T, src string) *Package {
	t.Helper()
	m, err := Parse([]byte(src))
	if err != nil {
		t.Fatalf("Parse: %v", err)
	}
	if m.Workflows == nil || m.Workflows.Package == nil {
		t.Fatalf("workflows.package fehlt: %+v", m.Workflows)
	}
	return m.Workflows.Package
}

func TestPackageParsesAllFieldsAndDefaults(t *testing.T) {
	p := parsePackage(t, packageBase)
	if p.Game != "pakettest" || p.Signing != "keyless" {
		t.Fatalf("package=%+v", p)
	}
	if p.Manifest != "package.yaml" {
		t.Fatalf("manifest default=%q", p.Manifest)
	}
	if p.Images.Game.Dockerfile != "images/game/Containerfile" || p.Images.Game.Context != "images/game" {
		t.Fatalf("game=%+v", p.Images.Game)
	}
	if p.Images.Adapter.Dockerfile != "images/adapter/Containerfile" || p.Images.Adapter.Context != "." {
		t.Fatalf("adapter=%+v", p.Images.Adapter)
	}

	full := parsePackage(t, `schema: 1
workflows:
  package:
    game: pakettest
    signing: key
    manifest: meta/package.yaml
    platforms: linux/amd64,linux/arm64
    key_file: .cosign/cosign.key.sops
    adapter_build_secret_repos: arena
    images:
      game:
        dockerfile: images/game/Containerfile
      adapter:
        dockerfile: adapter/Containerfile
`)
	if full.Manifest != "meta/package.yaml" || full.Platforms != "linux/amd64,linux/arm64" ||
		full.KeyFile != ".cosign/cosign.key.sops" || full.AdapterBuildSecretRepos != "arena" {
		t.Fatalf("full=%+v", full)
	}
	// Ohne `context` gilt das Verzeichnis des Dockerfiles.
	if full.Images.Game.Context != "images/game" || full.Images.Adapter.Context != "adapter" {
		t.Fatalf("context default: %+v", full.Images)
	}
}

func TestPackageNeedsGameAndSigning(t *testing.T) {
	tests := []struct {
		name, src, want string
	}{
		{"game fehlt", strings.Replace(packageBase, "    game: pakettest\n", "", 1), "`game` is required"},
		{"signing fehlt", strings.Replace(packageBase, "    signing: keyless\n", "", 1), "`signing` is required"},
		{"images fehlt", `schema: 1
workflows:
  package:
    game: pakettest
    signing: keyless
`, "`images` is required"},
		{"game-image fehlt", strings.Replace(packageBase, "      game:\n        dockerfile: images/game/Containerfile\n        context: images/game\n", "", 1), "`game` is required"},
		{"adapter-image fehlt", `schema: 1
workflows:
  package:
    game: pakettest
    signing: keyless
    images:
      game:
        dockerfile: images/game/Containerfile
`, "`adapter` is required"},
		{"dockerfile fehlt", strings.Replace(packageBase, "        dockerfile: images/adapter/Containerfile\n", "", 1), "`dockerfile` is required"},
		{"signing unbekannt", strings.Replace(packageBase, "keyless", "sigstore", 1), "signing must be one of"},
		{"game grossgeschrieben", strings.Replace(packageBase, "pakettest", "Pakettest", 1), "game must match"},
		{"game beginnt mit Ziffer", strings.Replace(packageBase, "pakettest", "1spiel", 1), "game must match"},
		{"game zu lang", strings.Replace(packageBase, "pakettest", "a"+strings.Repeat("b", 63), 1), "game must match"},
		{"game endet mit Bindestrich", strings.Replace(packageBase, "pakettest", "foo-", 1), "game must match"},
		{"game beginnt mit Bindestrich", strings.Replace(packageBase, "pakettest", "\"-foo\"", 1), "game must match"},
		{"game Foo", strings.Replace(packageBase, "pakettest", "Foo", 1), "game must match"},
		{"platforms ungueltig", strings.Replace(packageBase, "    signing: keyless\n", "    signing: keyless\n    platforms: amd64\n", 1), "platforms must be"},
		{"manifest ausserhalb", strings.Replace(packageBase, "    signing: keyless\n", "    signing: keyless\n    manifest: ../package.yaml\n", 1), "must stay inside the repository"},
		{"dockerfile absolut", strings.Replace(packageBase, "images/game/Containerfile", "/etc/Containerfile", 1), "must stay inside the repository"},
		{"context ausserhalb", strings.Replace(packageBase, "context: images/game", "context: ../x", 1), "must stay inside the repository"},
		{"unbekannter Schluessel", strings.Replace(packageBase, "    signing: keyless\n", "    signing: keyless\n    sbom: true\n", 1), "unknown key"},
		{"unbekannter Image-Schluessel", strings.Replace(packageBase, "        context: .\n", "        context: .\n        platforms: linux/amd64\n", 1), "unknown key"},
		{"unbekannte images-Rolle", strings.Replace(packageBase, "      adapter:\n", "      mod:\n        dockerfile: m/Containerfile\n      adapter:\n", 1), "unknown key"},
		{"Secret-Repos ungueltig", strings.Replace(packageBase, "    signing: keyless\n", "    signing: keyless\n    adapter_build_secret_repos: \"a b\"\n", 1), "adapter_build_secret_repos must match"},
		{"package ist kein Mapping", "schema: 1\nworkflows:\n  package: nein\n", "expected a mapping"},
		{"images ist kein Mapping", "schema: 1\nworkflows:\n  package:\n    game: x\n    signing: keyless\n    images: nein\n", "expected a mapping"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			_, err := Parse([]byte(tt.src))
			if err == nil || !strings.Contains(err.Error(), tt.want) {
				t.Fatalf("err=%v, want %q", err, tt.want)
			}
		})
	}
}

func TestPackageKeyFileOnlyWithKeySigning(t *testing.T) {
	withKey := func(signing, keyFile string) string {
		s := strings.Replace(packageBase, "signing: keyless", "signing: "+signing, 1)
		if keyFile != "" {
			s = strings.Replace(s, "    images:\n", "    key_file: "+keyFile+"\n    images:\n", 1)
		}
		return s
	}
	if _, err := Parse([]byte(withKey("key", ".cosign/cosign.key.sops"))); err != nil {
		t.Fatalf("key mit key_file: %v", err)
	}
	if _, err := Parse([]byte(withKey("key", ""))); err == nil || !strings.Contains(err.Error(), "key_file is required when signing is key") {
		t.Fatalf("key ohne key_file: %v", err)
	}
	if _, err := Parse([]byte(withKey("keyless", ".cosign/cosign.key.sops"))); err == nil || !strings.Contains(err.Error(), "key_file is only allowed when signing is key") {
		t.Fatalf("keyless mit key_file: %v", err)
	}
	if _, err := Parse([]byte(withKey("key", "../k.sops"))); err == nil || !strings.Contains(err.Error(), "must stay inside the repository") {
		t.Fatalf("key_file ausserhalb: %v", err)
	}
}

func TestPackageDockerfileMayNotAlsoBeAComponentImage(t *testing.T) {
	src := `schema: 1
components:
  - path: .
    dockerfiles:
      - path: images/game/Containerfile
        image: acme/game
workflows:
  package:
    game: pakettest
    signing: keyless
    images:
      game:
        dockerfile: images/game/Containerfile
      adapter:
        dockerfile: images/adapter/Containerfile
`
	_, err := Parse([]byte(src))
	if err == nil || !strings.Contains(err.Error(), "images/game/Containerfile") || !strings.Contains(err.Error(), "package image") {
		t.Fatalf("err=%v", err)
	}
	// Das Adapter-Dockerfile gilt genauso, auch ueber den Pfad-Bereinigungsweg.
	src = strings.Replace(src, "images/game/Containerfile\n        image: acme/game", "./images/adapter/Containerfile\n        image: acme/game", 1)
	if _, err := Parse([]byte(src)); err == nil || !strings.Contains(err.Error(), "package image") {
		t.Fatalf("adapter err=%v", err)
	}
	other := strings.Replace(src, "./images/adapter/Containerfile", "images/tool/Containerfile", 1)
	if _, err := Parse([]byte(other)); err != nil {
		t.Fatalf("independent Dockerfile rejected: %v", err)
	}
}

func TestPackageWithSeveralComponentsIsRefused(t *testing.T) {
	src := `schema: 1
components:
  - path: .
  - path: tools/cli
workflows:
  package:
    game: pakettest
    signing: keyless
    images:
      game:
        dockerfile: images/game/Containerfile
      adapter:
        dockerfile: images/adapter/Containerfile
`
	_, err := Parse([]byte(src))
	if err == nil || !strings.Contains(err.Error(), "workflows.package") || !strings.Contains(err.Error(), "one component") {
		t.Fatalf("err=%v", err)
	}
}

func TestPackageComponentMustBeTheRepositoryRoot(t *testing.T) {
	src := strings.Replace(packageBase, "schema: 1\n", "schema: 1\ncomponents:\n  - path: services/game\n", 1)
	_, err := Parse([]byte(src))
	if err == nil || !strings.Contains(err.Error(), "repository root") {
		t.Fatalf("err=%v", err)
	}
	// Eine einzelne Wurzelkomponente ist erlaubt.
	ok := strings.Replace(packageBase, "schema: 1\n", "schema: 1\ncomponents:\n  - path: .\n    language: go\n", 1)
	if _, err := Parse([]byte(ok)); err != nil {
		t.Fatalf("Wurzelkomponente: %v", err)
	}
}

func TestPackageWorkflowsAreOptionalAlongsideOtherKeys(t *testing.T) {
	src := packageBase + `  keep:
    - eigenes.yml
`
	m, err := Parse([]byte(src))
	if err != nil {
		t.Fatal(err)
	}
	if m.Workflows.Package == nil || len(m.Workflows.Keep) != 1 {
		t.Fatalf("workflows=%+v", m.Workflows)
	}
}

// Eine Regel fuer den Spielnamen: das Onboarding (GamePattern) und der Schritt
// `resolve` in package.yml pruefen dasselbe. Sonst besteht `game: foo-` das
// Onboarding und scheitert erst beim Release.
func TestGamePatternAcceptsDNSLabelsUpTo63(t *testing.T) {
	for _, ok := range []string{"a", "pakettest", "q3-arena", "ut2004", "a" + strings.Repeat("b", 62)} {
		if _, err := Parse([]byte(strings.Replace(packageBase, "pakettest", ok, 1))); err != nil {
			t.Fatalf("%q: %v", ok, err)
		}
	}
}

func TestGamePatternIsTheRuleOfThePackageWorkflow(t *testing.T) {
	wf, err := os.ReadFile(filepath.Join("..", "..", ".github", "workflows", "package.yml"))
	if err != nil {
		t.Fatal(err)
	}
	if want := `[[ ! "$GAME" =~ ` + GamePattern + ` ]]`; !strings.Contains(string(wf), want) {
		t.Fatalf("package.yml prueft game nicht mit %s", GamePattern)
	}
}
