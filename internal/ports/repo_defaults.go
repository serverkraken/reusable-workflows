package ports

import (
	"context"
	"encoding/json"

	"github.com/serverkraken/reusable-workflows/internal/domain"
)

type RepoDefaultsGitHub interface {
	RepoMetadata(ctx context.Context, repo string) (domain.RepoMetadata, error)
	BranchProtection(ctx context.Context, repo, branch string) (json.RawMessage, bool, error)
	UpdateBranchProtection(ctx context.Context, repo, branch string, payload []byte) error
	Topics(ctx context.Context, repo string) ([]string, error)
	ReplaceTopics(ctx context.Context, repo string, topics []string) error
	PatchRepository(ctx context.Context, repo string, payload []byte) error
	// Rulesets listet nur die Rulesets des Repos selbst, keine der Org.
	// Gibt GitHub sie nicht frei (403), kommt domain.ErrRulesetsForbidden.
	Rulesets(ctx context.Context, repo string) ([]domain.RulesetRef, error)
	Ruleset(ctx context.Context, repo string, id int64) (json.RawMessage, error)
	CreateRuleset(ctx context.Context, repo string, payload []byte) error
	UpdateRuleset(ctx context.Context, repo string, id int64, payload []byte) error
}

type RepoDefaultsStore interface {
	ReadDefaults(catalogPath string) (domain.RepoDefaults, error)
	TargetExists(targetPath string) (bool, error)
	LockExists(targetPath string) (bool, error)
	// PackageOptIn sagt, ob .github/onboard.yml workflows.package enthaelt.
	PackageOptIn(targetPath string) (bool, error)
	UpdateLockDefaultsMarker(targetPath, marker string) error
}
