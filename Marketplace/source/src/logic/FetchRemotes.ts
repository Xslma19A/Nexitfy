import { t } from "i18next";

import frozenCatalogData from "../../resources/frozen-catalog.json";
import { ITEMS_PER_REQUEST } from "../constants";
import type { CardItem, RepoSearchItem, RepoTopic, Snippet } from "../types/marketplace-types";
import { manifestSchema } from "./Schemas";
import { marketplaceStorage } from "./Storage";
import { isBlacklisted, processAuthors } from "./Utils";

type FrozenRepository = RepoSearchItem & {
  snapshot_commit: string;
  manifests: Record<string, any>[];
};

type FrozenCatalog = {
  schema_version: number;
  snapshot_at: string;
  snapshot_source_commit: string;
  topics: Record<RepoTopic, string[]>;
  repositories: Record<string, FrozenRepository>;
  blacklist: string[];
  snippets: Snippet[];
};

const frozenCatalog = frozenCatalogData as unknown as FrozenCatalog;

// https://docs.github.com/en/github/searching-for-information-on-github/searching-on-github/searching-for-repositories#search-by-topic
// https://docs.github.com/en/rest/reference/search#search-repositories

/**
 * Read repository cards from the checked-in snapshot captured by the freeze workflow.
 * This intentionally makes no repository-search requests at runtime.
 */
export async function getTaggedRepos(tag: RepoTopic, page = 1, BLACKLIST: string[] = [], showArchived = false, sortMode = "stars") {
  const allRepos = (frozenCatalog.topics[tag] || [])
    .map((fullName) => frozenCatalog.repositories[fullName.toLowerCase()])
    .filter((repo): repo is FrozenRepository => Boolean(repo))
    .filter((repo) => !isBlacklisted(repo.html_url, BLACKLIST) && (showArchived || !repo.archived));

  allRepos.sort((a, b) => {
    if (sortMode === "newest" || sortMode === "lastUpdated") {
      return new Date(b.updated_at).getTime() - new Date(a.updated_at).getTime();
    }
    if (sortMode === "oldest" || sortMode === "mostStale") {
      return new Date(a.updated_at).getTime() - new Date(b.updated_at).getTime();
    }
    return b.stargazers_count - a.stargazers_count;
  });

  const currentPage = Math.max(1, page || 1);
  const startIndex = (currentPage - 1) * ITEMS_PER_REQUEST;
  const items = allRepos.slice(startIndex, startIndex + ITEMS_PER_REQUEST);
  return {
    total_count: allRepos.length,
    page_count: items.length,
    items
  };
}

/**
 * Work out which page of search results to request next.
 * Page 0 omits the `page` param, so GitHub returns page 1, and the next page is 2.
 * @param page The page just requested
 * @param pageOfRepos That page's results from getTaggedRepos
 * @returns The next page number, or null once every result has been loaded
 */
export function getNextPage(page: number, pageOfRepos: { page_count: number; total_count: number }) {
  const currentPage = page > 0 ? page : 1;
  // Count the unfiltered items, since the blacklist filter shrinks `items`
  const soFarResults = ITEMS_PER_REQUEST * (currentPage - 1) + pageOfRepos.page_count;
  return soFarResults < pageOfRepos.total_count ? currentPage + 1 : null;
}

/**
 * Return the manifest captured in the frozen catalog. Each manifest's branch
 * field has already been replaced with the exact commit SHA used for the snapshot.
 */
function getRepoManifest(user: string, repo: string, _branch: string): Promise<Record<string, any>[]> {
  const frozenRepository = frozenCatalog.repositories[`${user}/${repo}`.toLowerCase()];
  return Promise.resolve(frozenRepository?.manifests || []);
}

// TODO: can we add a return type here?
/**
 * Fetch extensions from a repo and format data for generating cards
 * @param contents_url The repo's GitHub API contents_url (e.g. "https://api.github.com/repos/theRealPadster/spicetify-hide-podcasts/contents/{+path}")
 * @param branch The repo's default branch (e.g. main or master)
 * @param stars The number of stars the repo has
 * @param hideInstalled Whether to hide installed items or not (defaults to `false`)
 * @returns Extension info for card (or null)
 */
