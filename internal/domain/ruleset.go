package domain

import (
	"encoding/json"
	"errors"
	"fmt"
	"reflect"
	"sort"
	"strings"
)

// ErrRulesetsForbidden meldet, dass GitHub Rulesets fuer dieses Repo nicht
// freigibt (HTTP 403, etwa private Repos ohne passenden Org-Plan). Das
// Onboarding meldet das und scheitert nicht (Spec package-design, offene
// Punkte).
var ErrRulesetsForbidden = errors.New("rulesets are not available for this repository (HTTP 403)")

// RulesetRef ist ein Eintrag der Listenabfrage GET /repos/{repo}/rulesets.
type RulesetRef struct {
	ID   int64  `json:"id"`
	Name string `json:"name"`
}

// Ruleset ist die Form, in der der Katalog (`tag_ruleset`) ein Ruleset
// beschreibt. Sie ist zugleich die Lesesicht auf die API-Antwort: Felder wie
// id, source, node_id und _links kennt der Typ nicht und verwirft sie beim
// Einlesen, sodass nur Vergleichsrelevantes uebrig bleibt.
type Ruleset struct {
	Name         string            `json:"name"`
	Target       string            `json:"target"`
	Enforcement  string            `json:"enforcement"`
	Conditions   RulesetConditions `json:"conditions"`
	Rules        []RulesetRule     `json:"rules"`
	BypassActors []BypassActor     `json:"bypass_actors"`
}

type RulesetConditions struct {
	RefName RefNameCondition `json:"ref_name"`
}

type RefNameCondition struct {
	Include []string `json:"include"`
	Exclude []string `json:"exclude"`
}

type RulesetRule struct {
	Type       string          `json:"type"`
	Parameters json.RawMessage `json:"parameters,omitempty"`
}

type BypassActor struct {
	ActorID    *int64 `json:"actor_id"`
	ActorType  string `json:"actor_type"`
	BypassMode string `json:"bypass_mode,omitempty"`
}

// Validate prueft, was der Abgleich braucht: ohne Namen findet er das Ruleset
// nicht wieder und legte bei jedem Lauf ein neues an.
func (r Ruleset) Validate() error {
	for field, value := range map[string]string{"name": r.Name, "target": r.Target, "enforcement": r.Enforcement} {
		if value == "" {
			return fmt.Errorf("tag_ruleset.%s fehlt", field)
		}
	}
	return nil
}

// RulesetPayload ist der Koerper fuer POST und PUT. bypass_actors und die
// Listen der Bedingung gehen nie als null hinaus: GitHub liest null dort nicht
// als "leer".
func RulesetPayload(r Ruleset) ([]byte, error) {
	r.Conditions.RefName.Include = nonNil(r.Conditions.RefName.Include)
	r.Conditions.RefName.Exclude = nonNil(r.Conditions.RefName.Exclude)
	if r.Rules == nil {
		r.Rules = []RulesetRule{}
	}
	if r.BypassActors == nil {
		r.BypassActors = []BypassActor{}
	}
	return json.Marshal(r)
}

// DiffRuleset vergleicht die relevanten Felder normalisiert. Leer heisst
// gleich, sonst `reason=drift fields=...`.
func DiffRuleset(currentRaw json.RawMessage, target Ruleset) (string, error) {
	var current Ruleset
	if err := json.Unmarshal(currentRaw, &current); err != nil {
		return "", err
	}
	cur, want := normalizeRuleset(current), normalizeRuleset(target)
	var diff []string
	for _, key := range []string{"name", "target", "enforcement", "include", "exclude", "rules", "bypass_actors"} {
		if !reflect.DeepEqual(cur[key], want[key]) {
			diff = append(diff, key)
		}
	}
	if len(diff) == 0 {
		return "", nil
	}
	return "reason=drift fields=" + strings.Join(diff, ","), nil
}

// normalizeRuleset macht Reihenfolge und null-gegen-leer bedeutungslos: die
// API gibt Regeln in eigener Reihenfolge und bypass_actors auch als null aus.
func normalizeRuleset(r Ruleset) map[string]any {
	rules := make([]string, 0, len(r.Rules))
	for _, rule := range r.Rules {
		rules = append(rules, rule.Type+" "+canonicalJSON(rule.Parameters))
	}
	actors := make([]string, 0, len(r.BypassActors))
	for _, a := range r.BypassActors {
		id := "null"
		if a.ActorID != nil {
			id = fmt.Sprint(*a.ActorID)
		}
		actors = append(actors, id+" "+a.ActorType+" "+a.BypassMode)
	}
	return map[string]any{
		"name":          r.Name,
		"target":        r.Target,
		"enforcement":   r.Enforcement,
		"include":       sortedCopy(r.Conditions.RefName.Include),
		"exclude":       sortedCopy(r.Conditions.RefName.Exclude),
		"rules":         sortedCopy(rules),
		"bypass_actors": sortedCopy(actors),
	}
}

// canonicalJSON bringt Parameter in eine feste Form; fehlende und `null`
// zaehlen als dasselbe.
func canonicalJSON(raw json.RawMessage) string {
	if len(raw) == 0 {
		return "null"
	}
	var v any
	if err := json.Unmarshal(raw, &v); err != nil {
		return string(raw)
	}
	out, err := json.Marshal(v)
	if err != nil {
		return string(raw)
	}
	return string(out)
}

func sortedCopy(in []string) []string {
	out := append([]string{}, in...)
	sort.Strings(out)
	return out
}

func nonNil(in []string) []string {
	if in == nil {
		return []string{}
	}
	return in
}
