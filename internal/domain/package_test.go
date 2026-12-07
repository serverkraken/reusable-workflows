package domain

import "testing"

const callerFile = ".github/workflows/package.yml"

func TestPackageCallerMaskHidesOnlyTheCatalogTag(t *testing.T) {
	in := "jobs:\n  package:\n    uses: serverkraken/reusable-workflows/.github/workflows/package.yml@v4.40.0\n    with:\n      game: \"pakettest\"\n"
	want := "jobs:\n  package:\n    uses: serverkraken/reusable-workflows/.github/workflows/package.yml@vX.Y.Z\n    with:\n      game: \"pakettest\"\n"
	if got := string(MaskCatalogTag(callerFile, []byte(in))); got != want {
		t.Fatalf("got:\n%s\nwant:\n%s", got, want)
	}
}

func TestPackageCallerMaskLeavesEverythingElseVisible(t *testing.T) {
	tests := []struct{ name, rel, in string }{
		{"anderer Pfad", ".github/workflows/release.yml", "    uses: serverkraken/reusable-workflows/.github/workflows/package.yml@v4.40.0\n"},
		{"Tag ausserhalb der uses-Zeile", callerFile, "# siehe package.yml@v4.40.0\n"},
		{"anderer Workflow des Katalogs", callerFile, "    uses: serverkraken/reusable-workflows/.github/workflows/docker-build.yml@v4.40.0\n"},
		{"fremdes Repo", callerFile, "    uses: evil/reusable-workflows/.github/workflows/package.yml@v4.40.0\n"},
		{"Major-Tag", callerFile, "    uses: serverkraken/reusable-workflows/.github/workflows/package.yml@v4\n"},
		{"SHA", callerFile, "    uses: serverkraken/reusable-workflows/.github/workflows/package.yml@0123456789abcdef0123456789abcdef01234567\n"},
		{"Zusatz hinter dem Tag", callerFile, "    uses: serverkraken/reusable-workflows/.github/workflows/package.yml@v4.40.0 # x\n"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			if got := string(MaskCatalogTag(tt.rel, []byte(tt.in))); got != tt.in {
				t.Fatalf("maskiert: %q", got)
			}
		})
	}
}
