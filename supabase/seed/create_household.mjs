#!/usr/bin/env node
// Phase 01 T05: create (or update) the household and its members. No dependencies.
//
//   node --env-file=.env supabase/seed/create_household.mjs \
//     --household "Home" --member alice "Alice" --member bob "Bob"
//
// Needs SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY in the environment. Each member's
// 4-digit code is asked for at the prompt (hidden), so codes never land in shell history
// or in the repo. Re-running is safe: existing auth users and members are reused, names
// are updated and codes are reset to what you type.

import { createInterface } from "node:readline";

const { SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY } = process.env;
if (!SUPABASE_URL || !SUPABASE_SERVICE_ROLE_KEY) {
  fail("SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY must be set (try node --env-file=.env).");
}

const { household, members } = parseArgs(process.argv.slice(2));

const headers = {
  apikey: SUPABASE_SERVICE_ROLE_KEY,
  Authorization: `Bearer ${SUPABASE_SERVICE_ROLE_KEY}`,
  "Content-Type": "application/json",
};

const existingUsers = await listUsers();

for (const member of members) {
  member.code = await askHidden(`4-digit code for ${member.username}: `);
  if (!/^\d{4}$/.test(member.code)) fail(`The code for ${member.username} must be 4 digits.`);
  member.id = await ensureAuthUser(`${member.username}@homeos.invalid`, existingUsers);
}

const householdId = await call("POST", "/rest/v1/rpc/seed_household", {
  p_name: household,
  p_members: members.map(({ id, username, display_name, code }) => ({
    id,
    username,
    display_name,
    code,
  })),
});

console.log(`Household "${household}" ready: ${householdId}`);
for (const m of members) console.log(`  ${m.username} (${m.display_name}): ${m.id}`);

// ---------------------------------------------------------------------------

function parseArgs(args) {
  let household;
  const members = [];
  for (let i = 0; i < args.length; i++) {
    if (args[i] === "--household") household = args[++i];
    else if (args[i] === "--member") {
      const username = args[++i]?.toLowerCase();
      const display_name = args[++i];
      if (!username || !display_name) fail("--member needs a username and a display name.");
      if (!/^[a-z0-9._-]{1,32}$/.test(username)) {
        fail(`Username "${username}" may only use a-z, 0-9, ".", "_" and "-".`);
      }
      members.push({ username, display_name });
    } else fail(`Unknown argument: ${args[i]}`);
  }
  if (!household || members.length === 0) {
    fail('Usage: --household "Home" --member <username> "<Display name>" [--member ...]');
  }
  return { household, members };
}

async function listUsers() {
  const users = [];
  for (let page = 1; ; page++) {
    const body = await call("GET", `/auth/v1/admin/users?page=${page}&per_page=200`);
    users.push(...body.users);
    if (body.users.length < 200) return users;
  }
}

async function ensureAuthUser(email, existing) {
  const found = existing.find((u) => u.email === email);
  if (found) return found.id;
  const created = await call("POST", "/auth/v1/admin/users", { email, email_confirm: true });
  return created.id;
}

async function call(method, path, body) {
  const res = await fetch(new URL(path, SUPABASE_URL), {
    method,
    headers,
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const text = await res.text();
  if (!res.ok) fail(`${method} ${path} failed (${res.status}): ${text}`);
  return text ? JSON.parse(text) : null;
}

function askHidden(question) {
  return new Promise((resolve) => {
    const rl = createInterface({ input: process.stdin, output: process.stdout, terminal: true });
    let prompted = false;
    rl._writeToOutput = (s) => {
      if (!prompted) {
        process.stdout.write(s);
        prompted = true;
      }
    };
    rl.question(question, (answer) => {
      process.stdout.write("\n");
      rl.close();
      resolve(answer.trim());
    });
  });
}

function fail(message) {
  console.error(message);
  process.exit(1);
}
