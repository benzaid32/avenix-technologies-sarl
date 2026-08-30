/**
 * Opaque identifiers prevent accidental interchange inside TypeScript. They do
 * not validate untrusted values; adapters must parse and bound every input.
 */
declare const opaqueIdentifier: unique symbol;

export type OpaqueIdentifier<Name extends string> = string & {
  readonly [opaqueIdentifier]: Name;
};

export type ActorId = OpaqueIdentifier<"ActorId">;
export type SessionId = OpaqueIdentifier<"SessionId">;
export type OrganizationId = OpaqueIdentifier<"OrganizationId">;
export type PropertyId = OpaqueIdentifier<"PropertyId">;
export type MembershipId = OpaqueIdentifier<"MembershipId">;
export type CorrelationId = OpaqueIdentifier<"CorrelationId">;
export type TraceId = OpaqueIdentifier<"TraceId">;

export type AuthenticationAssurance =
  | "single-factor"
  | "multi-factor"
  | "step-up";

/** Established only by a reviewed server-side authentication adapter. */
export interface AuthenticatedPrincipal {
  readonly actorId: ActorId;
  readonly sessionId: SessionId;
  readonly authenticatedAt: string;
  readonly assurance: AuthenticationAssurance;
}

/**
 * Resolved from active membership in trusted persistence. Never construct this
 * scope from a client-provided organization/property identifier alone.
 */
export interface ResolvedTenantScope {
  readonly organizationId: OrganizationId;
  readonly propertyId: PropertyId;
  readonly membershipId: MembershipId;
  readonly membershipVersion: number;
  readonly resolvedAt: string;
}

export interface RequestContext {
  readonly principal: AuthenticatedPrincipal;
  readonly tenant: ResolvedTenantScope;
  readonly correlationId: CorrelationId;
  readonly traceId: TraceId;
  readonly receivedAt: string;
}
