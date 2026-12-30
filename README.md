# Phone number lookup and reviews

- `index.html`: the whole site. The Supabase address and publishable key are near the top of the script.
- `api/keepalive.js` + `vercel.json`: a daily request that helps keep the free Supabase project from pausing.
- `supabase-schema.sql`: the first version of the database, already applied. Later changes are in Supabase under Database > Migrations; `votes_per_number_and_recent_list` moved Legit/Scam votes from reviews to numbers and added the main page list.

Pushing to `main` publishes the site through Vercel.
