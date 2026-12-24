package defaults

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"reflect"
	"strings"
	"time"

	"github.com/serverkraken/reusable-workflows/internal/domain"
	"github.com/serverkraken/reusable-workflows/internal/ports"
)

type Request struct {
	CatalogPath string
	Repo        string
	TargetPath  string
	PrevMarker  string
	DryRun      bool
}

type Service struct {
	GitHub ports.RepoDefaultsGitHub
	Store  ports.RepoDefaultsStore
	Now    func() time.Time
}

func (s Service) Apply(ctx context.Context, req Request) (domain.RepoDefaultsResult, error) {
	if err := s.validate(req); err != nil {
		return domain.RepoDefaultsResult{}, err
	}
	cfg, err := s.Store.ReadDefaults(req.CatalogPath)
	if err != nil {
		return domain.RepoDefaultsResult{}, err
	}
	meta, err := s.GitHub.RepoMetadata(ctx, req.Repo)
	if err != nil {
		return domain.RepoDefaultsResult{}, fmt.Errorf("failed to fetch /repos/%s: %w", req.Repo, err)
	}
	if meta.DefaultBranch == "" {
		meta.DefaultBranch = "main"
	}

	res := domain.RepoDefaultsResult{
		DefaultsApplied: !req.DryRun,
		Tier2Applied:    !req.DryRun && req.PrevMarker == "",
	}
	if err := s.applyBranchProtection(ctx, req, cfg, meta, &res); err != nil {
		return domain.RepoDefaultsResult{}, err
	}
	if err := s.applyDeleteBranch(ctx, req, cfg, meta, &res); err != nil {
		return domain.RepoDefaultsResult{}, err
	}
	if err := s.applyTopics(ctx, req, cfg, &res); err != nil {
		return domain.RepoDefaultsResult{}, err
	}
	if err := s.applyTagRuleset(ctx, req, cfg, meta, &res); err != nil {
		return domain.RepoDefaultsResult{}, err
	}
	if req.PrevMarker == "" {
		if err := s.applyTier2(ctx, req, cfg, meta, &res); err != nil {
			return domain.RepoDefaultsResult{}, err
		}
	}
	if err := s.mutateLock(req, &res); err != nil {
		return domain.RepoDefaultsResult{}, err
	}
	return res, nil
}

func (s Service) validate(req Request) error {
	if req.Repo == "" {
		return errors.New("usage: sk-workflows apply-defaults --repo <owner/repo> --target-path <dir>")
	}
	if req.TargetPath == "" {
		return errors.New("usage: sk-workflows apply-defaults --repo <owner/repo> --target-path <dir>")
	}
	if req.CatalogPath == "" {
		return errors.New("catalog path is required")
	}
	if s.GitHub == nil {
		return errors.New("repo-defaults GitHub port not configured")
	}
	if s.Store == nil {
		return errors.New("repo-defaults store port not configured")
	}
	ok, err := s.Store.TargetExists(req.TargetPath)
	if err != nil {
		return err
	}
	if !ok {
		return fmt.Errorf("target path does not exist: %s", req.TargetPath)
	}
	return nil
}

func (s Service) applyBranchProtection(ctx context.Context, req Request, cfg domain.RepoDefaults, meta domain.RepoMetadata, res *domain.RepoDefaultsResult) error {
	current, missing, err := s.GitHub.BranchProtection(ctx, req.Repo, meta.DefaultBranch)
	if err != nil {
		return fmt.Errorf("failed to read branch protection for %s@%s: %w", req.Repo, meta.DefaultBranch, err)
	}
	diff, err := domain.DiffBranchProtection(current, missing, cfg.BranchProtection)
	if err != nil {
		return err
	}
	if diff == "" {
		return nil
	}
	addCategory(req.DryRun, res, "branch_protection")
	protection, err := domain.PreserveOwnerChecks(cfg.BranchProtection, current, missing)
	if err != nil {
		return fmt.Errorf("cannot preserve required status checks: %w", err)
	}
	payload, err := domain.BranchProtectionPayload(protection)
	if err != nil {
		return err
	}
	if req.DryRun {
		res.Notices = append(res.Notices, "::notice::dry-run: would PUT branch protection ("+diff+")")
		return nil
	}
	if err := s.GitHub.UpdateBranchProtection(ctx, req.Repo, meta.DefaultBranch, payload); err != nil {
		return err
	}
	return nil
}

