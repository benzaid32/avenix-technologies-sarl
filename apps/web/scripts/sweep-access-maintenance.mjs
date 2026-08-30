import { createClient } from "@supabase/supabase-js";

const expectedProjectHostname = "sqdwouelegomxcodahak.supabase.co";

function configuration() {
  const secretKey = process.env.SUPABASE_SECRET_KEY?.trim();
  let projectUrl;

  try {
    projectUrl = new URL(process.env.NEXT_PUBLIC_SUPABASE_URL ?? "");
  } catch {
    return null;
  }

  if (
    !secretKey?.startsWith("sb_secret_") ||
    secretKey.length < 32 ||
    /\s/.test(secretKey) ||
    projectUrl.protocol !== "https:" ||
    projectUrl.hostname !== expectedProjectHostname ||
    projectUrl.pathname !== "/" ||
    projectUrl.search !== "" ||
    projectUrl.hash !== ""
  ) {
    return null;
  }

  return { projectUrl: projectUrl.origin, secretKey };
}

async function run() {
  const config = configuration();

  if (!config) {
    process.stderr.write("Access maintenance configuration is invalid or incomplete.\n");
    return 2;
  }

  const admin = createClient(config.projectUrl, config.secretKey, {
    auth: {
      autoRefreshToken: false,
      detectSessionInUrl: false,
      persistSession: false,
    },
  });

  const { data, error } = await admin.rpc("sweep_expired_access_invitations", {
    request_identifier: crypto.randomUUID(),
  });

  if (error || !Number.isInteger(data) || data < 0) {
    process.stderr.write("Access maintenance did not complete; inspect redacted audit evidence.\n");
    return 3;
  }

  process.stdout.write("ACCESS_MAINTENANCE_OK\n");
  return 0;
}

process.exitCode = await run();
