package cmd

import (
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"io"
	"io/fs"
	"net/http"
	"os"
	"path/filepath"
	"runtime"
	"time"

	"github.com/Xslma19A/Nexitfy/CLI/src/utils"
)

const maxReleaseAssetSize int64 = 100 << 20

func Update(currentVersion string) bool {
	releaseTag, tagName, err := utils.FetchLatestCLIRelease()
	if err != nil {
		utils.PrintError("Cannot fetch latest release info")
		utils.PrintError(err.Error())
		return false
	}
	if currentVersion == tagName {
		utils.PrintSuccess("Nexitfy is up-to-date.")
		return false
	}

	assetName := "nexitfy-" + tagName + "-" + runtime.GOOS + "-"
	if runtime.GOARCH == "386" && runtime.GOOS == "windows" {
		assetName += "x32"
	} else if runtime.GOARCH == "arm64" {
		assetName += "arm64"
	} else if runtime.GOOS == "windows" {
		assetName += "x64"
	} else {
		assetName += "amd64"
	}

	extension := ".tar.gz"
	if runtime.GOOS == "windows" {
		extension = ".zip"
	}
	assetName += extension
	assetURL := "https://github.com/Xslma19A/Nexitfy/releases/download/" + releaseTag + "/" + assetName

	expectedSHA256, err := utils.FetchReleaseAssetSHA256(releaseTag, assetName)
	if err != nil {
		utils.PrintError("Cannot verify the Nexitfy update; refusing to install it.")
		utils.PrintError(err.Error())
		return false
	}

	spinner, _ := utils.Spinner.Start("Downloading Nexitfy")
	client := &http.Client{Timeout: 2 * time.Minute}
	resp, err := client.Get(assetURL)
	if err != nil {
		spinner.Fail("Failed to download Nexitfy")
		utils.PrintError(err.Error())
		return false
	}
	defer resp.Body.Close()

	if resp.StatusCode != http.StatusOK {
		spinner.Fail("Failed to download Nexitfy")
		utils.PrintError(fmt.Sprintf("unexpected HTTP status: %s for %s", resp.Status, assetURL))
		return false
	}
	if resp.ContentLength > maxReleaseAssetSize {
		spinner.Fail("Failed to download Nexitfy")
		utils.PrintError("Release asset exceeds the 100 MiB download limit.")
		return false
	}

	archive, err := os.CreateTemp("", "nexitfy-update-*"+extension)
	if err != nil {
		spinner.Fail("Failed to prepare update")
		utils.PrintError(err.Error())
		return false
	}
	archivePath := archive.Name()
	defer os.Remove(archivePath)

	hasher := sha256.New()
	written, copyErr := io.Copy(io.MultiWriter(archive, hasher), io.LimitReader(resp.Body, maxReleaseAssetSize+1))
	closeErr := archive.Close()
	if copyErr != nil || closeErr != nil {
		spinner.Fail("Failed to download Nexitfy")
		if copyErr != nil {
			utils.PrintError(copyErr.Error())
		} else {
			utils.PrintError(closeErr.Error())
		}
		return false
	}
	if written > maxReleaseAssetSize {
		spinner.Fail("Failed to download Nexitfy")
		utils.PrintError("Release asset exceeds the 100 MiB download limit.")
		return false
	}
	actualSHA256 := hex.EncodeToString(hasher.Sum(nil))
	if actualSHA256 != expectedSHA256 {
		spinner.Fail("Release checksum verification failed")
		utils.PrintError("The downloaded archive does not match the SHA256SUMS published with this release.")
		return false
	}
	spinner.Success("Downloaded and verified Nexitfy")

	exe, err := os.Executable()
	if err != nil {
		utils.PrintError(err.Error())
		return false
	}
	exe, err = filepath.EvalSymlinks(exe)
	if err != nil {
		utils.PrintError(err.Error())
		return false
	}
	exeDir := filepath.Dir(exe)

	stageDir, err := os.MkdirTemp(exeDir, ".nexitfy-update-*")
	if err != nil {
		utils.PrintError("Cannot create a safe staging directory next to Nexitfy: " + err.Error())
		return false
	}
	defer os.RemoveAll(stageDir)

	if runtime.GOOS == "windows" {
		err = utils.Unzip(archivePath, stageDir)
	} else {
		err = utils.UntarGz(archivePath, stageDir)
	}
	if err != nil {
		utils.PrintError("Update archive extraction failed: " + err.Error())
		return false
	}

	newExecutableName := "nexitfy"
	if runtime.GOOS == "windows" {
		newExecutableName += ".exe"
	}
	stagedExe := filepath.Join(stageDir, newExecutableName)
	stagedInfo, err := os.Lstat(stagedExe)
	if err != nil || !stagedInfo.Mode().IsRegular() {
		utils.PrintError("The verified archive does not contain a regular Nexitfy executable.")
		return false
	}

	// The CLI calls these helpers while applying Spotify modifications. Refuse
	// an incomplete release before replacing the currently installed executable.
	stagedJsHelper := filepath.Join(stageDir, "jsHelper")
	if err := validateJsHelperDirectory(stagedJsHelper); err != nil {
		utils.PrintError("The verified Nexitfy archive has incomplete jsHelper assets: " + err.Error())
		return false
	}

	exeOld := exe + ".old"
	utils.CheckExistAndDelete(exeOld)
	if err = os.Rename(exe, exeOld); err != nil {
		permissionError(err)
		return false
	}
	if err = os.Rename(stagedExe, exe); err != nil {
		_ = os.Rename(exeOld, exe)
		permissionError(err)
		return false
	}

	cssPath := filepath.Join(exeDir, "css-map.json")
	cssOld := cssPath + ".old"
	cssHadOriginal := false
	cssTouched := false

	rollbackExecutableAndCSS := func() {
		_ = os.Remove(exe)
		_ = os.Rename(exeOld, exe)
		if cssTouched {
			_ = os.Remove(cssPath)
			if cssHadOriginal {
				_ = os.Rename(cssOld, cssPath)
			}
		}
	}

	// Keep the runtime CSS map in sync with the executable when the release ships it.
	stagedCSS := filepath.Join(stageDir, "css-map.json")
	if cssInfo, statErr := os.Lstat(stagedCSS); statErr == nil && cssInfo.Mode().IsRegular() {
		utils.CheckExistAndDelete(cssOld)
		if _, statErr := os.Lstat(cssPath); statErr == nil {
			if err = os.Rename(cssPath, cssOld); err != nil {
				rollbackExecutableAndCSS()
				permissionError(err)
				return false
			}
			cssHadOriginal = true
		} else if !os.IsNotExist(statErr) {
			rollbackExecutableAndCSS()
			utils.PrintError("Cannot inspect the existing CSS map: " + statErr.Error())
			return false
		}
		cssTouched = true
		if err = os.Rename(stagedCSS, cssPath); err != nil {
			rollbackExecutableAndCSS()
			permissionError(err)
			return false
		}
	}

	// Replace jsHelper as a directory so the installed executable and its
	// runtime JavaScript helpers always come from the same verified release.
	jsHelperPath := filepath.Join(exeDir, "jsHelper")
	jsHelperBackup := filepath.Join(stageDir, "jsHelper.previous")
	hadJsHelper := false
	if _, statErr := os.Lstat(jsHelperPath); statErr == nil {
		if err = os.Rename(jsHelperPath, jsHelperBackup); err != nil {
			rollbackExecutableAndCSS()
			permissionError(err)
			return false
		}
		hadJsHelper = true
	} else if !os.IsNotExist(statErr) {
		rollbackExecutableAndCSS()
		utils.PrintError("Cannot inspect the installed jsHelper directory: " + statErr.Error())
		return false
	}

	if err = os.Rename(stagedJsHelper, jsHelperPath); err != nil {
		if hadJsHelper {
			if restoreErr := os.Rename(jsHelperBackup, jsHelperPath); restoreErr != nil {
				utils.PrintError("Failed to restore the previous jsHelper directory: " + restoreErr.Error())
			}
		}
		rollbackExecutableAndCSS()
		permissionError(err)
		return false
	}

	utils.CheckExistAndDelete(exeOld)
	if cssTouched && cssHadOriginal {
		utils.CheckExistAndDelete(cssOld)
	}

	// Bring any newly bundled defaults into the install without overwriting
	// user-managed themes, extensions, or custom apps.
	for _, directory := range []string{"Themes", "Extensions", "CustomApps"} {
		source := filepath.Join(stageDir, directory)
		destination := filepath.Join(exeDir, directory)
		if err := copyMissingDirectory(source, destination); err != nil {
			utils.PrintWarning(fmt.Sprintf("Could not add bundled %s resources: %v", directory, err))
		}
	}

	utils.PrintSuccess("Updated Nexitfy executable and runtime assets")
	utils.PrintSuccess("Successfully updated Nexitfy to v" + tagName)
	return true
}

