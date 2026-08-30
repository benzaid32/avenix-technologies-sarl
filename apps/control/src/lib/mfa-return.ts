const propertyEditPath =
  /^\/properties\/[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\/edit$/i;

export function safeMfaReturnTo(value: unknown, allowPasswordReset = false) {
  if (allowPasswordReset && value === "/reset-password") return value;
  return typeof value === "string" && propertyEditPath.test(value) ? value : "/";
}

export function mustPresentMfaChallenge(
  assuranceLevel: string | null,
  returnTo: string,
  recoveryFlow = false,
) {
  if (assuranceLevel !== "aal2") return true;
  return !recoveryFlow && propertyEditPath.test(returnTo);
}
