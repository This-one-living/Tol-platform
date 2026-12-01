# React + TypeScript + Vite

## Direct messaging setup

The Messages page uses Supabase Auth, Postgres, and Realtime. Before deploying it, apply [`supabase/migrations/20261115000000_direct_messages.sql`](./supabase/migrations/20261115000000_direct_messages.sql) to the Supabase project that contains the app's `profiles` table. The migration creates direct conversations, message storage, participant-only row-level security, and Realtime publication for new messages.

Users must be signed in and have a profile before they can start a conversation. Profile search only returns display name, niche, and community.

## Connections

Apply [`supabase/migrations/20261116000004_connections.sql`](./supabase/migrations/20261116000004_connections.sql) after the core schema. The Connections page lists accepted network connections and returns their phone number only to the connected member. Opening a profile shows its details; Chat opens that person's conversation in Messages.

Apply [`supabase/migrations/20261116000005_network_requests.sql`](./supabase/migrations/20261116000005_network_requests.sql) after the member-discovery migration to enable Add to network requests in Discover and incoming accept/decline actions on the Connections page.

## Member discovery setup

Apply [`supabase/migrations/20261116000000_discover_profile_search.sql`](./supabase/migrations/20261116000000_discover_profile_search.sql) to the same Supabase project. It adds an authenticated search function that searches registered profiles by name, skill, and community while excluding the signed-in member.

## Built-in communities setup

Apply [`supabase/migrations/20261116000001_builtin_community_groups.sql`](./supabase/migrations/20261116000001_builtin_community_groups.sql) and then [`supabase/migrations/20261117000000_general_community.sql`](./supabase/migrations/20261117000000_general_community.sql) to enable private memberships, group counts, and join/leave actions. The nationwide migration below removes the legacy LGA groups; General and niche communities remain.

## Seeding test accounts

To create 20 confirmed test accounts with matching Discover profiles, set `SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY` in a local PowerShell session, then run `npm run seed:test-accounts`. The script prints the generated emails and one shared random password. The service-role key is read only by this local script; never add it to frontend `VITE_` variables or commit it.

## Profile editing and password recovery

Apply [`supabase/migrations/20261116000002_profile_editing.sql`](./supabase/migrations/20261116000002_profile_editing.sql) to add the profile photo column, private profile read/update functions, and the per-user photo upload bucket. In Supabase Auth URL Configuration, set the Site URL to `https://thisoneliving.com` and add `https://thisoneliving.com/reset-password` to the redirect URL allowlist. Live password-recovery links return to this canonical site URL. For local development, also allow the exact Vite callback URL, usually `http://localhost:5173/reset-password` (and the equivalent `http://127.0.0.1:5173/reset-password` if you use that host); localhost requests continue to use their current origin.

## Nationwide profiles

After applying the existing core, discovery, connections, profile-editing, community, messaging, social-feed, and notifications migrations, apply [`supabase/migrations/20261201000000_nationwide_profiles.sql`](./supabase/migrations/20261201000000_nationwide_profiles.sql). It sets Nigeria as the profile country, makes state/LGA/city optional, updates member search and profile functions, and removes state-specific group behavior. Existing profile locations are preserved. Discovery can optionally filter by any Nigerian state.

## Community chat

After the nationwide migration, apply [`supabase/migrations/20261201000001_community_chat.sql`](./supabase/migrations/20261201000001_community_chat.sql). Each General or niche community then has its own persistent, real-time chat. Only members can read or send messages; joining a group unlocks its chat.

Apply [`supabase/migrations/20261201000002_limit_community_memberships.sql`](./supabase/migrations/20261201000002_limit_community_memberships.sql) after the chat migration. It keeps each member in General plus at most one niche community, preserves their current niche when possible, and requires them to leave their current niche group before switching.

## Account activity log

Apply [`supabase/migrations/20261116000003_account_activity_log.sql`](./supabase/migrations/20261116000003_account_activity_log.sql) to enable the account activity history in Settings. It records successful sign-ins/outs, account creation, profile/password changes, and group membership changes. It does not record message content.

This template provides a minimal setup to get React working in Vite with HMR and some ESLint rules.

## TOL Coins and social feed

Apply [`src/lib/supabase/migrations/005-social-marketplace-rewards.sql`](./src/lib/supabase/migrations/005-social-marketplace-rewards.sql) after migrations `001` through `004`, then apply [`src/lib/supabase/migrations/006-message-rewards-remove-marketplace.sql`](./src/lib/supabase/migrations/006-message-rewards-remove-marketplace.sql) after `005` and the direct-messaging migration. The `006` migration restores message-minute rewards, retires the interim activity-approval APIs, and removes Marketplace listings. Previously credited coins remain in members' balances; the interim activity submissions are archived.

