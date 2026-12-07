package defaults

import (
	"context"
	"encoding/json"
	"errors"
	"strings"
	"testing"

	"github.com/serverkraken/reusable-workflows/internal/domain"
)

// Tag-Ruleset `release-tags` (Kern-ADR-0123): das SAN der Paket-Signatur
// haengt am Release-Tag, deshalb muss ein Tag v*.*.* in Paket-Repos
// unbeweglich sein. Alle Tests laufen gegen den Fake, nie gegen GitHub.

func tagRulesetDefaults() *domain.Ruleset {
	return &domain.Ruleset{
		Name:        "release-tags",
		Target:      "tag",
		Enforcement: "active",
		Conditions: domain.RulesetConditions{RefName: domain.RefNameCondition{
			Include: []string{"refs/tags/v*.*.*"},
			Exclude: []string{},
		}},
		Rules:        []domain.RulesetRule{{Type: "deletion"}, {Type: "update"}, {Type: "non_fast_forward"}},
		BypassActors: []domain.BypassActor{},
	}
}

// Wie die API ein bereits passendes Ruleset liefert: zusaetzliche Felder (id,
// source, _links, ...), andere Reihenfolge der Regeln, bypass_actors null.
const equalRulesetFromAPI = `{
	"id": 7, "name": "release-tags", "target": "tag", "source_type": "Repository",
	"source": "o/r", "enforcement": "active",
	"node_id": "RRS_x", "created_at": "2026-12-01T00:00:00Z",
	"_links": {"self": {"href": "https://api.github.com/x"}},
	"conditions": {"ref_name": {"exclude": [], "include": ["refs/tags/v*.*.*"]}},
	"rules": [{"type": "non_fast_forward"}, {"type": "update"}, {"type": "deletion"}],
	"bypass_actors": null
}`

const driftedRulesetFromAPI = `{
	"id": 7, "name": "release-tags", "target": "tag", "source": "o/r",
	"enforcement": "evaluate",
	"conditions": {"ref_name": {"exclude": [], "include": ["refs/tags/v*.*.*"]}},
	"rules": [{"type": "deletion"}, {"type": "update"}, {"type": "non_fast_forward"}],
	"bypass_actors": []
}`

func rulesetService(gh *fakeGitHub, packageOptIn bool) Service {
	cfg := testDefaults()
	cfg.TagRuleset = tagRulesetDefaults()
	return Service{GitHub: gh, Store: &fakeStore{defaults: cfg, targetExists: true, packageOptIn: packageOptIn}}
}

// PrevMarker gesetzt: Tier 2 laeuft nicht, die Tests messen nur das Ruleset.
func rulesetRequest(dryRun bool) Request {
	return Request{CatalogPath: "c", Repo: "o/r", TargetPath: "t", PrevMarker: "marker", DryRun: dryRun}
}

func TestTagRulesetIsCreatedForPackageRepos(t *testing.T) {
	gh := cleanFakeGitHub()
	// Ein fremdes Ruleset mit anderem Namen bleibt unberuehrt.
	gh.rulesets = []domain.RulesetRef{{ID: 9, Name: "something-else"}}
	res, err := rulesetService(gh, true).Apply(context.Background(), rulesetRequest(false))
	if err != nil {
		t.Fatal(err)
	}
	if len(gh.createdRulesets) != 1 || len(gh.updatedRulesets) != 0 {
		t.Fatalf("created=%d updated=%d", len(gh.createdRulesets), len(gh.updatedRulesets))
	}
	var got map[string]any
	if err := json.Unmarshal(gh.createdRulesets[0], &got); err != nil {
		t.Fatalf("Payload ist kein JSON: %v", err)
	}
	if got["name"] != "release-tags" || got["target"] != "tag" || got["enforcement"] != "active" {
		t.Fatalf("payload=%s", gh.createdRulesets[0])
	}
	if !strings.Contains(string(gh.createdRulesets[0]), `"bypass_actors":[]`) {
		t.Fatalf("bypass_actors muss eine leere Liste sein, nicht null: %s", gh.createdRulesets[0])
	}
	if !strings.Contains(string(gh.createdRulesets[0]), `"include":["refs/tags/v*.*.*"]`) {
		t.Fatalf("payload=%s", gh.createdRulesets[0])
	}
	if len(res.Modified) != 1 || res.Modified[0] != "tag_ruleset" {
		t.Fatalf("Modified=%v", res.Modified)
	}
}

