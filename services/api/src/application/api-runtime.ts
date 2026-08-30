export interface ApiRuntime {
  /**
   * A future HTTP adapter will expose a framework-specific listener. Keeping the
   * planning runtime opaque prevents accidental use as an authorization bypass.
   */
  readonly readiness: "not-configured";
}

export class ApiNotConfiguredError extends Error {
  override readonly name = "ApiNotConfiguredError";

  constructor() {
    super(
      "The Avenix API is a planning scaffold and has no approved runtime, " +
        "identity adapter, authorization policy, or persistence adapter.",
    );
  }
}

/**
 * Fails closed until identity, authorization, tenancy, transaction, audit, and
 * outbox adapters have reviewed implementations and verification evidence.
 */
export function createApiRuntime(): ApiRuntime {
  throw new ApiNotConfiguredError();
}
