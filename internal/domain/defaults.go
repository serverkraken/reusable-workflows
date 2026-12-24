package domain

import (
	"encoding/json"
	"errors"
	"reflect"
	"strings"
)

// SupportedDefaultsSchema ist die einzige Fassung von
// catalog/onboard-defaults.json, die dieser Code lesen darf.
//
// Warum das eine eigene Pruefung braucht: `json.Unmarshal` einer leeren oder
// abgeschnittenen Datei ist erfolgreich und liefert den Nullwert. Fuer
// RepoDefaults heisst das: jedes bool false, required_pull_request_reviews nil.
// Gemessen gegen ein geschuetztes Repo ergibt das den PUT
//
//	{"required_pull_request_reviews":null,"enforce_admins":false,
//	 "required_linear_history":false,"required_conversation_resolution":false,...}
//
// — der Branch-Schutz waere abgeraeumt, und der Lauf meldete
// defaults_applied=true. Eine Konfiguration, die niemand geschrieben hat, darf
// nicht wie eine gelten, die jemand geschrieben hat.
const SupportedDefaultsSchema = 1

type RepoDefaults struct {
	SchemaVersion    int                      `json:"_schema_version"`
	BranchProtection BranchProtectionDefaults `json:"branch_protection"`
	MergeHygiene     MergeHygieneDefaults     `json:"merge_hygiene"`
	RepoSettings     RepoSettingsDefaults     `json:"repo_settings"`
	TopicsAdditive   []string                 `json:"topics_additive"`
	// TagRuleset gilt nur fuer Repos mit workflows.package (Kern-ADR-0123); nil
	// heisst, der Katalog beschreibt keines.
	TagRuleset *Ruleset `json:"tag_ruleset,omitempty"`
}

type BranchProtectionDefaults struct {
	Target                         string                      `json:"_target,omitempty"`
	RequiredPullRequestReviews     *PullRequestReviewsDefaults `json:"required_pull_request_reviews"`
	RequiredStatusChecks           json.RawMessage             `json:"required_status_checks"`
	EnforceAdmins                  bool                        `json:"enforce_admins"`
	RequiredLinearHistory          bool                        `json:"required_linear_history"`
	AllowForcePushes               bool                        `json:"allow_force_pushes"`
	AllowDeletions                 bool                        `json:"allow_deletions"`
	RequiredConversationResolution bool                        `json:"required_conversation_resolution"`
	LockBranch                     bool                        `json:"lock_branch"`
	BlockCreations                 bool                        `json:"block_creations"`
	Restrictions                   json.RawMessage             `json:"restrictions"`
}

type PullRequestReviewsDefaults struct {
	RequiredApprovingReviewCount int  `json:"required_approving_review_count"`
	DismissStaleReviews          bool `json:"dismiss_stale_reviews"`
	RequireCodeOwnerReviews      bool `json:"require_code_owner_reviews"`
	RequireLastPushApproval      bool `json:"require_last_push_approval"`
}

type BranchProtectionCurrent struct {
	RequiredPullRequestReviews     *PullRequestReviewsDefaults `json:"required_pull_request_reviews"`
	RequiredStatusChecks           json.RawMessage             `json:"required_status_checks"`
	EnforceAdmins                  *EnabledFlag                `json:"enforce_admins"`
	RequiredLinearHistory          *EnabledFlag                `json:"required_linear_history"`
	AllowForcePushes               *EnabledFlag                `json:"allow_force_pushes"`
	AllowDeletions                 *EnabledFlag                `json:"allow_deletions"`
	RequiredConversationResolution *EnabledFlag                `json:"required_conversation_resolution"`
	LockBranch                     *EnabledFlag                `json:"lock_branch"`
	BlockCreations                 *EnabledFlag                `json:"block_creations"`
	Restrictions                   json.RawMessage             `json:"restrictions"`
}

type EnabledFlag struct {
	Enabled bool `json:"enabled"`
}

type MergeHygieneDefaults struct {
	AllowSquashMerge         bool   `json:"allow_squash_merge"`
	AllowMergeCommit         bool   `json:"allow_merge_commit"`
	AllowRebaseMerge         bool   `json:"allow_rebase_merge"`
	DeleteBranchOnMerge      bool   `json:"delete_branch_on_merge"`
	AllowAutoMerge           bool   `json:"allow_auto_merge"`
	SquashMergeCommitTitle   string `json:"squash_merge_commit_title"`
	SquashMergeCommitMessage string `json:"squash_merge_commit_message"`
}

type RepoSettingsDefaults struct {
	HasWiki        bool `json:"has_wiki"`
	HasProjects    bool `json:"has_projects"`
	HasIssues      bool `json:"has_issues"`
	HasDiscussions bool `json:"has_discussions"`
}

