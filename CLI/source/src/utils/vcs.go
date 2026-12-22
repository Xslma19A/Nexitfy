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

var releaseTagPattern = regexp.MustCompile(`^[0-9]+\\.[0-9]+\\.[0-9]+package utils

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

)

type GithubRelease struct {
	TagName string `json:"tag_name"`
	Message string `json:"message"`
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

func FetchLatestTag() (string, error) {
	body, err := readGitHubResponse("https://api.github.com/repos/Xslma19A/Nexitfy/releases/latest")
	if err != nil {
		return "", err
	}

	var release GithubRelease
	if err = json.Unmarshal(body, &release); err != nil {
		return "", fmt.Errorf("invalid GitHub release response: %w", err)
	}
	if !strings.HasPrefix(release.TagName, "v") || len(release.TagName) < 2 {
		if release.Message != "" {
			return "", errors.New("GitHub response: " + release.Message)
		}
		return "", errors.New("GitHub release has an invalid tag name")
	}

	tag := strings.TrimPrefix(release.TagName, "v")
	if !releaseTagPattern.MatchString(tag) {
		return "", errors.New("GitHub release has an unsafe tag name")
	}
	return tag, nil
}

// FetchReleaseAssetSHA256 reads the checksum manifest published with a release.
func FetchReleaseAssetSHA256(tag, assetName string) (string, error) {
	if !releaseTagPattern.MatchString(tag) || filepath.Base(assetName) != assetName || assetName == "" {
		return "", errors.New("invalid release tag or asset name")
	}

	url := "https://github.com/Xslma19A/Nexitfy/releases/download/v" + tag + "/SHA256SUMS"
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