func (s Service) applyDeleteBranch(ctx context.Context, req Request, cfg domain.RepoDefaults, meta domain.RepoMetadata, res *domain.RepoDefaultsResult) error {
	target := cfg.MergeHygiene.DeleteBranchOnMerge
	if meta.DeleteBranchOnMerge == target {
		return nil
	}
	addCategory(req.DryRun, res, "delete_branch_on_merge")
	payload := domain.DeleteBranchPatch(target)
	if req.DryRun {
		res.Notices = append(res.Notices, fmt.Sprintf("::notice::dry-run: would PATCH delete_branch_on_merge=%t", target))
		return nil
	}
	return s.GitHub.PatchRepository(ctx, req.Repo, payload)
}

func (s Service) applyTopics(ctx context.Context, req Request, cfg domain.RepoDefaults, res *domain.RepoDefaultsResult) error {
	current, err := s.GitHub.Topics(ctx, req.Repo)
	if err != nil {
		return fmt.Errorf("failed to read topics for %s: %w", req.Repo, err)
	}
	next := domain.ComputeTopicsUnion(current, cfg.TopicsAdditive)
	if reflect.DeepEqual(current, next) {
		return nil
	}
	addCategory(req.DryRun, res, "topics")
	if req.DryRun {
		payload, err := json.Marshal(next)
		if err != nil {
			return err
		}
		res.Notices = append(res.Notices, "::notice::dry-run: would PUT topics="+string(payload))
		return nil
	}
	return s.GitHub.ReplaceTopics(ctx, req.Repo, next)
}

// applyTagRuleset haelt in Repos mit workflows.package die Release-Tags fest
// (Kern-ADR-0123): das SAN der Signatur haengt am Tag. Ein Ruleset gleichen Namens
// wird per PUT angeglichen, fremde Rulesets bleiben unberuehrt. Ein 403 ist nur in
// privaten Repos ein Plan-Limit und wird gemeldet; in oeffentlichen Repos traegt
// das Ruleset die Unbeweglichkeit der Tags hinter der keyless-Signatur, dort
// bricht das Onboarding ab.
func (s Service) applyTagRuleset(ctx context.Context, req Request, cfg domain.RepoDefaults, meta domain.RepoMetadata, res *domain.RepoDefaultsResult) error {
	target := cfg.TagRuleset
	if target == nil {
		return nil
	}
	optIn, err := s.Store.PackageOptIn(req.TargetPath)
	if err != nil {
		return fmt.Errorf("failed to read workflows.package of %s: %w", req.TargetPath, err)
	}
	if !optIn {
		return nil
	}
	err = s.syncRuleset(ctx, req, *target, res)
	if errors.Is(err, domain.ErrRulesetsForbidden) {
		if !meta.Private {
			return fmt.Errorf("ruleset %s could not be applied to public repo %s: %w", target.Name, req.Repo, err)
		}
		res.Notices = append(res.Notices, "::warning::ruleset "+target.Name+" could not be applied to "+req.Repo+
			": GitHub refuses rulesets here (HTTP 403, e.g. private repo without a matching plan). "+
			"Release tags stay movable until the ruleset is set by hand.")
		return nil
	}
	return err
}

func (s Service) syncRuleset(ctx context.Context, req Request, target domain.Ruleset, res *domain.RepoDefaultsResult) error {
	refs, err := s.GitHub.Rulesets(ctx, req.Repo)
	if err != nil {
		return fmt.Errorf("failed to list rulesets of %s: %w", req.Repo, err)
	}
	payload, err := domain.RulesetPayload(target)
	if err != nil {
		return err
	}
	for _, ref := range refs {
		if ref.Name != target.Name {
			continue
		}
		current, err := s.GitHub.Ruleset(ctx, req.Repo, ref.ID)
		if err != nil {
			return fmt.Errorf("failed to read ruleset %d of %s: %w", ref.ID, req.Repo, err)
		}
		diff, err := domain.DiffRuleset(current, target)
		if err != nil {
			return fmt.Errorf("ruleset %d of %s: %w", ref.ID, req.Repo, err)
		}
		if diff == "" {
			return nil
		}
		addCategory(req.DryRun, res, "tag_ruleset")
		if req.DryRun {
			res.Notices = append(res.Notices, "::notice::dry-run: would PUT ruleset "+target.Name+" ("+diff+")")
			return nil
		}
		return s.GitHub.UpdateRuleset(ctx, req.Repo, ref.ID, payload)
	}
	addCategory(req.DryRun, res, "tag_ruleset")
	if req.DryRun {
		res.Notices = append(res.Notices, "::notice::dry-run: would POST ruleset "+target.Name+" (reason=missing)")
		return nil
	}
	return s.GitHub.CreateRuleset(ctx, req.Repo, payload)
}