type RepoMetadata struct {
	DefaultBranch            string `json:"default_branch"`
	AllowSquashMerge         bool   `json:"allow_squash_merge"`
	AllowMergeCommit         bool   `json:"allow_merge_commit"`
	AllowRebaseMerge         bool   `json:"allow_rebase_merge"`
	DeleteBranchOnMerge      bool   `json:"delete_branch_on_merge"`
	AllowAutoMerge           bool   `json:"allow_auto_merge"`
	SquashMergeCommitTitle   string `json:"squash_merge_commit_title"`
	SquashMergeCommitMessage string `json:"squash_merge_commit_message"`
	HasWiki                  bool   `json:"has_wiki"`
	HasProjects              bool   `json:"has_projects"`
	HasIssues                bool   `json:"has_issues"`
	HasDiscussions           bool   `json:"has_discussions"`
	// Private entscheidet, ob ein 403 auf Rulesets nur gemeldet wird (privat)
	// oder das Onboarding abbricht (oeffentlich). Nur gelesen, nie geschrieben.
	Private bool `json:"private"`
}

type RepoDefaultsResult struct {
	DefaultsApplied bool
	Tier2Applied    bool
	Modified        []string
	WouldChange     []string
	Notices         []string
}

func ClassifyDefaultTier(field string) string {
	switch field {
	case "branch_protection", "delete_branch_on_merge", "topics_additive", "tag_ruleset":
		return "tier_1"
	case "allow_squash_merge", "allow_merge_commit", "allow_rebase_merge", "allow_auto_merge",
		"squash_merge_commit_title", "squash_merge_commit_message",
		"has_wiki", "has_projects", "has_issues", "has_discussions":
		return "tier_2"
	default:
		return "unknown"
	}
}

// ComputeTopicsUnion bildet die Vereinigung aus den vorhandenen und den
// zusaetzlichen Topics, in dieser Reihenfolge und OHNE Duplikate.
//
// Vorher wurde die Menge nur aus `current` gebildet und beim Anhaengen nicht
// mitgefuehrt. Ein Duplikat innerhalb von `additive` landete damit zweimal
// (Audit A-11):
//
//	current=[x] additive=[a a]   -> [x a a]
//	current=[x] additive=[a b a] -> [x a b a]
//
// Der Schaden steckt in der Aufrufstelle: applyTopics ueberspringt den Schreib-
// vorgang nur bei reflect.DeepEqual(current, next). Mit einem Duplikat in
// `additive` unterscheidet sich `next` nach JEDEM Lauf erneut von dem, was
// GitHub gespeichert hat (GitHub dedupliziert beim PUT), und der Defaults-Job
// schreibt endlos, ohne je zu konvergieren.
//
// `current` wird ebenfalls dedupliziert: eine Vereinigung enthaelt keine
// Duplikate. GitHub liefert zwar keine, aber ein Sonderfall, der stillschweigend
// durchgereicht wird, ist genau die Sorte Annahme, die dieser Audit reihenweise
// widerlegt hat.
func ComputeTopicsUnion(current, additive []string) []string {
	seen := make(map[string]struct{}, len(current)+len(additive))
	// `var next []string` und NICHT make(..., 0, ...): bei leerer Eingabe muss
	// nil herauskommen, so wie vorher. applyTopics vergleicht per
	// reflect.DeepEqual(current, next), und DeepEqual(nil, []string{}) ist
	// FALSE — ein Repo ganz ohne Topics haette sonst bei jedem Lauf einen PUT
	// mit leerer Liste bekommen. Genau die Sorte Regression, die der Fix
	// verhindern soll.
	var next []string
	for _, topic := range append(append([]string(nil), current...), additive...) {
		if _, ok := seen[topic]; ok {
			continue
		}
		seen[topic] = struct{}{}
		next = append(next, topic)
	}
	return next
}

func DiffBranchProtection(currentRaw json.RawMessage, missing bool, target BranchProtectionDefaults) (string, error) {
	if missing {
		return "reason=missing", nil
	}
	var current BranchProtectionCurrent
	if err := json.Unmarshal(currentRaw, &current); err != nil {
		return "", err
	}

	currentValues := normalizeBranchProtectionCurrent(current)
	targetValues := normalizeBranchProtectionTarget(target)
	keys := []string{
		"enforce_admins",
		"required_linear_history",
		"allow_force_pushes",
		"allow_deletions",
		"required_conversation_resolution",
		"lock_branch",
		"block_creations",
		"required_status_checks",
		"required_pull_request_reviews",
		"restrictions",
	}
	diff := make([]string, 0)
	for _, key := range keys {
		// A null catalog default leaves required checks under owner control.
		if key == "required_status_checks" && targetValues[key] == nil {
			continue
		}
		if !reflect.DeepEqual(currentValues[key], targetValues[key]) {
			diff = append(diff, key)
		}
	}
	if len(diff) == 0 {
		return "", nil
	}
	return "reason=drift fields=" + strings.Join(diff, ","), nil
}