export async function fetchExtensionManifest(contents_url: string, branch: string, stars: number, hideInstalled = false) {
  try {
    // TODO: use the original search full_name ("theRealPadster/spicetify-hide-podcasts") or something to get the url better?
    const regex_result = contents_url.match(/https:\/\/api\.github\.com\/repos\/(?<user>.+)\/(?<repo>.+)\/contents/);
    // TODO: err handling?
    if (!regex_result?.groups) return null;
    const { user, repo } = regex_result.groups;

    const manifests = await getRepoManifest(user, repo, branch);

    // Manifest is initially parsed
    const parsedManifests: CardItem[] = manifests.reduce<CardItem[]>((accum, manifest) => {
      // Check if manifest object is designated for Extensions
      if (manifest?.name && manifest.description && manifest.main) {
        const selectedBranch = manifest.branch || branch;
        const item = {
          manifest,
          title: manifest.name,
          subtitle: manifest.description,
          authors: processAuthors(manifest.authors, user),
          user,
          repo,
          branch: selectedBranch,

          imageURL: manifest.preview?.startsWith("http")
            ? manifest.preview
            : `https://raw.githubusercontent.com/${user}/${repo}/${selectedBranch}/${manifest.preview}`,
          extensionURL: manifest.main.startsWith("http")
            ? manifest.main
            : `https://raw.githubusercontent.com/${user}/${repo}/${selectedBranch}/${manifest.main}`,
          readmeURL: manifest.readme?.startsWith("http")
            ? manifest.readme
            : `https://raw.githubusercontent.com/${user}/${repo}/${selectedBranch}/${manifest.readme}`,
          stars,
          tags: manifest.tags
        };
        // Add to list unless we're hiding installed items and it's installed
        if (!(hideInstalled && marketplaceStorage.getItem(`marketplace:installed:${user}/${repo}/${manifest.main}`))) {
          accum.push(item);
        }
      }

      // else {
      //     console.error("Invalid manifest:", manifest);
      // }

      return accum;
    }, []);

    return parsedManifests;
  } catch {
    return null;
  }
}

// TODO: can we add a return type here?
/**
 * Fetch themes from a repo and format data for generating cards
 * @param contents_url The repo's GitHub API contents_url (e.g. "https://api.github.com/repos/theRealPadster/spicetify-hide-podcasts/contents/{+path}")
 * @param branch The repo's default branch (e.g. main or master)
 * @param stars The number of stars the repo has
 * @returns Extension info for card (or null)
 */
export async function fetchThemeManifest(contents_url: string, branch: string, stars: number) {
  try {
    const regex_result = contents_url.match(/https:\/\/api\.github\.com\/repos\/(?<user>.+)\/(?<repo>.+)\/contents/);
    // TODO: err handling?
    if (!regex_result?.groups) return null;
    const { user, repo } = regex_result.groups;

    const manifests = await getRepoManifest(user, repo, branch);

    // Manifest is initially parsed
    // const parsedManifests: ThemeCardItem[] = manifests.reduce<CardItem[]>((accum, manifest) => {
    const parsedManifests: CardItem[] = manifests.reduce<CardItem[]>((accum, manifest) => {
      // Check if manifest object is designated for a Theme
      if (manifest?.name && manifest?.usercss && manifest?.description) {
        const selectedBranch = manifest.branch || branch;
        const item = {
          manifest,
          title: manifest.name,
          subtitle: manifest.description,
          authors: processAuthors(manifest.authors, user),
          user,
          repo,
          branch: selectedBranch,
          imageURL: manifest.preview?.startsWith("http")
            ? manifest.preview
            : `https://raw.githubusercontent.com/${user}/${repo}/${selectedBranch}/${manifest.preview}`,
          readmeURL: manifest.readme?.startsWith("http")
            ? manifest.readme
            : `https://raw.githubusercontent.com/${user}/${repo}/${selectedBranch}/${manifest.readme}`,
          stars,
          tags: manifest.tags,
          // theme stuff
          cssURL: manifest.usercss.startsWith("http")
            ? manifest.usercss
            : `https://raw.githubusercontent.com/${user}/${repo}/${selectedBranch}/${manifest.usercss}`,
          // TODO: clean up indentation etc
          schemesURL: manifest.schemes
            ? manifest.schemes.startsWith("http")
              ? manifest.schemes
              : `https://raw.githubusercontent.com/${user}/${repo}/${selectedBranch}/${manifest.schemes}`
            : null,
          include: manifest.include
        };
        // If manifest is valid, add it to the list

        accum.push(item);
      }

      return accum;
    }, []);
    return parsedManifests;
  } catch {
    return null;
  }
}

