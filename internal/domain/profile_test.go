package domain

import (
	"encoding/json"
	"testing"
)

func TestProfileCIJSON(t *testing.T) {
	zero := 0
	tests := []struct {
		name    string
		profile Profile
		wantCI  string // leer heisst: Schluessel `ci` darf fehlen
		wantOK  bool
	}{
		{
			name:    "ohne Block fehlt der Schluessel",
			profile: Profile{},
			wantOK:  false,
		},
		{
			name:    "leere Freigabe ergibt atoms als leeres Array",
			profile: Profile{CI: &CISpec{Atoms: []string{}}},
			wantCI:  `{"atoms":[]}`,
			wantOK:  true,
		},
		{
			name: "Schwelle 0 und eigener Task bleiben sichtbar",
			profile: Profile{CI: &CISpec{
				Atoms:             []string{"test-go"},
				MiseTask:          "ci-eigen",
				CoverageThreshold: &zero,
			}},
			wantCI: `{"atoms":["test-go"],"mise_task":"ci-eigen","coverage_threshold":0}`,
			wantOK: true,
		},
		{
			name: "Cargo-Schalter und tools_from_mise erscheinen nur gesetzt",
			profile: Profile{CI: &CISpec{
				Atoms:           []string{"test-rust"},
				ToolsFromMise:   true,
				CargoWorkspace:  true,
				CargoLocked:     true,
				CargoAllTargets: true,
			}},
			wantCI: `{"atoms":["test-rust"],"tools_from_mise":true,"cargo_workspace":true,"cargo_locked":true,"cargo_all_targets":true}`,
			wantOK: true,
		},
		{
			name: "gemischte Schalter: nur gesetzte erscheinen, false wird weggelassen",
			profile: Profile{CI: &CISpec{
				Atoms:           []string{"lint-rust"},
				ToolsFromMise:   true,
				CargoAllTargets: true,
			}},
			wantCI: `{"atoms":["lint-rust"],"tools_from_mise":true,"cargo_all_targets":true}`,
			wantOK: true,
		},
	}

	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			raw, err := json.Marshal(tc.profile)
			if err != nil {
				t.Fatalf("json.Marshal: %v", err)
			}
			var top map[string]json.RawMessage
			if err := json.Unmarshal(raw, &top); err != nil {
				t.Fatalf("json.Unmarshal: %v", err)
			}
			got, ok := top["ci"]
			if ok != tc.wantOK {
				t.Fatalf("Schluessel ci vorhanden = %v, want %v (JSON: %s)", ok, tc.wantOK, raw)
			}
			if !tc.wantOK {
				return
			}
			if string(got) != tc.wantCI {
				t.Fatalf("ci = %s, want %s", got, tc.wantCI)
			}
		})
	}
}
