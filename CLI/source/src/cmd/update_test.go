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

func TestCopyMissingDirectoryPreservesExistingFilesAndAddsMissing(t *testing.T) {
	root := t.TempDir()
	source := filepath.Join(root, "release")
	destination := filepath.Join(root, "installed")

	if err := os.MkdirAll(filepath.Join(source, "SpicetifyDefault"), 0700); err != nil {
		t.Fatalf("create source theme: %v", err)
	}
	if err := os.WriteFile(filepath.Join(source, "SpicetifyDefault", "color.ini"), []byte("release colors"), 0600); err != nil {
		t.Fatalf("write bundled color.ini: %v", err)
	}
	if err := os.WriteFile(filepath.Join(source, "SpicetifyDefault", "user.css"), []byte("bundled css"), 0600); err != nil {
		t.Fatalf("write bundled user.css: %v", err)
	}
	if err := os.MkdirAll(filepath.Join(destination, "SpicetifyDefault"), 0700); err != nil {
		t.Fatalf("create installed theme: %v", err)
	}
	if err := os.WriteFile(filepath.Join(destination, "SpicetifyDefault", "color.ini"), []byte("user colors"), 0600); err != nil {
		t.Fatalf("write user color.ini: %v", err)
	}

	if err := copyMissingDirectory(source, destination); err != nil {
		t.Fatalf("merge bundled resources: %v", err)
	}

	existing, err := os.ReadFile(filepath.Join(destination, "SpicetifyDefault", "color.ini"))
	if err != nil {
		t.Fatalf("read existing user file: %v", err)
	}
	if string(existing) != "user colors" {
		t.Fatalf("existing user file was overwritten: %q", existing)
	}

	added, err := os.ReadFile(filepath.Join(destination, "SpicetifyDefault", "user.css"))
	if err != nil {
		t.Fatalf("read copied bundled file: %v", err)
	}
	if string(added) != "bundled css" {
		t.Fatalf("unexpected copied resource: %q", added)
	}
}

func TestCopyMissingDirectoryIgnoresMissingSource(t *testing.T) {
	destination := filepath.Join(t.TempDir(), "installed")
	if err := copyMissingDirectory(filepath.Join(t.TempDir(), "missing"), destination); err != nil {
		t.Fatalf("missing optional resource directory should be ignored: %v", err)
	}
	if _, err := os.Stat(destination); !os.IsNotExist(err) {
		t.Fatalf("destination should not be created for missing source, got err=%v", err)
	}
}
