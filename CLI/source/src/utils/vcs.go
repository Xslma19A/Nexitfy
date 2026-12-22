package utils

import (
	"bufio"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"path/filepath"
	"regexp"
	"strings"
	"time"
)

const maxReleaseMetadataSize = 1 << 20

var releaseTagPattern = regexp.MustCompile("^[0-9]+\\.[0-9]+\\.[0-9]+$")

type GithubRelease struct {
	TagName    string `json:"tag_name"`
	Message    string `json:"message"`
	Draft      bool   `json:"draft"`
	Prerelease bool   `json:"prerelease"`
}

var githubHTTPClient = &http.Client{Timeout: 20 * time.Second}

func readGitHubResponse(url string) ([]byte, error) {
	req, err := http.NewRequest(http.MethodGet, url, nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("Accept", "application/vnd.github+json")
	req.Header.Set("User-Agent", "Nexitfy")
	res, err := githubHTTPClient.Do(req)
	if err != nil {
		return nil, err
	}
	defer res.Body.Close()

	if res.StatusCode != http.StatusOK {
		body, _ := io.ReadAll(io.LimitReader(res.Body, 4096))
		return nil, fmt.Errorf("GitHub returned %s: %s", res.Status, strings.TrimSpace(string(body)))
	}

	body, err := io.ReadAll(io.LimitReader(res.Body, maxReleaseMetadataSize+1))
	if err != nil {
		return nil, err
	}
	if len(body) > maxReleaseMetadataSize {
		return nil, errors.New("GitHub release metadata exceeds the allowed size")
	}
	return body, nil
}

// FetchLatestCLIRelease returns the newest stable Nexitfy CLI release tag and
// its semantic version. CLI and Marketplace releases intentionally use separate
// tag namespaces so either product can be updated independently.
func FetchLatestCLIRelease() (string, string, error) {
	body, err := readGitHubResponse("https://api.github.com/repos/Xslma19A/Nexitfy/releases?per_page=100")
	if err != nil {
		return "", "", err
	}

	var releases []GithubRelease
	if err = json.Unmarshal(body, &releases); err != nil {
		return "", "", fmt.Errorf("invalid GitHub releases response: %w", err)
	}

	// Prefer the independent CLI release stream. Fall back to the old vX.Y.Z
	// stream only for installations made before independent releases existed.
	for _, prefix := range []string{"cli-v", "v"} {
		for _, release := range releases {
			if release.Draft || release.Prerelease || !strings.HasPrefix(release.TagName, prefix) {
				continue
			}
			version := strings.TrimPrefix(release.TagName, prefix)
			if releaseTagPattern.MatchString(version) {
				return release.TagName, version, nil
			}
		}
	}
	return "", "", errors.New("no stable Nexitfy CLI release was found on GitHub")
}

// FetchLatestTag retains the version-only API used by the update notification.
func FetchLatestTag() (string, error) {
	_, version, err := FetchLatestCLIRelease()
	return version, err
}

// FetchReleaseAssetSHA256 reads the checksum manifest published with a release.
func FetchReleaseAssetSHA256(releaseTag, assetName string) (string, error) {
	version := strings.TrimPrefix(releaseTag, "cli-v")
	version = strings.TrimPrefix(version, "v")
	if !releaseTagPattern.MatchString(version) ||
		(!strings.HasPrefix(releaseTag, "cli-v") && !strings.HasPrefix(releaseTag, "v")) ||
		filepath.Base(assetName) != assetName || assetName == "" {
		return "", errors.New("invalid release tag or asset name")
	}

	url := "https://github.com/Xslma19A/Nexitfy/releases/download/" + releaseTag + "/SHA256SUMS"
	body, err := readGitHubResponse(url)
	if err != nil {
		return "", fmt.Errorf("could not fetch release checksums: %w", err)
	}

	scanner := bufio.NewScanner(strings.NewReader(string(body)))
	for scanner.Scan() {
		fields := strings.Fields(scanner.Text())
		if len(fields) < 2 {
			continue
		}
		name := strings.TrimPrefix(fields[1], "*")
		if name != assetName {
			continue
		}
		sum := strings.ToLower(fields[0])
		decoded, decodeErr := hex.DecodeString(sum)
		if decodeErr != nil || len(decoded) != 32 {
			return "", fmt.Errorf("invalid SHA-256 entry for %s", assetName)
		}
		return sum, nil
	}
	if err := scanner.Err(); err != nil {
		return "", err
	}
	return "", fmt.Errorf("checksum for %s was not found in SHA256SUMS", assetName)
}