func (s Service) applyTier2(ctx context.Context, req Request, cfg domain.RepoDefaults, meta domain.RepoMetadata, res *domain.RepoDefaultsResult) error {
	mergeDiff := domain.DiffMergeHygiene(meta, cfg.MergeHygiene)
	settingsDiff := domain.DiffRepoSettings(meta, cfg.RepoSettings)
	if len(mergeDiff) == 0 && len(settingsDiff) == 0 {
		return nil
	}
	payload, err := domain.MergeAndRepoSettingsPatch(cfg.MergeHygiene, cfg.RepoSettings)
	if err != nil {
		return err
	}
	if req.DryRun {
		if len(mergeDiff) > 0 {
			addCategory(true, res, "merge_hygiene")
		}
		if len(settingsDiff) > 0 {
			addCategory(true, res, "repo_settings")
		}
		res.Notices = append(res.Notices, fmt.Sprintf("::notice::dry-run: would PATCH /repos/%s with %s", req.Repo, payload))
		return nil
	}
	if err := s.GitHub.PatchRepository(ctx, req.Repo, payload); err != nil {
		return err
	}
	if len(mergeDiff) > 0 {
		addCategory(false, res, "merge_hygiene")
	}
	if len(settingsDiff) > 0 {
		addCategory(false, res, "repo_settings")
	}
	return nil
}

func (s Service) mutateLock(req Request, res *domain.RepoDefaultsResult) error {
	exists, err := s.Store.LockExists(req.TargetPath)
	if err != nil {
		return err
	}
	if !exists {
		// Ohne Lock-Datei kann der Marker nicht festgehalten werden — und das
		// war bisher lautlos (Audit H-15). Tier 2 ist zu diesem Zeitpunkt
		// bereits auf GitHub angewandt; der Marker ist genau das, was ihn beim
		// naechsten Lauf davon abhaelt, es erneut zu tun.
		//
		// Folge ohne Hinweis: jeder weitere Sweep wendet Tier 2 wieder an und
		// ueberschreibt dabei die bewussten Aenderungen des Eigentuemers an den
		// Komfortfeldern (Merge-Strategie, has_wiki, has_issues, ...). Die
		// Zusage "owner overrides to comfort fields are respected after the
		// first onboard" waere damit gebrochen, ohne dass es jemand sieht.
		//
		// Nur melden, wenn Tier 2 tatsaechlich lief: wurde ein vorhandener
		// Marker durchgereicht, gab es nichts anzuwenden und nichts zu
		// verlieren.
		if res.Tier2Applied {
			res.Notices = append(res.Notices,
				"::warning::no .github/onboard.lock.json in "+req.TargetPath+": tier-2 defaults were applied to "+
					req.Repo+" but the defaults_applied_at marker could NOT be recorded. "+
					"Every later run will re-apply them and overwrite owner changes to the comfort fields. "+
					"Render the onboarding files first, or re-run once the lock exists.")
		}
		return nil
	}
	marker := req.PrevMarker
	if marker == "" {
		marker = now(s.Now)
	}
	if req.DryRun {
		res.Notices = append(res.Notices, "::notice::dry-run: would mutate lock - schema_version=2, defaults_applied_at="+marker)
		return nil
	}
	return s.Store.UpdateLockDefaultsMarker(req.TargetPath, marker)
}

func addCategory(dryRun bool, res *domain.RepoDefaultsResult, category string) {
	if dryRun {
		res.WouldChange = append(res.WouldChange, category)
	} else {
		res.Modified = append(res.Modified, category)
	}
}

func now(clock func() time.Time) string {
	if clock == nil {
		return time.Now().UTC().Format(time.RFC3339)
	}
	return clock().UTC().Format(time.RFC3339)
}

func CategoriesCSV(categories []string) string {
	return strings.Join(categories, ",")
}
