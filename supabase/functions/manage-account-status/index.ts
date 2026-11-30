import { createClient } from "npm:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function respond(body: Record<string, unknown>, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return respond({ error: "Method not allowed." }, 405);

  const authorization = req.headers.get("Authorization") || "";
  const token = authorization.replace(/^Bearer\s+/i, "").trim();
  if (!token) return respond({ error: "Authentication required." }, 401);

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY") || Deno.env.get("SUPABASE_PUBLISHABLE_KEY");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || Deno.env.get("SUPABASE_SECRET_KEY");
  if (!supabaseUrl || !anonKey || !serviceKey) {
    return respond({ error: "The secure account-management service is not configured." }, 500);
  }

  const userClient = createClient(supabaseUrl, anonKey, {
    auth: { persistSession: false, autoRefreshToken: false },
    global: { headers: { Authorization: `Bearer ${token}` } },
  });
  const { data: authData, error: authError } = await userClient.auth.getUser();
  if (authError || !authData.user) return respond({ error: "Your session is invalid. Please sign in again." }, 401);

  const { data: access, error: accessError } = await userClient.rpc("get_my_admin_access");
  if (accessError || access?.is_admin !== true || (access?.is_owner !== true && access?.is_admin !== true)) {
    return respond({ error: "Only an active Owner or Admin can manage account status." }, 403);
  }

  const adminClient = createClient(supabaseUrl, serviceKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return respond({ error: "Invalid request body." }, 400);
  }

  if (body.action === "list_accounts") {
    const [{ data: adminRows, error: adminError }, { data: profileRows, error: profileError }] = await Promise.all([
      adminClient.from("admin_users").select("id,user_id,is_active"),
      adminClient.from("profiles").select("id,display_name"),
    ]);
    if (adminError || profileError) return respond({ error: "Could not load account directory." }, 500);

    const adminMap = new Map((adminRows || []).map((row: any) => [row.user_id, row]));
    const adminIds = (adminRows || []).map((row: any) => row.id);
    const adminIdToUserId = new Map((adminRows || []).map((row: any) => [row.id, row.user_id]));
    const roleMap = new Map<string, string[]>();
    if (adminIds.length) {
      const { data: links, error: roleError } = await adminClient
        .from("admin_user_roles")
        .select("admin_user_id,roles(name)")
        .in("admin_user_id", adminIds);
      if (roleError) return respond({ error: "Could not load staff roles." }, 500);
      for (const link of links || []) {
        const roleName = (link as any).roles?.name;
        if (!roleName) continue;
        const userId = adminIdToUserId.get(link.admin_user_id);
        if (!userId) continue;
        const current = roleMap.get(userId) || [];
        current.push(roleName);
        roleMap.set(userId, current);
      }
    }

    const profileMap = new Map((profileRows || []).map((row: any) => [row.id, row.display_name]));
    const accounts: Array<Record<string, unknown>> = [];
    for (let page = 1; page <= 20; page++) {
      const { data, error } = await adminClient.auth.admin.listUsers({ page, perPage: 100 });
      if (error) return respond({ error: "Could not load Auth accounts." }, 500);
      for (const user of data.users) {
        if (!user.email) continue;
        const adminRow: any = adminMap.get(user.id);
        const roleNames = adminRow ? (roleMap.get(user.id) || []) : [];
        const bannedUntil = (user as any).banned_until || null;
        const currentlyBanned = Boolean(bannedUntil && new Date(bannedUntil).getTime() > Date.now());
        accounts.push({
          user_id: user.id,
          email: user.email,
          display_name: profileMap.get(user.id) || user.user_metadata?.display_name || user.user_metadata?.full_name || "",
          account_type: adminRow ? "admin" : "client",
          role_names: roleNames,
          is_active: adminRow ? Boolean(adminRow.is_active) && !currentlyBanned : !currentlyBanned,
          banned_until: bannedUntil,
          created_at: user.created_at,
        });
      }
      if (data.users.length < 100) break;
    }
    accounts.sort((a, b) => String(a.email).localeCompare(String(b.email)));
    return respond({ accounts });
  }

  if (body.action !== "set_status") return respond({ error: "Unsupported action." }, 400);

  const targetUserId = typeof body.target_user_id === "string" ? body.target_user_id : "";
  const isActive = body.is_active;
  if (!UUID_RE.test(targetUserId)) return respond({ error: "Select a valid account." }, 400);
  if (typeof isActive !== "boolean") return respond({ error: "A valid account status is required." }, 400);
  if (targetUserId === authData.user.id) return respond({ error: "You cannot deactivate your own signed-in account." }, 403);

  const { data: targetData, error: targetError } = await adminClient.auth.admin.getUserById(targetUserId);
  if (targetError || !targetData.user) return respond({ error: "The selected account could not be found." }, 404);

  const { data: targetAdmin, error: targetAdminError } = await adminClient
    .from("admin_users").select("id,user_id,is_active").eq("user_id", targetUserId).maybeSingle();
  if (targetAdminError) return respond({ error: "Could not verify the target account type." }, 500);

  let roleNames: string[] = [];
  if (targetAdmin) {
    const { data: links, error: roleError } = await adminClient
      .from("admin_user_roles").select("roles(name)").eq("admin_user_id", targetAdmin.id);
    if (roleError) return respond({ error: "Could not verify the target staff role." }, 500);
    roleNames = (links || []).map((link: any) => link.roles?.name).filter(Boolean);
    if (roleNames.includes("Owner")) {
      return respond({ error: "Owner accounts are protected and cannot be deactivated or reactivated here." }, 403);
    }
  }

  const { error: authUpdateError } = await adminClient.auth.admin.updateUserById(targetUserId, {
    ban_duration: isActive ? "none" : "876000h",
  });
  if (authUpdateError) return respond({ error: "Auth account status could not be updated. " + authUpdateError.message }, 400);

  if (targetAdmin) {
    const { error: adminUpdateError } = await adminClient.from("admin_users")
      .update({ is_active: isActive, updated_at: new Date().toISOString() })
      .eq("user_id", targetUserId);
    if (adminUpdateError) {
      await adminClient.auth.admin.updateUserById(targetUserId, { ban_duration: isActive ? "876000h" : "none" });
      return respond({ error: "Auth status changed, but the staff access record could not be updated. The change was rolled back. " + adminUpdateError.message }, 500);
    }
  }

  const { data: actorAdmin } = await adminClient.from("admin_users")
    .select("id").eq("user_id", authData.user.id).maybeSingle();
  const { error: auditError } = await adminClient.from("admin_audit_logs").insert({
    admin_user_id: actorAdmin?.id || null,
    actor_user_id: authData.user.id,
    action: isActive ? "account.activate" : "account.deactivate",
    target_type: targetAdmin ? "admin_account" : "client_account",
    target_id: targetUserId,
    old_values: { is_active: !isActive },
    new_values: { is_active: isActive, email: targetData.user.email },
    reason: "Account status changed from Admin Account Management",
  });

  return respond({
    success: true,
    user_id: targetUserId,
    email: targetData.user.email,
    account_type: targetAdmin ? "admin" : "client",
    is_active: isActive,
    audit_logged: !auditError,
    warning: auditError ? "Account status was changed, but the audit record could not be saved. Please check Admin Audit Logs." : null,
  });
});
