package cmd

import (
	"os"
	"path/filepath"
	"testing"
)

func TestValidateJsHelperDirectory(t *testing.T) {
	dir := t.TempDir()
	requiredFiles := []string{
		"homeConfig.js",
		"expFeatures.js",
		"sidebarConfig.js",
		"spicetifyWrapper.js",
	}

	for _, name := range requiredFiles {
		if err := os.WriteFile(filepath.Join(dir, name), []byte("// test"), 0600); err != nil {
			t.Fatalf("write %s: %v", name, err)
		}
	}

	if err := validateJsHelperDirectory(dir); err != nil {
		t.Fatalf("expected complete jsHelper directory to pass validation: %v", err)
	}

	if err := os.Remove(filepath.Join(dir, "expFeatures.js")); err != nil {
		t.Fatalf("remove required helper: %v", err)
	}
	if err := validateJsHelperDirectory(dir); err == nil {
		t.Fatal("expected validation to fail when a required helper is missing")
	}
}

func TestValidateJsHelperDirectoryRejectsNonDirectory(t *testing.T) {
	file := filepath.Join(t.TempDir(), "jsHelper")
	if err := os.WriteFile(file, []byte("not a directory"), 0600); err != nil {
		t.Fatalf("write test file: %v", err)
	}

	if err := validateJsHelperDirectory(file); err == nil {
		t.Fatal("expected validation to reject a non-directory path")
	}
}
