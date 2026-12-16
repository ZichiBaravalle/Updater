# updater: project context

Automatic updater for Docker Compose apps in Proxmox LXC containers. Single script `index.ts`,
run as root on the Proxmox host. Full behavior, config format and env vars: `README.md`.

## Files

- `index.ts`: the whole updater (Zod schemas → release-notes analysis → helpers → `updateContainer` → main loop)
- `scripts/check_dependencies_root.sh`: installs host dependencies as root (Proxmox has no `sudo`): curl, unzip, gh, bun
- `scripts/check_dependencies_normal_user.sh`: old version for a sudo user, kept for reference
- `scripts/setup_systemd.sh`: installs/updates `systemd/` units in /etc/systemd/system with the real repo and bun paths, restarts the timer
- `scripts/test-ai.ts`: runs `breakingMatch` + `aiVerdict` on fake release notes (real Workers AI calls); `index.ts` runs its main loop only when executed directly
- `db.sqlite` (created at runtime next to `index.ts`): errors already sent to Slack (`errors`) and AI answers per release (`decisions`)

## Rules

- The code is shared with the team: comments and messages in **English**.
- Everything from outside (container config, `gh` and `docker` output, compose file, env) is validated with Zod.
  Strings that end up inside shell commands are limited by regex (`SAFE_PATH`, `DOCKER_TAG`, …): keep doing it for new fields.
- Bun `$` escapes every interpolated value as **one** argument: to run a command line inside a container use
  `execOnContainers(ID, command, stdin?)`, which wraps it in `sh -c` from the home directory.
- `execOnContainers(...).text()` / `.json()` throw on a non-zero exit code: use them for steps that must stop the update.
  Use `.nothrow()` and read `exitCode` where the failure is handled (e.g. `docker compose up -d` → rollback).
- Before the compose file is replaced, errors may throw (production untouched); after it, they must be handled with a rollback.
- Tags are compared with `Bun.semver`, never as strings, and filtered with `isUpdatableTag` first (`semver.order` throws on non-semver).
- `pct`, `docker` and the containers exist only on Proxmox: locally you can only run `bun check`, `bun scripts/test-ai.ts` and test pure logic.
- Never touch `.env`: show the line to change.

## Status / next steps

- Tested on the Proxmox lab (pve-acer, CT 102 Directus, 103 Uptime Kuma, 104 Vaultwarden) through the systemd service:
  update, block on release notes, update + block, rollback, GitHub "v" tag vs Docker tag. Not yet in production.
- `systemd/updater.service` (oneshot, root, `/root/Updater`, `/usr/local/bin/bun`) + `systemd/updater.timer` (daily):
  installed by `scripts/setup_systemd.sh`. Installed on the lab (pve-acer), timer enabled: it runs every night on the test containers.
- Release notes are judged by Cloudflare Workers AI (`aiVerdict`, REST API + JSON mode), free tier: keep calls rare
  (regex first, answers cached per release in the `decisions` table; daily limit = 429 code 3036 → `hitLimit`, stop that container). Gemini was dropped: its free tier is not available for the project.

---

Default to using Bun instead of Node.js.

- Use `bun <file>` instead of `node <file>` or `ts-node <file>`
- Use `bun test` instead of `jest` or `vitest`
- Use `bun check` instead of `tsc --noEmit`
- Use `bun build <file.html|file.ts|file.css>` instead of `webpack` or `esbuild`
- Use `bun install` instead of `npm install` or `yarn install` or `pnpm install`
- Use `bun run <script>` instead of `npm run <script>` or `yarn run <script>` or `pnpm run <script>`
- Use `bunx <package> <command>` instead of `npx <package> <command>`
- Bun automatically loads .env, so don't use dotenv.

## APIs

- `Bun.serve()` supports WebSockets, HTTPS, and routes. Don't use `express`.
- `bun:sqlite` for SQLite. Don't use `better-sqlite3`.
- `Bun.redis` for Redis. Don't use `ioredis`.
- `Bun.sql` for Postgres. Don't use `pg` or `postgres.js`.
- `WebSocket` is built-in. Don't use `ws`.
- Prefer `Bun.file` over `node:fs`'s readFile/writeFile
- Bun.$`ls` instead of execa.

## Testing

Use `bun test` to run tests.

```ts#index.test.ts
import { test, expect } from "bun:test";

test("hello world", () => {
  expect(1).toBe(1);
});
```

## Type checking

Use `bun check` to type check the project. It reads `tsconfig.json` and reports the same errors as `tsc`.

- `bun check src/index.ts` checks one file and what it imports
- `bun --check src/index.ts`, `bun test --check` and `bun build --check` type check first, and do nothing else if there is an error

## Frontend

Use HTML imports with `Bun.serve()`. Don't use `vite`. HTML imports fully support React, CSS, Tailwind.

Server:

```ts#index.ts
import index from "./index.html"

Bun.serve({
  routes: {
    "/": index,
    "/api/users/:id": {
      GET: (req) => {
        return new Response(JSON.stringify({ id: req.params.id }));
      },
    },
  },
  // optional websocket support
  websocket: {
    open: (ws) => {
      ws.send("Hello, world!");
    },
    message: (ws, message) => {
      ws.send(message);
    },
    close: (ws) => {
      // handle close
    }
  },
  development: {
    hmr: true,
    console: true,
  }
})
```

HTML files can import .tsx, .jsx or .js files directly and Bun's bundler will transpile & bundle automatically. `<link>` tags can point to stylesheets and Bun's CSS bundler will bundle.

```html#index.html
<html>
  <body>
    <h1>Hello, world!</h1>
    <script type="module" src="./frontend.tsx"></script>
  </body>
</html>
```

With the following `frontend.tsx`:

```tsx#frontend.tsx
import React from "react";
import { createRoot } from "react-dom/client";

// import .css files directly and it works
import './index.css';

const root = createRoot(document.body);

export default function Frontend() {
  return <h1>Hello, world!</h1>;
}

root.render(<Frontend />);
```

Then, run index.ts

```sh
bun --hot ./index.ts
```

For more information, read the Bun API docs in `node_modules/bun-types/docs/**.mdx`.
