package utils

import (
	"archive/tar"
	"archive/zip"
	"compress/gzip"
	"os"
	"path/filepath"
	"testing"
)

func TestUnzipRejectsPathTraversal(t *testing.T) {
	root := t.TempDir()
	archivePath := filepath.Join(root, "malicious.zip")
	file, err := os.Create(archivePath)
	if err != nil {
		t.Fatal(err)
	}
	zw := zip.NewWriter(file)
	entry, err := zw.Create("../escaped.txt")
	if err != nil {
		t.Fatal(err)
	}
	if _, err = entry.Write([]byte("not safe")); err != nil {
		t.Fatal(err)
	}
	if err = zw.Close(); err != nil {
		t.Fatal(err)
	}
	if err = file.Close(); err != nil {
		t.Fatal(err)
	}

	if err := Unzip(archivePath, filepath.Join(root, "extract")); err == nil {
		t.Fatal("expected path traversal archive to be rejected")
	}
	if _, err := os.Stat(filepath.Join(root, "escaped.txt")); !os.IsNotExist(err) {
		t.Fatal("archive wrote a file outside the extraction directory")
	}
}

func TestUntarGzRejectsPathTraversal(t *testing.T) {
	root := t.TempDir()
	archivePath := filepath.Join(root, "malicious.tar.gz")
	file, err := os.Create(archivePath)
	if err != nil {
		t.Fatal(err)
	}
	gz := gzip.NewWriter(file)
	tw := tar.NewWriter(gz)
	data := []byte("not safe")
	if err := tw.WriteHeader(&tar.Header{Name: "../escaped.txt", Mode: 0600, Size: int64(len(data)), Typeflag: tar.TypeReg}); err != nil {
		t.Fatal(err)
	}
	if _, err := tw.Write(data); err != nil {
		t.Fatal(err)
	}
	if err := tw.Close(); err != nil {
		t.Fatal(err)
	}
	if err := gz.Close(); err != nil {
		t.Fatal(err)
	}
	if err := file.Close(); err != nil {
		t.Fatal(err)
	}

	if err := UntarGz(archivePath, filepath.Join(root, "extract")); err == nil {
		t.Fatal("expected path traversal archive to be rejected")
	}
	if _, err := os.Stat(filepath.Join(root, "escaped.txt")); !os.IsNotExist(err) {
		t.Fatal("archive wrote a file outside the extraction directory")
	}
}

func TestUnzipAcceptsArchiveRootDirectoryEntry(t *testing.T) {
	root := t.TempDir()
	archivePath := filepath.Join(root, "spotify.spa")
	file, err := os.Create(archivePath)
	if err != nil {
		t.Fatal(err)
	}

	zw := zip.NewWriter(file)
	rootEntry := &zip.FileHeader{Name: "/"}
	rootEntry.SetMode(os.ModeDir | 0755)
	if _, err := zw.CreateHeader(rootEntry); err != nil {
		t.Fatal(err)
	}
	entry, err := zw.Create("app.js")
	if err != nil {
		t.Fatal(err)
	}
	if _, err := entry.Write([]byte("spotify app")); err != nil {
		t.Fatal(err)
	}
	if err := zw.Close(); err != nil {
		t.Fatal(err)
	}
	if err := file.Close(); err != nil {
		t.Fatal(err)
	}

	extractPath := filepath.Join(root, "extract")
	if err := Unzip(archivePath, extractPath); err != nil {
		t.Fatalf("expected harmless ZIP root entry to be accepted: %v", err)
	}
	content, err := os.ReadFile(filepath.Join(extractPath, "app.js"))
	if err != nil {
		t.Fatal(err)
	}
	if string(content) != "spotify app" {
		t.Fatalf("unexpected extracted content: %q", content)
	}
}
