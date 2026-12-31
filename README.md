# Rev

Rev it. Study smarter, not harder.

A study app for grades 9 to 12: a focus timer set in a 3D city, practice tests, study guides and a study plan.

## Layout

- `public/index.html`: the whole app. No build step.
- `db/`: database schema for accounts and study rooms (Supabase). The publishable key in the page is meant to be public; row level security protects the data.
- `wrangler.jsonc`: tells Cloudflare to serve `public/`.

## Run it locally

    npx serve public

Claude-written practice tests and guides from your own notes only work inside Claude. The hosted site does not have them.