func DiffMergeHygiene(current RepoMetadata, target MergeHygieneDefaults) []string {
	values := []struct {
		name string
		got  any
		want any
	}{
		{"allow_squash_merge", current.AllowSquashMerge, target.AllowSquashMerge},
		{"allow_merge_commit", current.AllowMergeCommit, target.AllowMergeCommit},
		{"allow_rebase_merge", current.AllowRebaseMerge, target.AllowRebaseMerge},
		{"allow_auto_merge", current.AllowAutoMerge, target.AllowAutoMerge},
		{"squash_merge_commit_title", current.SquashMergeCommitTitle, target.SquashMergeCommitTitle},
		{"squash_merge_commit_message", current.SquashMergeCommitMessage, target.SquashMergeCommitMessage},
	}
	return diffValues(values)
}

func DiffRepoSettings(current RepoMetadata, target RepoSettingsDefaults) []string {
	values := []struct {
		name string
		got  any
		want any
	}{
		{"has_wiki", current.HasWiki, target.HasWiki},
		{"has_projects", current.HasProjects, target.HasProjects},
		{"has_issues", current.HasIssues, target.HasIssues},
		{"has_discussions", current.HasDiscussions, target.HasDiscussions},
	}
	return diffValues(values)
}

// PreserveOwnerChecks projects GitHub's GET shape onto the writeable PUT fields.
// Keep the application binding. Omitting app_id lets GitHub choose a recent app.
func PreserveOwnerChecks(target BranchProtectionDefaults, currentRaw json.RawMessage, missing bool) (BranchProtectionDefaults, error) {
	if missing || rawValue(target.RequiredStatusChecks) != nil {
		return target, nil
	}
	type check struct {
		Context string `json:"context"`
		AppID   *int64 `json:"app_id"`
	}
	var current struct {
		Status *struct {
			Strict   *bool    `json:"strict"`
			Checks   []check  `json:"checks"`
			Contexts []string `json:"contexts"`
		} `json:"required_status_checks"`
	}
	if err := json.Unmarshal(currentRaw, &current); err != nil {
		return target, err
	}
	c := current.Status
	if c == nil {
		return target, nil
	}
	if c.Strict == nil || (c.Checks == nil && c.Contexts == nil) {
		return target, errors.New("incomplete required_status_checks response")
	}
	out := map[string]any{"strict": *c.Strict}
	if c.Checks != nil {
		seen := make(map[string]bool)
		for i, v := range c.Checks {
			seen[v.Context] = true
			if v.AppID == nil {
				anyApp := int64(-1)
				c.Checks[i].AppID = &anyApp
			}
		}
		for _, name := range c.Contexts {
			if !seen[name] {
				return target, errors.New("inconsistent status checks and contexts")
			}
		}
		out["checks"] = c.Checks
	} else {
		out["contexts"] = c.Contexts
	}
	var err error
	target.RequiredStatusChecks, err = json.Marshal(out)
	return target, err
}

func BranchProtectionPayload(target BranchProtectionDefaults) ([]byte, error) {
	payload := struct {
		RequiredPullRequestReviews     *PullRequestReviewsDefaults `json:"required_pull_request_reviews"`
		RequiredStatusChecks           json.RawMessage             `json:"required_status_checks"`
		EnforceAdmins                  bool                        `json:"enforce_admins"`
		RequiredLinearHistory          bool                        `json:"required_linear_history"`
		AllowForcePushes               bool                        `json:"allow_force_pushes"`
		AllowDeletions                 bool                        `json:"allow_deletions"`
		RequiredConversationResolution bool                        `json:"required_conversation_resolution"`
		LockBranch                     bool                        `json:"lock_branch"`
		BlockCreations                 bool                        `json:"block_creations"`
		Restrictions                   json.RawMessage             `json:"restrictions"`
	}{
		RequiredPullRequestReviews:     target.RequiredPullRequestReviews,
		RequiredStatusChecks:           rawOrNull(target.RequiredStatusChecks),
		EnforceAdmins:                  target.EnforceAdmins,
		RequiredLinearHistory:          target.RequiredLinearHistory,
		AllowForcePushes:               target.AllowForcePushes,
		AllowDeletions:                 target.AllowDeletions,
		RequiredConversationResolution: target.RequiredConversationResolution,
		LockBranch:                     target.LockBranch,
		BlockCreations:                 target.BlockCreations,
		Restrictions:                   rawOrNull(target.Restrictions),
	}
	return json.Marshal(payload)
}

