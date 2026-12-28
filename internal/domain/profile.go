package domain

type Profile struct {
	SchemaVersion  int              `json:"schema_version"`
	TargetRepo     string           `json:"target_repo"`
	DefaultBranch  string           `json:"default_branch"`
	CurrentVersion string           `json:"current_version"`
	Monorepo       bool             `json:"monorepo"`
	Components     []Component      `json:"components"`
	LegacyCI       []LegacyCI       `json:"legacy_ci"`
	Topics         []string         `json:"topics"`
	Warnings       []Warning        `json:"warnings"`
	GitOps         *GitOpsSignal    `json:"gitops,omitempty"`
	ManifestSHA256 string           `json:"manifest_sha256,omitempty"`
	Workflows      *WorkflowsSpec   `json:"workflows,omitempty"`
	Release        *ReleaseSpec     `json:"release,omitempty"`
	Consumers      []GitOpsConsumer `json:"gitops_consumers,omitempty"`
	IaC            *IaCSignal       `json:"iac,omitempty"`
	Shell          *ShellSignal     `json:"shell,omitempty"`
	MiseCI         bool             `json:"mise_ci,omitempty"`
	// CI wird nur emittiert, wenn das Manifest den Block `ci` hat. Ohne Block
	// bleibt das Profil-JSON jedes bestehenden Adopters byte-identisch.
	CI *CISpec `json:"ci,omitempty"`
}

// CISpec ist die Freigabe des Adopters fuer die Katalog-Atome und optional
// einen eigenen mise-Task. Atoms ist nie nil: eine leere Freigabe wird als
// `[]` emittiert. Zeiger, weil 0 als Schwelle gueltig ist und sich von
// "nicht gesetzt" unterscheiden muss.
//
// Die vier Schalter (tools_from_mise, cargo_*) sind bool mit `omitempty`:
// ohne sie bleibt das Profil byte-gleich. Das Template fragt mit `has`.
type CISpec struct {
	Atoms                    []string `json:"atoms"`
	IntegrationTask          string   `json:"integration_task,omitempty"`
	ImageScope               string   `json:"image_scope,omitempty"`
	ImageLab                 bool     `json:"image_lab,omitempty"`
	MiseTask                 string   `json:"mise_task,omitempty"`
	CoverageThreshold        *int     `json:"coverage_threshold,omitempty"`
	ToolsFromMise            bool     `json:"tools_from_mise,omitempty"`
	CargoWorkspace           bool     `json:"cargo_workspace,omitempty"`
	CargoLocked              bool     `json:"cargo_locked,omitempty"`
	CargoIncludeDependencies bool     `json:"cargo_include_dependencies,omitempty"`
	CargoAllTargets          bool     `json:"cargo_all_targets,omitempty"`
}

type Component struct {
	CoverageSource     string        `json:"coverage_source,omitempty"`
	CoverageThreshold  *int          `json:"coverage_threshold,omitempty"`
	TestTimeoutMinutes int           `json:"test_timeout_minutes,omitempty"`
	Path               string        `json:"path"`
	Languages          []string      `json:"languages"`
	PrimaryLanguage    string        `json:"primary_language"`
	ReleasePleaseType  string        `json:"release_please_type"`
	Role               string        `json:"role"`
	Dockerfiles        []Dockerfile  `json:"dockerfiles"`
	ReleaseSignals     ReleaseSignal `json:"release_signals"`
	CGO                bool          `json:"cgo"`
	Unittest           bool          `json:"unittest,omitempty"`
	Version            string        `json:"version,omitempty"`
	AppVersion         bool          `json:"app_version,omitempty"`
}

type Dockerfile struct {
	Path            string   `json:"path"`
	ImageName       string   `json:"image_name"`
	ImageNameSource string   `json:"image_name_source"`
	ReleaseEligible bool     `json:"release_eligible"`
	Context         string   `json:"context,omitempty"`
	BuildArgs       []string `json:"build_args,omitempty"`
	Platforms       string   `json:"platforms,omitempty"`
	// Scanners and UploadSARIF feed the per-image scan job. They are pointers
	// to nothing but the atom's own defaults when unset, so omitting them keeps
	// every existing adopter's render byte-identical.
	Scanners    string `json:"scanners,omitempty"`
	UploadSARIF *bool  `json:"upload_sarif,omitempty"`
	// Severity and FailOnFindings configure the GATE rather than the scan:
	// which findings count, and whether they stop the release. Same
	// emitted-only-when-set rule as the two above.
	Severity       string `json:"severity,omitempty"`
	FailOnFindings *bool  `json:"fail_on_findings,omitempty"`
}

