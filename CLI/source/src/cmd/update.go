package cmd

import (
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"io"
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

	// Keep the runtime CSS map in sync with the executable when the release ships it.
	stagedCSS := filepath.Join(stageDir, "css-map.json")
	if cssInfo, statErr := os.Lstat(stagedCSS); statErr == nil && cssInfo.Mode().IsRegular() {
		cssPath := filepath.Join(exeDir, "css-map.json")
		cssOld := cssPath + ".old"
		utils.CheckExistAndDelete(cssOld)
		if _, statErr := os.Lstat(cssPath); statErr == nil {
			if err = os.Rename(cssPath, cssOld); err != nil {
				_ = os.Remove(exe)
				_ = os.Rename(exeOld, exe)
				permissionError(err)
				return false
			}
		}
		if err = os.Rename(stagedCSS, cssPath); err != nil {
			_ = os.Remove(exe)
			_ = os.Rename(exeOld, exe)
			_ = os.Rename(cssOld, cssPath)
			permissionError(err)
			return false
		}
		utils.CheckExistAndDelete(cssOld)
	}

	utils.CheckExistAndDelete(exeOld)
	utils.PrintSuccess("Successfully updated Nexitfy to v" + tagName)
	return true
}

func permissionError(err error) {
	utils.PrintInfo("If fatal error is \"Permission denied\", please check read/write permission of Nexitfy executable directory.")
	utils.PrintInfo("However, if you used a package manager to install Nexitfy, please upgrade by using the same package manager.")
	utils.Fatal(err)
}
