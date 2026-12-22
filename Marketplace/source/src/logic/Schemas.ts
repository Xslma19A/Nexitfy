import { z } from "zod";

function isSafeResourceReference(value: string): boolean {
  // Relative repository paths are resolved against the repository's raw GitHub URL.
  if (!/^[a-z][a-z0-9+.-]*:/i.test(value) && !value.startsWith("//")) return true;

  try {
    const url = new URL(value, "https://github.com/");
    return url.protocol === "https:" && !url.username && !url.password;
  } catch {
    return false;
  }
}

const resourceReferenceSchema = z
  .string()
  .trim()
  .min(1)
  .refine(isSafeResourceReference, "External Marketplace resources must use HTTPS and cannot contain embedded credentials");

const authorsSchema = z
  .array(
    z
      .object({
        name: z.string().trim().min(1),
        url: z.url().optional().catch(undefined)
      })
      .transform(({ name, url }) => ({ name, url: url || `https://github.com/${name}` }))
      .nullable()
      .catch(null)
  )
  .transform((authors) => authors.filter((author) => author !== null));

const tagsSchema = z.union([z.array(z.string()), z.string().transform((tag) => [tag])]);

export const manifestSchema = z.looseObject({
  name: z.string().trim().min(1),
  description: z.string().trim().min(1),
  main: resourceReferenceSchema.optional(),
  usercss: resourceReferenceSchema.optional(),
  authors: authorsSchema.catch([]),
  preview: z
    .string()
    .nullish()
    .transform((preview) => preview || ""),
  readme: z
    .string()
    .nullish()
    .transform((readme) => readme || ""),
  tags: tagsSchema.catch([]),
  branch: z.string().trim().min(1).optional(),
  schemes: resourceReferenceSchema.optional(),
  include: z.array(resourceReferenceSchema).optional().catch(undefined)
});

export const storedCardItemSchema = z.looseObject({
  title: z.string(),
  user: z.string().optional().catch(undefined),
  authors: authorsSchema.optional().catch(undefined),
  tags: tagsSchema.optional().catch(undefined)
});