func TestTagRulesetIsLeftAloneWithoutPackage(t *testing.T) {
	gh := cleanFakeGitHub()
	res, err := rulesetService(gh, false).Apply(context.Background(), rulesetRequest(false))
	if err != nil {
		t.Fatal(err)
	}
	if gh.rulesetsReads != 0 || len(gh.createdRulesets) != 0 || len(gh.updatedRulesets) != 0 {
		t.Fatalf("ohne workflows.package darf GitHub nicht angefasst werden: reads=%d created=%d updated=%d",
			gh.rulesetsReads, len(gh.createdRulesets), len(gh.updatedRulesets))
	}
	if len(res.Modified) != 0 {
		t.Fatalf("Modified=%v", res.Modified)
	}
}

func TestTagRulesetIsUpdatedWhenItDrifted(t *testing.T) {
	gh := cleanFakeGitHub()
	gh.rulesets = []domain.RulesetRef{{ID: 9, Name: "something-else"}, {ID: 7, Name: "release-tags"}}
	gh.rulesetRaw = json.RawMessage(driftedRulesetFromAPI)
	res, err := rulesetService(gh, true).Apply(context.Background(), rulesetRequest(false))
	if err != nil {
		t.Fatal(err)
	}
	if len(gh.createdRulesets) != 0 {
		t.Fatalf("ein vorhandenes Ruleset wird aktualisiert, nicht neu angelegt")
	}
	if len(gh.updatedRulesetIDs) != 1 || gh.updatedRulesetIDs[0] != 7 {
		t.Fatalf("updated ids=%v, erwartet nur 7 (9 ist fremd und bleibt unberuehrt)", gh.updatedRulesetIDs)
	}
	if !strings.Contains(string(gh.updatedRulesets[0]), `"enforcement":"active"`) {
		t.Fatalf("payload=%s", gh.updatedRulesets[0])
	}
	if len(res.Modified) != 1 || res.Modified[0] != "tag_ruleset" {
		t.Fatalf("Modified=%v", res.Modified)
	}
}

func TestTagRulesetDriftInRulesIsDetected(t *testing.T) {
	// Gegenprobe zu "gleich": eine fehlende Regel ist Drift, auch wenn alles
	// andere stimmt.
	gh := cleanFakeGitHub()
	gh.rulesets = []domain.RulesetRef{{ID: 7, Name: "release-tags"}}
	gh.rulesetRaw = json.RawMessage(`{"id":7,"name":"release-tags","target":"tag","enforcement":"active",
		"conditions":{"ref_name":{"include":["refs/tags/v*.*.*"],"exclude":[]}},
		"rules":[{"type":"deletion"},{"type":"update"}],"bypass_actors":[]}`)
	if _, err := rulesetService(gh, true).Apply(context.Background(), rulesetRequest(false)); err != nil {
		t.Fatal(err)
	}
	if len(gh.updatedRulesets) != 1 {
		t.Fatalf("fehlende Regel non_fast_forward muss Drift sein, updated=%d", len(gh.updatedRulesets))
	}
}

func TestTagRulesetIsNotTouchedWhenEqual(t *testing.T) {
	gh := cleanFakeGitHub()
	gh.rulesets = []domain.RulesetRef{{ID: 7, Name: "release-tags"}}
	gh.rulesetRaw = json.RawMessage(equalRulesetFromAPI)
	res, err := rulesetService(gh, true).Apply(context.Background(), rulesetRequest(false))
	if err != nil {
		t.Fatal(err)
	}
	if len(gh.createdRulesets) != 0 || len(gh.updatedRulesets) != 0 {
		t.Fatalf("gleicher Stand muss unangetastet bleiben: created=%d updated=%d", len(gh.createdRulesets), len(gh.updatedRulesets))
	}
	if len(res.Modified) != 0 {
		t.Fatalf("Modified=%v", res.Modified)
	}
}

func TestDryRunReportsTheRuleset(t *testing.T) {
	t.Run("missing", func(t *testing.T) {
		gh := cleanFakeGitHub()
		res, err := rulesetService(gh, true).Apply(context.Background(), rulesetRequest(true))
		if err != nil {
			t.Fatal(err)
		}
		if len(res.WouldChange) != 1 || res.WouldChange[0] != "tag_ruleset" || len(res.Modified) != 0 {
			t.Fatalf("result=%+v", res)
		}
		if got := strings.Join(res.Notices, "\n"); !strings.Contains(got, "would POST ruleset release-tags") {
			t.Fatalf("notices=%q", got)
		}
		if len(gh.createdRulesets) != 0 || len(gh.updatedRulesets) != 0 {
			t.Fatal("Dry-Run darf nicht schreiben")
		}
	})
	t.Run("drifted", func(t *testing.T) {
		gh := cleanFakeGitHub()
		gh.rulesets = []domain.RulesetRef{{ID: 7, Name: "release-tags"}}
		gh.rulesetRaw = json.RawMessage(driftedRulesetFromAPI)
		res, err := rulesetService(gh, true).Apply(context.Background(), rulesetRequest(true))
		if err != nil {
			t.Fatal(err)
		}
		if len(res.WouldChange) != 1 || res.WouldChange[0] != "tag_ruleset" {
			t.Fatalf("result=%+v", res)
		}
		if got := strings.Join(res.Notices, "\n"); !strings.Contains(got, "would PUT ruleset release-tags") || !strings.Contains(got, "enforcement") {
			t.Fatalf("notices=%q", got)
		}
		if len(gh.createdRulesets) != 0 || len(gh.updatedRulesets) != 0 {
			t.Fatal("Dry-Run darf nicht schreiben")
		}
	})
}