func copyMissingDirectory(source, destination string) error {
	info, err := os.Lstat(source)
	if os.IsNotExist(err) {
		return nil
	}
	if err != nil {
		return err
	}
	if !info.IsDir() {
		return fmt.Errorf("resource source is not a directory")
	}

	return filepath.WalkDir(source, func(current string, entry fs.DirEntry, walkErr error) error {
		if walkErr != nil {
			return walkErr
		}

		relative, err := filepath.Rel(source, current)
		if err != nil {
			return err
		}
		target := destination
		if relative != "." {
			target = filepath.Join(destination, relative)
		}

		if entry.IsDir() {
			if targetInfo, statErr := os.Lstat(target); statErr == nil {
				if !targetInfo.IsDir() {
					return filepath.SkipDir
				}
			} else if !os.IsNotExist(statErr) {
				return statErr
			}
			return os.MkdirAll(target, 0700)
		}

		fileInfo, err := entry.Info()
		if err != nil {
			return err
		}
		if !fileInfo.Mode().IsRegular() {
			return fmt.Errorf("resource contains a non-regular file: %s", relative)
		}

		if _, err := os.Lstat(target); err == nil {
			return nil
		} else if !os.IsNotExist(err) {
			return err
		}
		if err := os.MkdirAll(filepath.Dir(target), 0700); err != nil {
			return err
		}

		sourceFile, err := os.Open(current)
		if err != nil {
			return err
		}

		targetFile, err := os.OpenFile(target, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0600)
		if err != nil {
			_ = sourceFile.Close()
			if os.IsExist(err) {
				return nil
			}
			return err
		}
		_, copyErr := io.Copy(targetFile, sourceFile)
		sourceCloseErr := sourceFile.Close()
		targetCloseErr := targetFile.Close()
		if copyErr != nil {
			_ = os.Remove(target)
			return copyErr
		}
		if sourceCloseErr != nil {
			_ = os.Remove(target)
			return sourceCloseErr
		}
		if targetCloseErr != nil {
			_ = os.Remove(target)
			return targetCloseErr
		}
		return nil
	})
}

func validateJsHelperDirectory(path string) error {
	info, err := os.Lstat(path)
	if err != nil {
		return fmt.Errorf("jsHelper directory is missing: %w", err)
	}
	if !info.IsDir() {
		return fmt.Errorf("jsHelper path is not a directory")
	}

	requiredFiles := []string{
		"homeConfig.js",
		"expFeatures.js",
		"sidebarConfig.js",
		"spicetifyWrapper.js",
	}
	for _, name := range requiredFiles {
		fileInfo, err := os.Lstat(filepath.Join(path, name))
		if err != nil {
			return fmt.Errorf("%s is missing: %w", name, err)
		}
		if !fileInfo.Mode().IsRegular() {
			return fmt.Errorf("%s is not a regular file", name)
		}
	}
	return nil
}

func permissionError(err error) {
	utils.PrintInfo("If fatal error is \"Permission denied\", please check read/write permission of Nexitfy executable directory.")
	utils.PrintInfo("However, if you used a package manager to install Nexitfy, please upgrade by using the same package manager.")
	utils.Fatal(err)
}
