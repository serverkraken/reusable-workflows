// Package imagescope embeds the same offline planner as the CI selector.
package imagescope

import (
	"context"
	_ "embed"
	"io"
	"os/exec"
)

//go:embed plan.py
var planner string

// Preview runs without network access or loading Python modules from the checkout.
func Preview(ctx context.Context, repo, base, format string, out, errOut io.Writer) error {
	cmd := exec.CommandContext(ctx, "python3", "-I", "-c", planner, repo, base, format)
	cmd.Stdout, cmd.Stderr = out, errOut
	return cmd.Run()
}