Members earn 0.1 TOL Coin for each minute in which they send at least one text message in a one-to-one chat with an accepted connection. The daily limit is 1,440 qualifying minutes (144 TOL Coins). One TOL Coin has a reference value of ₦4 (₦0.40 per qualifying minute); checkout and redemption show as coming soon.

Apply [`src/lib/supabase/migrations/007-social-coin-rewards.sql`](./src/lib/supabase/migrations/007-social-coin-rewards.sql) after `006`. Members then earn 1 TOL for publishing a post, 0.1 TOL for liking, 0.2 TOL for commenting, and 0.1 TOL for sharing. Social rewards have no daily cap; each like and share per post can only earn once. Rewards are credited by database triggers and appear in the TOL Coin ledger.

The Home feed supports text posts, likes, comments, and sharing.

## Notifications and browser push

Apply [`supabase/migrations/20261118000000_notifications.sql`](./supabase/migrations/20261118000000_notifications.sql) after the core/social-feed migrations, direct messaging, network requests, and built-in communities migrations. It adds the in-app notification center for direct messages, network requests/responses, post comments/likes, and explicit community joins. Notification updates are delivered live through Supabase Realtime. Event announcements are not included because the app does not yet have event publishing.

To enable true browser push delivery:

1. Generate a VAPID key pair with `npx --yes web-push generate-vapid-keys`.
2. Set the Edge Function secrets and deploy the sender:

   ```sh
   supabase secrets set PUSH_WEBHOOK_SECRET="<random-secret>" VAPID_PUBLIC_KEY="<public-key>" VAPID_PRIVATE_KEY="<private-key>" VAPID_SUBJECT="mailto:admin@thisoneliving.com"
   supabase functions deploy send-web-push
   ```

   The public and private keys must be the matching VAPID pair printed by the key generator.
3. Add the same public key to the frontend build as `VITE_VAPID_PUBLIC_KEY`.
4. In the Supabase SQL editor, save the sender URL and the same webhook secret in Vault:

   ```sql
   select vault.create_secret(
     'https://<project-ref>.supabase.co/functions/v1/send-web-push',
     'notification_push_url'
   );
   select vault.create_secret('<same PUSH_WEBHOOK_SECRET>', 'notification_push_secret');
   ```

Users can then enable push from the Notifications page. The in-app center works without the push secrets; push subscriptions are per browser and require HTTPS (except localhost).

Currently, two official plugins are available:

- [@vitejs/plugin-react](https://github.com/vitejs/vite-plugin-react/blob/main/packages/plugin-react) uses [Oxc](https://oxc.rs)
- [@vitejs/plugin-react-swc](https://github.com/vitejs/vite-plugin-react/blob/main/packages/plugin-react-swc) uses [SWC](https://swc.rs/)

## React Compiler

The React Compiler is not enabled on this template because of its impact on dev & build performances. To add it, see [this documentation](https://react.dev/learn/react-compiler/installation).

## Expanding the ESLint configuration

If you are developing a production application, we recommend updating the configuration to enable type-aware lint rules:

```js
export default defineConfig([
  globalIgnores(['dist']),
  {
    files: ['**/*.{ts,tsx}'],
    extends: [
      // Other configs...

      // Remove tseslint.configs.recommended and replace with this
      tseslint.configs.recommendedTypeChecked,
      // Alternatively, use this for stricter rules
      tseslint.configs.strictTypeChecked,
      // Optionally, add this for stylistic rules
      tseslint.configs.stylisticTypeChecked,

      // Other configs...
    ],
    languageOptions: {
      parserOptions: {
        project: ['./tsconfig.node.json', './tsconfig.app.json'],
        tsconfigRootDir: import.meta.dirname,
      },
      // other options...
    },
  },
])

```

You can also install [eslint-plugin-react-x](https://npmx.dev/package/eslint-plugin-react-x) and [eslint-plugin-react-dom](https://npmx.dev/package/eslint-plugin-react-dom) for React-specific lint rules:

```js
// eslint.config.js
import reactX from 'eslint-plugin-react-x'
import reactDom from 'eslint-plugin-react-dom'

export default defineConfig([
  globalIgnores(['dist']),
  {
    files: ['**/*.{ts,tsx}'],
    extends: [
      // Other configs...
      // Enable lint rules for React
      reactX.configs['recommended-typescript'],
      // Enable lint rules for React DOM
      reactDom.configs.recommended,
    ],
    languageOptions: {
      parserOptions: {
        project: ['./tsconfig.node.json', './tsconfig.app.json'],
        tsconfigRootDir: import.meta.dirname,
      },
      // other options...
    },
  },
])

```
        
