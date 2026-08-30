import type {
  ActorId,
  CorrelationId,
  OrganizationId,
  PropertyId,
} from "./context.js";

declare const commandIdentifier: unique symbol;

export type CommandId = string & { readonly [commandIdentifier]: "CommandId" };
export type IdempotencyKey = string & {
  readonly [commandIdentifier]: "IdempotencyKey";
};

/**
 * Idempotency keys are never globally reusable. The server derives this scope
 * from authenticated context and reviewed routing, never from request fields.
 */
export interface IdempotencyScope {
  readonly organizationId: OrganizationId;
  readonly propertyId: PropertyId;
  readonly actorId: ActorId;
  readonly commandName: string;
  readonly commandVersion: number;
}

/**
 * The HTTP adapter selects Name and Version from a reviewed route. It must not
 * expose arbitrary command dispatch based on client-controlled strings.
 */
export interface CommandEnvelope<
  Name extends string,
  Version extends number,
  Input,
> {
  readonly commandId: CommandId;
  readonly idempotencyKey: IdempotencyKey;
  readonly name: Name;
  readonly version: Version;
  readonly expectedAggregateVersion?: number;
  readonly input: Input;
}

export interface CommittedCommand<Output> {
  readonly disposition: "committed";
  readonly commandId: CommandId;
  readonly output: Output;
  readonly aggregateVersion?: number;
}

export interface ReplayedCommand<Output> {
  readonly disposition: "replayed";
  readonly commandId: CommandId;
  readonly output: Output;
  readonly aggregateVersion?: number;
}

export type CommandResult<Output> =
  | CommittedCommand<Output>
  | ReplayedCommand<Output>;

/** A PII-minimized draft persisted atomically with the domain mutation. */
export interface AuditEventDraft {
  readonly eventType: string;
  readonly actorId: ActorId;
  readonly organizationId: OrganizationId;
  readonly propertyId: PropertyId;
  readonly action: string;
  readonly resourceType: string;
  readonly resourceReference?: string;
  readonly outcome: "allowed" | "denied" | "committed" | "failed";
  readonly reasonCode?: string;
  readonly correlationId: CorrelationId;
  readonly policyVersion: string;
}

/**
 * Contains routing metadata and an authoritative-state reference, not a copy of
 * an identity document, credential, or unrestricted guest record.
 */
export interface OutboxEventDraft {
  readonly eventType: string;
  readonly organizationId: OrganizationId;
  readonly propertyId: PropertyId;
  readonly aggregateType: string;
  readonly aggregateReference: string;
  readonly aggregateVersion: number;
  readonly correlationId: CorrelationId;
}