func MergeAndRepoSettingsPatch(merge MergeHygieneDefaults, settings RepoSettingsDefaults) ([]byte, error) {
	payload := struct {
		AllowSquashMerge         bool   `json:"allow_squash_merge"`
		AllowMergeCommit         bool   `json:"allow_merge_commit"`
		AllowRebaseMerge         bool   `json:"allow_rebase_merge"`
		AllowAutoMerge           bool   `json:"allow_auto_merge"`
		SquashMergeCommitTitle   string `json:"squash_merge_commit_title"`
		SquashMergeCommitMessage string `json:"squash_merge_commit_message"`
		HasWiki                  bool   `json:"has_wiki"`
		HasProjects              bool   `json:"has_projects"`
		HasIssues                bool   `json:"has_issues"`
		HasDiscussions           bool   `json:"has_discussions"`
	}{
		AllowSquashMerge:         merge.AllowSquashMerge,
		AllowMergeCommit:         merge.AllowMergeCommit,
		AllowRebaseMerge:         merge.AllowRebaseMerge,
		AllowAutoMerge:           merge.AllowAutoMerge,
		SquashMergeCommitTitle:   merge.SquashMergeCommitTitle,
		SquashMergeCommitMessage: merge.SquashMergeCommitMessage,
		HasWiki:                  settings.HasWiki,
		HasProjects:              settings.HasProjects,
		HasIssues:                settings.HasIssues,
		HasDiscussions:           settings.HasDiscussions,
	}
	return json.Marshal(payload)
}

func DeleteBranchPatch(value bool) []byte {
	if value {
		return []byte(`{"delete_branch_on_merge":true}`)
	}
	return []byte(`{"delete_branch_on_merge":false}`)
}

func normalizeBranchProtectionCurrent(current BranchProtectionCurrent) map[string]any {
	values := map[string]any{
		"enforce_admins":                   enabled(current.EnforceAdmins),
		"required_linear_history":          enabled(current.RequiredLinearHistory),
		"allow_force_pushes":               enabled(current.AllowForcePushes),
		"allow_deletions":                  enabled(current.AllowDeletions),
		"required_conversation_resolution": enabled(current.RequiredConversationResolution),
		"lock_branch":                      enabled(current.LockBranch),
		"block_creations":                  enabled(current.BlockCreations),
		"required_status_checks":           rawValue(current.RequiredStatusChecks),
		"required_pull_request_reviews":    pullRequestValue(current.RequiredPullRequestReviews),
		"restrictions":                     rawValue(current.Restrictions),
	}
	return values
}

func normalizeBranchProtectionTarget(target BranchProtectionDefaults) map[string]any {
	values := map[string]any{
		"enforce_admins":                   target.EnforceAdmins,
		"required_linear_history":          target.RequiredLinearHistory,
		"allow_force_pushes":               target.AllowForcePushes,
		"allow_deletions":                  target.AllowDeletions,
		"required_conversation_resolution": target.RequiredConversationResolution,
		"lock_branch":                      target.LockBranch,
		"block_creations":                  target.BlockCreations,
		"required_status_checks":           rawValue(target.RequiredStatusChecks),
		"required_pull_request_reviews":    pullRequestValue(target.RequiredPullRequestReviews),
		"restrictions":                     rawValue(target.Restrictions),
	}
	return values
}

func pullRequestValue(reviews *PullRequestReviewsDefaults) any {
	if reviews == nil {
		return nil
	}
	return map[string]any{
		"required_approving_review_count": reviews.RequiredApprovingReviewCount,
		"dismiss_stale_reviews":           reviews.DismissStaleReviews,
		"require_code_owner_reviews":      reviews.RequireCodeOwnerReviews,
		"require_last_push_approval":      reviews.RequireLastPushApproval,
	}
}

func rawValue(raw json.RawMessage) any {
	raw = rawOrNull(raw)
	var value any
	if err := json.Unmarshal(raw, &value); err != nil {
		return string(raw)
	}
	return value
}

func rawOrNull(raw json.RawMessage) json.RawMessage {
	if len(raw) == 0 {
		return json.RawMessage("null")
	}
	return raw
}

func enabled(flag *EnabledFlag) bool {
	return flag != nil && flag.Enabled
}

func diffValues(values []struct {
	name string
	got  any
	want any
}) []string {
	diff := make([]string, 0)
	for _, value := range values {
		if !reflect.DeepEqual(value.got, value.want) {
			diff = append(diff, value.name)
		}
	}
	return diff
}