type ReleaseSignal struct {
	GoReleaserConfig *string `json:"goreleaser_config"`
	ChartYAML        *string `json:"chart_yaml"`
	FlutterAndroid   bool    `json:"flutter_android"`
}

type LegacyCI struct {
	Path       string   `json:"path"`
	Summary    string   `json:"summary"`
	ReplacedBy []string `json:"replaced_by"`
}

type Warning struct {
	Code            string `json:"code"`
	Path            string `json:"path,omitempty"`
	PrimaryLanguage string `json:"primary_language,omitempty"`
	Message         string `json:"message"`
}

type GitOpsSignal struct {
	ManifestPaths       []string `json:"manifests_paths"`
	HasKubeLinterConfig bool     `json:"has_kube_linter_config"`
	HasGitleaksConfig   bool     `json:"has_gitleaks_config"`
	SOPS                bool     `json:"sops"`
}

// IaCSignal listet die OpenTofu-Stacks eines Repos. `omitempty` am Profilfeld
// ist Pflicht: ohne .tf-Dateien darf der Schluessel gar nicht erscheinen,
// sonst aendert sich das gerenderte Profil-JSON jedes bestehenden Adopters.
type IaCSignal struct {
	Directories []string `json:"directories"`
}

// ShellSignal listet Globs auf die Shell-Skripte eines Repos, nicht die
// Einzeldateien: eine neue Datei in scripts/ soll das Profil NICHT aendern
// und damit auch keinen Drift ausloesen.
type ShellSignal struct {
	Paths []string `json:"paths"`
}

type LegacyOutputs struct {
	Language       string
	ReleaseType    string
	CurrentVersion string
	DefaultBranch  string
}

type WorkflowsSpec struct {
	E2E     *E2ESpec     `json:"e2e,omitempty"`
	Package *PackageSpec `json:"package,omitempty"`
}

// PackageSpec beschreibt ein Arena-Spiel-Repo: zwei Images (Spiel, Adapter) und
// ein Paket-Manifest, gebaut und signiert vom Katalog-Workflow package.yml.
// Die Dockerfiles gehoeren diesem Workflow, nicht der Komponentenkette.
type PackageSpec struct {
	Game                    string        `json:"game"`
	Signing                 string        `json:"signing"`
	Manifest                string        `json:"manifest"`
	Platforms               string        `json:"platforms,omitempty"`
	KeyFile                 string        `json:"key_file,omitempty"`
	AdapterBuildSecretRepos string        `json:"adapter_build_secret_repos,omitempty"`
	Images                  PackageImages `json:"images"`
}

type PackageImages struct {
	Game    ImageSpec `json:"game"`
	Adapter ImageSpec `json:"adapter"`
}

// ImageSpec nennt Dockerfile und Build-Kontext eines Paket-Images. Der Kontext
// ist nie leer: der Parser setzt das Verzeichnis des Dockerfiles ein.
type ImageSpec struct {
	Dockerfile string `json:"dockerfile"`
	Context    string `json:"context"`
}

type E2ESpec struct {
	Script   string `json:"script"`
	Schedule string `json:"schedule,omitempty"`
}

type ReleaseSpec struct {
	DispatchTrigger bool `json:"dispatch_trigger"`
	Badges          bool `json:"badges,omitempty"`
	// PrereleaseBranch bleibt leer, wenn das Manifest nichts sagt. Die Vorgabe
	// `develop` setzt das Template — so bleibt im Profil sichtbar, was der
	// Adopter WIRKLICH geschrieben hat, und bestehende Goldens aendern sich
	// nicht (Audit J-25).
	PrereleaseBranch string         `json:"prerelease_branch,omitempty"`
	ChartPins        *ChartPinsSpec `json:"chart_pins,omitempty"`
}

// ChartPinsSpec drives the chart-image-bump job: after a release built new
// images, their tags are pinned in the chart that ships in the same repo.
type ChartPinsSpec struct {
	Values string `json:"values"`
	Key    string `json:"key"`
}

type GitOpsConsumer struct {
	Repo  string   `json:"repo"`
	Scope []string `json:"scope,omitempty"`
	Mode  string   `json:"mode"`
}