func TestTagRulesetForbiddenIsReportedNotFatal(t *testing.T) {
	// Offener Punkt der Spec: private Repos ohne Rulesets (403). Melden, nicht
	// scheitern.
	gh := cleanFakeGitHub()
	gh.meta.Private = true
	gh.rulesetsErr = domain.ErrRulesetsForbidden
	res, err := rulesetService(gh, true).Apply(context.Background(), rulesetRequest(false))
	if err != nil {
		t.Fatalf("403 darf das Onboarding nicht scheitern lassen: %v", err)
	}
	if got := strings.Join(res.Notices, "\n"); !strings.Contains(got, "::warning::") || !strings.Contains(got, "release-tags") {
		t.Fatalf("notices=%q", got)
	}
	if len(res.Modified) != 0 {
		t.Fatalf("Modified=%v", res.Modified)
	}
}

func TestTagRulesetForbiddenInPublicRepoAborts(t *testing.T) {
	// In einem oeffentlichen Repo traegt das Ruleset die Unbeweglichkeit der
	// Release-Tags, auf die sich das SAN der keyless-Signatur stuetzt. Ein 403
	// ist dort kein Plan-Limit, sondern ein Fehler.
	for _, step := range []string{"list", "create"} {
		t.Run(step, func(t *testing.T) {
			gh := cleanFakeGitHub()
			gh.meta.Private = false
			if step == "list" {
				gh.rulesetsErr = domain.ErrRulesetsForbidden
			} else {
				gh.createRulesetErr = domain.ErrRulesetsForbidden
			}
			res, err := rulesetService(gh, true).Apply(context.Background(), rulesetRequest(false))
			if err == nil || !errors.Is(err, domain.ErrRulesetsForbidden) || !strings.Contains(err.Error(), "release-tags") || !strings.Contains(err.Error(), "public") {
				t.Fatalf("err=%v", err)
			}
			if got := strings.Join(res.Notices, "\n"); strings.Contains(got, "::warning::") {
				t.Fatalf("oeffentliches Repo darf nur scheitern, nicht warnen: %q", got)
			}
		})
	}
}

func TestTagRulesetOtherErrorsAbort(t *testing.T) {
	cases := map[string]*fakeGitHub{
		"read list":   {rulesetsErr: errors.New("list boom")},
		"read one":    {rulesets: []domain.RulesetRef{{ID: 7, Name: "release-tags"}}, rulesetErr: errors.New("get boom")},
		"create":      {createRulesetErr: errors.New("create boom")},
		"update":      {rulesets: []domain.RulesetRef{{ID: 7, Name: "release-tags"}}, rulesetRaw: json.RawMessage(driftedRulesetFromAPI), updateRulesetErr: errors.New("update boom")},
		"bad current": {rulesets: []domain.RulesetRef{{ID: 7, Name: "release-tags"}}, rulesetRaw: json.RawMessage("{")},
	}
	for name, gh := range cases {
		t.Run(name, func(t *testing.T) {
			base := cleanFakeGitHub()
			gh.meta, gh.protectionRaw, gh.topics = base.meta, base.protectionRaw, base.topics
			if _, err := rulesetService(gh, true).Apply(context.Background(), rulesetRequest(false)); err == nil {
				t.Fatal("Fehler muss durchgereicht werden")
			}
		})
	}
}

func TestTagRulesetPackageOptInErrorAborts(t *testing.T) {
	cfg := testDefaults()
	cfg.TagRuleset = tagRulesetDefaults()
	svc := Service{GitHub: cleanFakeGitHub(), Store: &fakeStore{defaults: cfg, targetExists: true, packageErr: errors.New("manifest kaputt")}}
	if _, err := svc.Apply(context.Background(), rulesetRequest(false)); err == nil || !strings.Contains(err.Error(), "manifest kaputt") {
		t.Fatalf("err=%v", err)
	}
}
