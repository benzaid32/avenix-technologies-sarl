import "server-only";

import { createClient } from "@supabase/supabase-js";
import { getSupabaseAdminConfig, SupabaseConfigurationError } from "@/lib/supabase/config";

export function createSupabaseAdminClient() {
  const config = getSupabaseAdminConfig();

  if (!config) {
    throw new SupabaseConfigurationError("Supabase administrator configuration is unavailable.");
  }

  return createClient(config.url, config.secretKey, {
    auth: {
      autoRefreshToken: false,
      detectSessionInUrl: false,
      persistSession: false,
    },
  });
}
