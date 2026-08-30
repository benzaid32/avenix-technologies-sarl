"use server";

import { revalidatePath } from "next/cache";
import { requireOperator } from "@/lib/control-plane";
import {
  deliverInitialOwnerForProperty,
  isOwnerDeliveryConfigured,
} from "@/lib/owner-invitation-delivery";
import { hasTrustedMutationOrigin } from "@/lib/trusted-origin";

export type OwnerAccessActionState = {
  status: "idle" | "success" | "invalid" | "unavailable";
  message?: string;
};

const uuidPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const emailPattern = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

function value(formData: FormData, name: string) {
  const entry = formData.get(name);
  return typeof entry === "string" ? entry.trim() : "";
}

export async function prepareOwnerAccess(
  _previousState: OwnerAccessActionState,
  formData: FormData,
): Promise<OwnerAccessActionState> {
  if (!(await hasTrustedMutationOrigin())) {
    return { status: "unavailable", message: "The command could not be verified." };
  }

  const propertyId = value(formData, "property_id");
  const requestId = value(formData, "request_id");
  const ownerEmail = value(formData, "owner_email").toLowerCase();
  const ownerEmailConfirmation = value(formData, "owner_email_confirmation").toLowerCase();
  if (
    !uuidPattern.test(propertyId) ||
    !uuidPattern.test(requestId) ||
    ownerEmail.length > 254 ||
    !emailPattern.test(ownerEmail) ||
    ownerEmailConfirmation !== ownerEmail
  ) {
    return {
      status: "invalid",
      message: "Enter the same valid hotel-owner email address twice.",
    };
  }

  if (!isOwnerDeliveryConfigured()) {
    return {
      status: "unavailable",
      message: "Owner invitation delivery is not configured. No invitation was created.",
    };
  }

  const { operator, supabase } = await requireOperator();
  if (!operator.recentTotp) {
    return {
      status: "invalid",
      message: "Your TOTP confirmation expired. Sign in again before sending owner access.",
    };
  }

  const { data, error } = await supabase.rpc("control_prepare_initial_owner_access", {
    target_property_id: propertyId,
    intended_owner_email: ownerEmail,
    request_identifier: requestId,
  });
  const receipt = Array.isArray(data) && data.length === 1 ? data[0] : null;
  if (error?.code === "22023") {
    return {
      status: "invalid",
      message: "Use a separate email account for the hotel owner.",
    };
  }
  if (error?.code === "42501") {
    return {
      status: "invalid",
      message: "Your platform-owner verification expired. Sign in again and retry.",
    };
  }
  if (error || !receipt || receipt.request_status !== "received") {
    return { status: "unavailable", message: "Owner access could not be prepared." };
  }

  const delivery = await deliverInitialOwnerForProperty(propertyId);
  revalidatePath("/");
  revalidatePath(`/properties/${propertyId}`);
  revalidatePath("/invitations");

  if (delivery === "sent") {
    return {
      status: "success",
      message: "Invitation sent. The hotel owner must set a private password and verify TOTP.",
    };
  }
  if (delivery === "linked") {
    return {
      status: "success",
      message: "The existing hotel-owner account is linked and ready to accept access in the PMS.",
    };
  }
  if (delivery === "pending") {
    return {
      status: "unavailable",
      message: "Owner access is prepared, but delivery needs a retry.",
    };
  }
  return {
    status: "unavailable",
    message: "Owner access is prepared, but secure delivery is temporarily unavailable.",
  };
}

export async function retryOwnerDelivery(
  _previousState: OwnerAccessActionState,
  formData: FormData,
): Promise<OwnerAccessActionState> {
  if (!(await hasTrustedMutationOrigin())) {
    return { status: "unavailable", message: "The command could not be verified." };
  }
  const propertyId = value(formData, "property_id");
  if (!uuidPattern.test(propertyId) || !isOwnerDeliveryConfigured()) {
    return { status: "unavailable", message: "Secure delivery is not configured." };
  }

  const { operator } = await requireOperator();
  if (!operator.recentTotp) {
    return { status: "invalid", message: "Sign in again before retrying delivery." };
  }

  const delivery = await deliverInitialOwnerForProperty(propertyId);
  revalidatePath("/");
  revalidatePath(`/properties/${propertyId}`);
  revalidatePath("/invitations");

  if (delivery === "sent" || delivery === "linked") {
    return {
      status: "success",
      message:
        delivery === "sent"
          ? "Invitation sent to the hotel owner."
          : "The existing hotel-owner account is linked.",
    };
  }
  return { status: "unavailable", message: "Delivery is still pending. Try again shortly." };
}