/**
 * Fetch custom apps from a repo and format data for generating cards
 * @param contents_url The repo's GitHub API contents_url (e.g. "https://api.github.com/repos/theRealPadster/spicetify-hide-podcasts/contents/{+path}")
 * @param branch The repo's default branch (e.g. main or master)
 * @param stars The number of stars the repo has
 * @returns Extension info for card (or null)
 */
export async function fetchAppManifest(contents_url: string, branch: string, stars: number) {
  try {
    // TODO: use the original search full_name ("theRealPadster/spicetify-hide-podcasts") or something to get the url better?
    const regex_result = contents_url.match(/https:\/\/api\.github\.com\/repos\/(?<user>.+)\/(?<repo>.+)\/contents/);
    // TODO: err handling?
    if (!regex_result?.groups) return null;
    const { user, repo } = regex_result.groups;

    const manifests = await getRepoManifest(user, repo, branch);

    // Manifest is initially parsed
    const parsedManifests: CardItem[] = manifests.reduce<CardItem[]>((accum, manifest) => {
      // Check if manifest object is designated for a Custom App
      if (manifest?.name && manifest.description && !manifest.main && !manifest.usercss) {
        const selectedBranch = manifest.branch || branch;
        // TODO: tweak saved items
        const item = {
          manifest,
          title: manifest.name,
          subtitle: manifest.description,
          authors: processAuthors(manifest.authors, user),
          user,
          repo,
          branch: selectedBranch,

          imageURL: manifest.preview?.startsWith("http")
            ? manifest.preview
            : `https://raw.githubusercontent.com/${user}/${repo}/${selectedBranch}/${manifest.preview}`,
          // Custom Apps don't have an entry point; they're just listed so they can link out from the card
          // extensionURL: manifest.main.startsWith("http")
          //   ? manifest.main
          //   : `https://raw.githubusercontent.com/${user}/${repo}/${selectedBranch}/${manifest.main}`,
          readmeURL: manifest.readme?.startsWith("http")
            ? manifest.readme
            : `https://raw.githubusercontent.com/${user}/${repo}/${selectedBranch}/${manifest.readme}`,
          stars,
          tags: manifest.tags
        };

        // If manifest is valid, add it to the list

        accum.push(item);

        // else {
        //     console.error("Invalid manifest:", manifest);
        // }
      }
      return accum;
    }, []);

    return parsedManifests;
  } catch {
    return null;
  }
}

/**
 * It fetches the blacklist.json file from the GitHub repository and returns the array of blocked repos.
 * @returns String array of blacklisted repos
 */
export const getBlacklist = async () => frozenCatalog.blacklist || [];

/**
 * It fetches the snippets.json file from the Github repository and returns it as an array of snippets.
 * @returns Array of snippets
 */
export const fetchCssSnippets = async (hideInstalled = false) => {
  const snippetsJSON = (frozenCatalog.snippets || []) as Snippet[];
  if (!snippetsJSON.length) return [];

  const snippets = snippetsJSON.reduce<Snippet[]>((accum, snippet) => {
    const snip = { ...snippet } as Snippet;

    // Because the card component looks for an imageURL prop
    if (snip.preview) {
      snip.imageURL = snip.preview.startsWith("http")
        ? snip.preview
        : `https://raw.githubusercontent.com/Xslma19A/Nexitfy/${frozenCatalog.snapshot_source_commit}/Marketplace/source/${snip.preview}`;
      snip.preview = undefined;
    }

    // Hide installed snippets if option is set and it's installed
    if (!(hideInstalled && marketplaceStorage.getItem(`marketplace:installed:snippet:${snip.title.replaceAll(" ", "-")}`))) {
      accum.push(snip);
    }

    return accum;
  }, []);

  return snippets;
};
