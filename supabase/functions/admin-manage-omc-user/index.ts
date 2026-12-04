import { createClient } from "npm:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function jsonResponse(
  body: Record<string, unknown>,
  status = 200,
): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      ...corsHeaders,
      "Content-Type": "application/json",
    },
  });
}

function validUuid(value: string): boolean {
  return /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i
    .test(value);
}

function validPassword(value: string): boolean {
  return value.length >= 8 && value.length <= 128;
}

function clean(value: unknown): string {
  return typeof value === "string" ? value.trim() : "";
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", {
      headers: corsHeaders,
    });
  }

  if (req.method !== "POST") {
    return jsonResponse({
      success: false,
      message: "Only POST requests are allowed.",
    }, 405);
  }

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
    const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");

    if (!supabaseUrl || !anonKey || !serviceRoleKey) {
      return jsonResponse({
        success: false,
        message: "Server configuration is incomplete.",
      }, 500);
    }

    // 1. Authenticate the caller.

    const authorization = req.headers.get("Authorization");

    if (!authorization) {
      return jsonResponse({
        success: false,
        message: "Authentication is required.",
      }, 401);
    }

    const callerClient = createClient(
      supabaseUrl,
      anonKey,
      {
        global: {
          headers: {
            Authorization: authorization,
          },
        },
        auth: {
          persistSession: false,
          autoRefreshToken: false,
        },
      },
    );

    const {
      data: { user: caller },
      error: callerError,
    } = await callerClient.auth.getUser();

    if (callerError || !caller) {
      return jsonResponse({
        success: false,
        message: "Invalid login session.",
      }, 401);
    }

    // 2. Verify administrative permissions.

    const {
      data: permitted,
      error: permissionError,
    } = await callerClient.rpc(
      "has_fuel_request_permission",
      {
        p_permission: "FUEL_REQUEST_ADMIN",
      },
    );

    if (permissionError || permitted !== true) {
      return jsonResponse({
        success: false,
        message: "OMC administration permission is required.",
      }, 403);
    }

    const adminClient = createClient(
      supabaseUrl,
      serviceRoleKey,
      {
        auth: {
          persistSession: false,
          autoRefreshToken: false,
        },
      },
    );

    // Preserve the existing staff account security boundary.

    const {
      data: callerProfile,
      error: profileError,
    } = await adminClient
      .from("staff_profiles")
      .select("id, role, active")
      .eq("id", caller.id)
      .maybeSingle();

    if (
      profileError ||
      !callerProfile ||
      callerProfile.active !== true ||
      callerProfile.role !== "ADMIN"
    ) {
      return jsonResponse({
        success: false,
        message: "Active administrator access is required.",
      }, 403);
    }

    // 3. Read and validate the request.

    let body: Record<string, unknown>;

    try {
      body = await req.json();

      if (
        !body || typeof body !== "object" ||
        Array.isArray(body)
      ) {
        throw new Error("Invalid request");
      }
    } catch {
      return jsonResponse({
        success: false,
        message: "Invalid request body.",
      }, 400);
    }

    const action = clean(body.action).toUpperCase();
    const omcId = clean(body.omc_id);
    const staffId = clean(body.staff_id);

    const allowedActions = [
      "CREATE",
      "UPDATE",
      "RESET_PASSWORD",
      "SET_ACTIVE",
      "SET_DASHBOARD_ACCESS",
    ];

    if (!allowedActions.includes(action)) {
      return jsonResponse({
        success: false,
        message: "Invalid account management action.",
      }, 400);
    }

    if (!validUuid(omcId)) {
      return jsonResponse({
        success: false,
        message: "A valid OMC ID is required.",
      }, 400);
    }

    // 4. Validate the organization.

    const {
      data: omc,
      error: omcError,
    } = await adminClient
      .from("omcs")
      .select("id, name, active")
      .eq("id", omcId)
      .maybeSingle();

    if (omcError) {
      return jsonResponse({
        success: false,
        message: "Could not validate the OMC.",
      }, 500);
    }

    if (!omc) {
      return jsonResponse({
        success: false,
        message: "OMC not found.",
      }, 404);
    }

    // N/A is a placeholder, not an independent OMC.

    if (omc.name.trim().toUpperCase() === "N/A") {
      return jsonResponse({
        success: false,
        message: "Login accounts cannot be assigned to N/A.",
      }, 400);
    }

    // 5. Create a new OMC account.

    if (action === "CREATE") {
      if (!omc.active) {
        return jsonResponse({
          success: false,
          message: "Cannot create accounts for an inactive OMC.",
        }, 400);
      }

      const fullName = clean(body.full_name);
      const staffNumber = clean(body.staff_number) || null;
      const email = clean(body.email).toLowerCase();

      const registrationMethod = clean(body.registration_method).toUpperCase();

      const password = typeof body.initial_password === "string"
        ? body.initial_password
        : "";

      const active = body.active ?? true;
      const dashboardAccess = body.dashboard_access ?? false;

      if (
        !fullName ||
        !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)
      ) {
        return jsonResponse({
          success: false,
          message: "Full name and a valid email are required.",
        }, 400);
      }

      if (
        typeof active !== "boolean" ||
        typeof dashboardAccess !== "boolean"
      ) {
        return jsonResponse({
          success: false,
          message: "Invalid account access settings.",
        }, 400);
      }

      if (
        !["PASSWORD", "INVITATION"].includes(
          registrationMethod,
        )
      ) {
        return jsonResponse({
          success: false,
          message: "Select password creation or email invitation.",
        }, 400);
      }

      if (
        registrationMethod === "PASSWORD" &&
        !validPassword(password)
      ) {
        return jsonResponse({
          success: false,
          message: "Password must contain 8 to 128 characters.",
        }, 400);
      }

      if (
        registrationMethod === "INVITATION" &&
        password !== ""
      ) {
        return jsonResponse({
          success: false,
          message: "Do not supply a password for an invitation.",
        }, 400);
      }

      if (staffNumber) {
        const {
          data: duplicate,
          error: duplicateError,
        } = await adminClient
          .from("staff_profiles")
          .select("id")
          .eq("staff_number", staffNumber)
          .limit(1);

        if (duplicateError) {
          return jsonResponse({
            success: false,
            message: "Could not validate the staff number.",
          }, 500);
        }

        if (duplicate && duplicate.length > 0) {
          return jsonResponse({
            success: false,
            message: "Staff number is already in use.",
          }, 409);
        }
      }

      // Create the Supabase Auth account.

      const authResult = registrationMethod === "INVITATION"
        ? await adminClient.auth.admin.inviteUserByEmail(email, {
          redirectTo:
            "https://henryutonga.github.io/mera-fuel-dashboard/?auth=setup",
          data: {
            full_name: fullName,
          },
        })
        : await adminClient.auth.admin.createUser({
          email,
          password,
          email_confirm: true,
          user_metadata: {
            full_name: fullName,
          },
        });

      if (authResult.error || !authResult.data.user) {
        const errorCode = authResult.error?.code ?? "";
        const errorMessage = (authResult.error?.message ?? "").toLowerCase();

        let message =
          "Could not create the login account. Check the email and registration settings.";

        if (
          errorCode === "email_exists" ||
          errorCode === "user_already_exists" ||
          errorMessage.includes("already been registered") ||
          errorMessage.includes("already registered") ||
          errorMessage.includes("already exists")
        ) {
          message =
            "This email address is already registered. Please use a different email address.";
        } else if (
          errorCode === "weak_password" ||
          errorMessage.includes("password")
        ) {
          message =
            "The password does not meet the authentication security requirements.";
        } else if (
          errorCode === "over_email_send_rate_limit"
        ) {
          message = "Email invitation limit reached. Please try again later.";
        }

        console.error("OMC account creation failed", {
          code: errorCode,
          status: authResult.error?.status,
        });

        return jsonResponse({
          success: false,
          message,
        }, 400);
      }

      const newUserId = authResult.data.user.id;

      // Create the corresponding OMC profile.

      const {
        error: insertError,
      } = await adminClient
        .from("staff_profiles")
        .insert({
          id: newUserId,
          full_name: fullName,
          staff_number: staffNumber,
          role: "OMC",
          omc_id: omc.id,
          omc: omc.name,
          active,
          dashboard_access: dashboardAccess,
          all_stations_access: false,
          district_id: null,
          filling_station_id: null,
          filling_station_name: null,
          updated_at: new Date().toISOString(),
        });

      if (insertError) {
        const {
          error: rollbackError,
        } = await adminClient.auth.admin.deleteUser(
          newUserId,
        );

        if (rollbackError) {
          console.error(
            "OMC Auth rollback failed:",
            newUserId,
          );
        }

        return jsonResponse({
          success: false,
          message: rollbackError
            ? "Profile creation failed. Administrator reconciliation is required."
            : "Profile creation failed. Login account removed.",
        }, 500);
      }

      console.log(
        `OMC user ${newUserId} created by ${caller.id}`,
      );

      return jsonResponse({
        success: true,
        status: "OMC_USER_CREATED",
        message: registrationMethod === "INVITATION"
          ? "OMC account created and invitation requested."
          : "OMC account created successfully.",
        staff_id: newUserId,
      }, 201);
    }

    // 6. Validate existing target account.
    // Only users belonging to the selected OMC can be managed.

    if (!validUuid(staffId)) {
      return jsonResponse({
        success: false,
        message: "A valid user ID is required.",
      }, 400);
    }

    if (staffId === caller.id) {
      return jsonResponse({
        success: false,
        message: "You cannot manage your own account here.",
      }, 403);
    }

    const {
      data: target,
      error: targetError,
    } = await adminClient
      .from("staff_profiles")
      .select(
        "id, role, omc_id, full_name, active, dashboard_access",
      )
      .eq("id", staffId)
      .eq("omc_id", omcId)
      .eq("role", "OMC")
      .maybeSingle();

    if (targetError) {
      return jsonResponse({
        success: false,
        message: "Could not validate the selected user.",
      }, 500);
    }

    if (!target) {
      return jsonResponse({
        success: false,
        message: "User does not belong to this OMC.",
      }, 404);
    }

    // Prevent password or email changes to an account
    // that also belongs to a registered fuel customer.

    if (
      action === "RESET_PASSWORD" ||
      action === "UPDATE"
    ) {
      const {
        data: customerAccounts,
        error: customerError,
      } = await adminClient
        .from("fuel_applicants")
        .select("id")
        .eq("auth_user_id", staffId)
        .limit(1);

      if (customerError) {
        return jsonResponse({
          success: false,
          message: "Could not verify account ownership.",
        }, 500);
      }

      if (customerAccounts && customerAccounts.length > 0) {
        return jsonResponse({
          success: false,
          message:
            "This login is linked to a fuel customer and requires separate administration.",
        }, 409);
      }
    }

    // 7. Reset the user's password.

    if (action === "RESET_PASSWORD") {
      const password = typeof body.new_password === "string"
        ? body.new_password
        : "";

      if (!validPassword(password)) {
        return jsonResponse({
          success: false,
          message: "Password must contain 8 to 128 characters.",
        }, 400);
      }

      const {
        error: passwordError,
      } = await adminClient.auth.admin.updateUserById(
        staffId,
        {
          password,
        },
      );

      if (passwordError) {
        return jsonResponse({
          success: false,
          message: "Password reset failed.",
        }, 400);
      }

      console.log(
        `OMC password reset for ${staffId} by ${caller.id}`,
      );

      return jsonResponse({
        success: true,
        status: "PASSWORD_RESET",
        message: "Password reset successfully.",
      });
    }

    // 8. Activate or deactivate an individual account.

    if (action === "SET_ACTIVE") {
      if (typeof body.active !== "boolean") {
        return jsonResponse({
          success: false,
          message: "Active status is required.",
        }, 400);
      }

      if (body.active && !omc.active) {
        return jsonResponse({
          success: false,
          message: "Activate the OMC organization first.",
        }, 400);
      }

      const {
        data: updated,
        error: updateError,
      } = await adminClient
        .from("staff_profiles")
        .update({
          active: body.active,
          updated_at: new Date().toISOString(),
        })
        .eq("id", staffId)
        .eq("omc_id", omcId)
        .eq("role", "OMC")
        .select("id")
        .maybeSingle();

      if (updateError || !updated) {
        return jsonResponse({
          success: false,
          message: "Could not update account status.",
        }, 400);
      }

      console.log(
        `OMC account status changed for ${staffId} by ${caller.id}`,
      );

      return jsonResponse({
        success: true,
        status: "ACCOUNT_STATUS_UPDATED",
        message: body.active ? "Account activated." : "Account deactivated.",
      });
    }

    // 9. Update dashboard access.

    if (action === "SET_DASHBOARD_ACCESS") {
      if (typeof body.dashboard_access !== "boolean") {
        return jsonResponse({
          success: false,
          message: "Dashboard access status is required.",
        }, 400);
      }

      if (
        body.dashboard_access &&
        (!omc.active || !target.active)
      ) {
        return jsonResponse({
          success: false,
          message: "The organization and user must be active.",
        }, 400);
      }

      const {
        data: updated,
        error: accessError,
      } = await adminClient
        .from("staff_profiles")
        .update({
          dashboard_access: body.dashboard_access,
          updated_at: new Date().toISOString(),
        })
        .eq("id", staffId)
        .eq("omc_id", omcId)
        .eq("role", "OMC")
        .select("id")
        .maybeSingle();

      if (accessError || !updated) {
        return jsonResponse({
          success: false,
          message: "Could not update dashboard access.",
        }, 400);
      }

      return jsonResponse({
        success: true,
        status: "DASHBOARD_ACCESS_UPDATED",
        message: "Dashboard access updated successfully.",
      });
    }

    // 10. Update user details.

    if (action === "UPDATE") {
      const fullName = clean(body.full_name);
      const staffNumber = clean(body.staff_number) || null;
      const email = clean(body.email).toLowerCase();

      if (
        !fullName ||
        !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)
      ) {
        return jsonResponse({
          success: false,
          message: "Full name and a valid email are required.",
        }, 400);
      }

      if (staffNumber) {
        const {
          data: duplicates,
          error: duplicateError,
        } = await adminClient
          .from("staff_profiles")
          .select("id")
          .eq("staff_number", staffNumber)
          .neq("id", staffId)
          .limit(1);

        if (duplicateError) {
          return jsonResponse({
            success: false,
            message: "Could not validate the staff number.",
          }, 500);
        }

        if (duplicates && duplicates.length > 0) {
          return jsonResponse({
            success: false,
            message: "Staff number is already in use.",
          }, 409);
        }
      }

      const {
        data: authData,
        error: authError,
      } = await adminClient.auth.admin.getUserById(
        staffId,
      );

      if (authError || !authData.user) {
        return jsonResponse({
          success: false,
          message: "Login account not found.",
        }, 404);
      }

      const oldEmail = authData.user.email ?? "";
      let emailChanged = false;

      if (email !== oldEmail.toLowerCase()) {
        const {
          error: emailError,
        } = await adminClient.auth.admin.updateUserById(
          staffId,
          {
            email,
            email_confirm: true,
          },
        );

        if (emailError) {
          return jsonResponse({
            success: false,
            message: "Could not update the login email.",
          }, 400);
        }

        emailChanged = true;
      }

      const {
        data: updated,
        error: updateError,
      } = await adminClient
        .from("staff_profiles")
        .update({
          full_name: fullName,
          staff_number: staffNumber,
          updated_at: new Date().toISOString(),
        })
        .eq("id", staffId)
        .eq("omc_id", omcId)
        .eq("role", "OMC")
        .select("id")
        .maybeSingle();

      if (updateError || !updated) {
        let rollbackFailed = false;

        if (emailChanged && oldEmail) {
          const {
            error: rollbackError,
          } = await adminClient.auth.admin.updateUserById(
            staffId,
            {
              email: oldEmail,
              email_confirm: true,
            },
          );

          rollbackFailed = !!rollbackError;

          if (rollbackFailed) {
            console.error(
              "OMC email rollback failed:",
              staffId,
            );
          }
        }

        return jsonResponse({
          success: false,
          message: rollbackFailed
            ? "Update failed. Login email requires reconciliation."
            : "Could not update the user profile.",
        }, 500);
      }

      console.log(
        `OMC user ${staffId} updated by ${caller.id}`,
      );

      return jsonResponse({
        success: true,
        status: "OMC_USER_UPDATED",
        message: "User details updated successfully.",
      });
    }

    return jsonResponse({
      success: false,
      message: "Unsupported action.",
    }, 400);
  } catch {
    console.error("Unexpected OMC account management error.");

    return jsonResponse({
      success: false,
      message: "An unexpected server error occurred.",
    }, 500);
  }
});
