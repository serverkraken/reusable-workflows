package ports

import "context"

type TemplateExecutor interface {
	CheckCallers(ctx context.Context, catalog, stage string) error
	Execute(ctx context.Context, templatePath, outputPath, contextPath string) error
}
